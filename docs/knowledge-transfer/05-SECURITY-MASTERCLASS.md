# EquiWell Server Security Masterclass

> **Purpose:** Deep, source-verified defense guide for explaining and defending EquiWell's security architecture against difficult supervisor questions. Every mechanism documented below is verified directly against the current Zig codebase (`src/`), PostgreSQL 18 schema (`database/schema.sql`), and live Postman/Newman & native Zig test evidence.

---

## 1. Authentication vs. Authorization

These are two distinct security barriers executed sequentially on every protected request:

| Concept | Question Answered | Where EquiWell Enforces It | Failure HTTP Code |
| :--- | :--- | :--- | :---: |
| **Authentication (AuthN)** | *"Who are you, and can you cryptographically prove it?"* | `Middleware.authenticate()` (`src/server/middleware.zig`) verifies the `Authorization: Bearer <jwt>` signature, header algorithm, and expiration via `JwtManager.verifyToken()` (`src/auth/jwt.zig`). Route handlers enforce presence via `Middleware.requireAuth()`. | **`401 Unauthorized`** |
| **Authorization (AuthZ)** | *"Now that I know who you are, are you permitted to perform this specific HTTP method on this specific resource?"* | Route controllers (`src/routes/*.zig`) call `Middleware.requireAdmin()`, `Rbac.isHealthOrAdmin()`, `Rbac.isMaintenanceOrAdmin()`, `Rbac.isLeaderOrAdmin()`, `Rbac.isNonViewer()`, and resource ownership checks (`req.user.?.sub == user_id`). | **`403 Forbidden`** |

**Defense Talking Point:** *"Authentication runs globally in the server pipeline (`Server.handleConnection` -> `Middleware.authenticate`) so `req.user` is either populated with a cryptographically verified `TokenPayload` or stays `null`. Authorization runs inside each route controller using deny-by-default rules: if `req.user == null`, we return `401`; if `req.user` exists but lacks the required role or resource ownership, we return `403`."*

---

## 2. JWT Authentication (`src/auth/jwt.zig`)

### 2.1 What JWT Is and Why EquiWell Uses It
**JSON Web Token (JWT, RFC 7519)** is a compact, URL-safe, cryptographically signed token consisting of three Base64URL-encoded segments separated by dots:

```text
<Header_Base64URL>.<Payload_Base64URL>.<HMAC_SHA256_Signature_Base64URL>
```

1. **Header**: `{"alg":"HS256","typ":"JWT"}` — declares the signing algorithm (**HMAC-SHA256**).
2. **Payload (Claims)**: `{"sub":"USR-001","name":"Reinhold Ndevahoma","email":"rndevahoma@equiwell.nam","role":"admin","iat":...,"exp":...}`
   - `sub` (Subject): Unique immutable user ID (`USR-001`).
   - `role`: User's RBAC tier (`admin`, `health_inspector`, `maintenance_crew`, `community_leader`, `viewer`).
   - `iat` (Issued At): Real wall-clock Unix epoch seconds from `metrics_mod.getUnixTimestamp()`.
   - `exp` (Expiration): `iat + expiry_seconds` (`3600` seconds = 1 hour by default).
3. **Signature**: `HMAC-SHA256(secret_key, header_b64 + "." + payload_b64)` encoded in Base64URL without padding.

**Why JWT for EquiWell?**
- **Stateless horizontal scalability**: Any worker thread in the 16-thread pool (or multiple backend replicas behind a load balancer) verifies tokens mathematically in microseconds without hitting PostgreSQL on every request.
- **Native mobile/IoT/API friendliness**: Works cleanly over `Authorization: Bearer <token>` in Postman, field mobile apps, and scripts without browser cookie/CSRF issues.

### 2.2 Internal Implementation in `src/auth/jwt.zig`
```mermaid
sequenceDiagram
    participant Client as Postman / Client
    participant Login as user_routes.handleLogin
    participant Pwd as Password.verify (Argon2id)
    participant JWT as JwtManager (HS256)
    participant MW as Middleware.authenticate

    Client->>Login: POST /api/v1/users/login {email, password}
    Login->>Pwd: Verify password against stored Argon2id PHC hash
    Pwd-->>Login: true (constant-time match)
    Login->>JWT: generateToken(sub, name, email, role)
    Note over JWT: Escapes strings (appendJsonEscaped)<br/>Sets real iat & exp = iat + 3600<br/>Signs with HMAC-SHA256(secret)
    JWT-->>Client: 200 OK {token, expires_in: 3600, role}
    Client->>MW: GET /api/v1/users (Authorization: Bearer <token>)
    MW->>JWT: verifyToken(allocator, token)
    Note over JWT: 1. Require exact 3 segments<br/>2. Parse header JSON -> alg == "HS256"<br/>3. Recompute HMAC & constantTimeEql()<br/>4. Parse payload via std.json.parseFromSlice<br/>5. Reject if exp <= currentUnixTime()
    JWT-->>MW: TokenPayload (or null -> 401)
```

### 2.3 Specific Attacks Prevented in `src/auth/jwt.zig`
1. **Payload Tampering / Role Escalation**:
   - *Supervisor Question:* "What happens if a viewer decodes their JWT, changes `"role":"viewer"` to `"role":"admin"`, re-encodes it, and sends it back?"
   - *Answer:* The signature is computed over `header_b64 + "." + payload_b64` using the server's private `jwt_secret`. Modifying even 1 bit of the payload produces a completely different 256-bit HMAC digest. `constantTimeEql(sig_b64, sig_slice)` returns `false`, `verifyToken` returns `null`, and the server responds `401 Unauthorized`.
2. **Algorithm Substitution (`alg: none`) Attack**:
   - Attackers try sending header `{"alg":"none","typ":"JWT"}` with an empty signature. `verifyToken` explicitly Base64-decodes and parses the header JSON and rejects any token where `alg != "HS256"`, plus rejects empty segments (`sig_b64.len == 0`) and tokens with `!= 3` dot-separated parts.
3. **JSON Claim-Injection Privilege Escalation**:
   - If a naive server concatenates user names raw into JWT JSON and parses claims using substring `indexOf`, registering with a name containing `","role":"admin"` could inject a fake admin role into a legitimately signed token.
   - EquiWell prevents this at **two** levels: `generateToken` escapes every string via `appendJsonEscaped()` (`\"`, `\\`, `\n`, `\r`, `\t`, `\uXXXX`), and `verifyToken` parses the payload with Zig's strict structural parser `std.json.parseFromSlice(...)`. Verified by native Zig test `"JWT claim-injection immunity, expiry enforcement, and alg:none rejection"`.
4. **Expired Token Replay**:
   - `verifyToken` compares `parsed.value.exp <= currentUnixTime()` using real OS wall-clock Unix time (`GetSystemTimeAsFileTime` on Windows, `clock_gettime(CLOCK_REALTIME)` on Linux). Expired tokens return `null` (`401`).
5. **Signature Timing Side-Channel Attacks**:
   - `constantTimeEql` XORs every byte and accumulates into `diff` (`diff |= x ^ y`) instead of short-circuiting on the first mismatched byte, preventing byte-by-byte timing leaks.

---

## 3. Password Security (`src/auth/password.zig`)

### 3.1 Verified Algorithm & Parameters
EquiWell **does NOT use ordinary fast SHA-256** for password storage. After independent security hardening, `src/auth/password.zig` implements **Argon2id (RFC 9106)** — the Password Hashing Competition winner and OWASP's #1 recommended password-hashing algorithm — using Zig's audited standard library `std.crypto.pwhash.argon2`:

| Property | Actual Verified Implementation in `src/auth/password.zig` |
| :--- | :--- |
| **Primary Algorithm** | **Argon2id (RFC 9106)** — hybrid of Argon2i (side-channel resistant) and Argon2d (GPU/ASIC cracking resistant) |
| **Cost Parameters** | `std.crypto.pwhash.argon2.Params.owasp_2id`: **`m = 19,456 KiB` (19 MiB RAM)**, **`t = 2` passes**, **`p = 1` lane**, **`v = 19`** |
| **Derived Key Length** | `32` bytes (`256` bits) |
| **Salt Generation** | Unique **`16`-byte (128-bit) per-user random salt** from OS CSPRNG |
| **OS CSPRNG Backend** | Windows: `BCryptGenRandom(..., BCRYPT_USE_SYSTEM_PREFERRED_RNG)` (`bcrypt.dll`); Linux: `getrandom()` syscall. **Fail-closed**: returns `error.CsprngFailure` (never falls back to weak PRNG) |
| **Storage Format** | Standard PHC string: `$argon2id$v=19$m=19456,t=2,p=1$<base64_salt>$<base64_hash>` |
| **Verification** | Constant-time comparison (`constantTimeEql`), parameter DoS bounds (`m` in `[8192, 131072]`, `t` in `[1, 16]`, `p == 1`) |
| **Fast SHA-256 Policy** | **Strictly rejected** (`Password.verify` returns `false`). Zero seed or database accounts use SHA-256. |
| **Transitional Support** | Retains constant-time verification **only** for previously stored `pbkdf2$` hashes with `rounds >= 10,000` (so 37 historical test rows in `equiwelldb` keep working without data loss); all 5 seed accounts and all newly registered accounts use Argon2id. |

### 3.2 Why Each Password Security Property Matters
- **Why not plain SHA-256?** SHA-256 is designed to be *fast* (billions of hashes/second on a single GPU). If a database is leaked, plain SHA-256 passwords can be cracked in seconds. Argon2id is **memory-hard** (requiring 19 MiB of RAM per attempt), crippling GPU and ASIC parallel brute-forcing.
- **Why per-user CSPRNG salts?** If two users choose the same password, random unique 128-bit salts produce completely different stored hashes. This defeats precomputed **rainbow tables** and hides duplicate passwords.
- **Why constant-time comparison?** Normal string comparison stops at the first mismatching character, leaking timing differences. `constantTimeEql` always processes every byte in identical time.

---

## 4. Role-Based Access Control — RBAC (`src/auth/rbac.zig`, `src/auth/permissions.zig`)

EquiWell enforces **strictly 5 roles** defined as a strongly typed Zig `enum` (`UserRole` in `src/models/user.zig`):

| Role (`UserRole`) | Real-World Stakeholder in Kunene Region | Primary Authorized Capabilities | Denied Operations (`403 Forbidden`) |
| :--- | :--- | :--- | :--- |
| **`admin`** | Ministry / Platform System Administrator | Full access: manage all users & roles, create/update/delete boreholes, view hidden boreholes, inspect all domain records & AI endpoints | None (still bound by input validation & DB safety) |
| **`health_inspector`** | Ministry of Health Water Safety Inspector | Record/read lab water-quality certificates (`E. coli`, arsenic, fluoride), view usage quotas, run AI siting/yield/depletion simulations, view/update own user profile | User management (`GET /users`, `PATCH /role`, `DELETE`), telemetry ingestion, maintenance alerts, logistics, borehole writes/deletes, community requests |
| **`maintenance_crew`** | Field Hydro-Mechanics & Drilling Rig Technicians | Create/patch boreholes, view hidden broken boreholes (`BH-1004`), ingest IoT telemetry, view maintenance alerts & yield histories, view logistics & calculate routes, ingest drilling logs & GIS yield maps, run AI siting/feasibility | Admin-only user management, admin-only `PUT`/`DELETE` boreholes, water lab certificates, community requests |
| **`community_leader`** | Village Headmen / Local Traditional Authorities | Submit & track community water emergency requests, run AI siting/yield/depletion/feasibility tools, view/update own profile | User management, borehole writes/deletes, lab tests, IoT telemetry, maintenance alerts, logistics |
| **`viewer`** | Public Citizens / NGO Observers | Read public transparency data (`/dashboard/summary`, visible `/boreholes`, `/allocation-metrics`, `/factors`, `/suggestions/{id}`), view/update own user profile | Every write/mutation endpoint, all AI compute endpoints, `/tasks/{id}`, `/users`, hidden boreholes (`BH-1004`), lab tests, telemetry, alerts, logistics, community requests |

### How Roles Are Assigned and Protected
- Public self-registration (`POST /api/v1/users/register`) **hardcodes `.role = .viewer`** inside `UserService.registerUser()` (`src/services/user_service.zig#L37`). Even if an attacker includes `"role": "admin"` in the registration JSON or `PUT /users/{id}` JSON, Zig's typed anonymous struct ignores unknown fields (mass-assignment immunity).
- Only an authenticated `admin` can elevate a user's role via `PATCH /api/v1/users/{id}/role` (`Middleware.requireAdmin`).
- **Why authorization MUST happen on the server:** Clients (browsers, mobile apps, Postman) are untrusted and can easily hide buttons or forge HTTP requests. Only server-side verification against the signed JWT's `role` and `sub` guarantees access control.

---

## 5. IDOR Protection (Insecure Direct Object Reference)

**What is IDOR?** An attacker changes a resource identifier in the URL (for example, changing `/users/USR-005` to `/users/USR-001` or guessing `/boreholes/BH-1004`) to read or modify another user's private data or hidden assets.

**How EquiWell Prevents IDOR in Actual Source Code:**
1. **`GET /api/v1/users/{id}` (`src/routes/user_routes.zig#L150-L162`)**:
   - First enforces `Middleware.requireAuth(req, res)` (blocks unauthenticated PII enumeration with `401`).
   - Then enforces ownership: `if (!Rbac.isAdmin(req.user.?) and !std.mem.eql(u8, req.user.?.sub, user_id)) return try res.forbidden(...)`.
   - *Result:* `USR-005` (Viewer) can read `/users/USR-005` (`200 OK`), but requesting `/users/USR-001` (Admin) returns **`403 Forbidden`**.
2. **`PUT /api/v1/users/{id}` (`src/routes/user_routes.zig#L168-L176`)**:
   - Enforces the exact same ownership check: `USR-005` trying to overwrite `USR-001`'s name/email returns **`403 Forbidden`**, blocking cross-user account takeover.
3. **Hidden Borehole Concealment (`GET /api/v1/boreholes` & `GET /api/v1/boreholes/{id}`, `src/routes/borehole_routes.zig#L56,L119-L125`)**:
   - Borehole `BH-1004` (`Epupa Falls Rural Handpump`) has `is_visible = false` (decommissioned/restricted asset).
   - Non-staff (`public`, `viewer`, `community_leader`, `health_inspector`) cannot list it in `GET /boreholes` AND requesting `GET /boreholes/BH-1004` directly returns **`404 Not Found`** (concealing even its existence!). Only `admin` and `maintenance_crew` (`Rbac.isMaintenanceOrAdmin`) can inspect it (`200 OK`).

---

## 6. SQL Injection Protection (`src/database/postgres.zig` & `src/repositories/*.zig`)

**What is SQL Injection?** Injecting SQL syntax (e.g., `' OR '1'='1' --` or `'; DROP TABLE users; --`) into user inputs so the database executes attacker-supplied SQL commands instead of treating the input as data.

**How EquiWell Prevents SQL Injection (Verified in Code):**
- Every single write and parameterized query in all repositories (`user_repository.zig`, `borehole_repository.zig`, `lab_repository.zig`, `telemetry_repository.zig`, `community_repository.zig`, `ai_service.zig`) uses **PostgreSQL native parameterized queries via `libpq`'s `PQexecParams`** (`PgClient.execParamsSlice` in `src/database/postgres.zig#L252-L281`):
  ```zig
  var res = pg.execParamsSlice(
      "INSERT INTO users (id, name, email, password_hash, role, created_at) VALUES ($1, $2, $3, $4, $5, $6::timestamptz) ON CONFLICT (id) DO NOTHING;",
      &.{ user.id, user.name, user.email, user.password_hash, user.role.toString(), user.created_at },
  );
  ```
- **Why `PQexecParams` eliminates SQLi:** The SQL command string (`$1, $2, ...`) and the parameter values are sent to PostgreSQL **separately at the binary wire protocol level**. PostgreSQL parses the query plan *before* binding parameters, so parameter text is **never interpreted as SQL syntax** — even if it contains quotes, semicolons, or `DROP TABLE users`.
- Combined with strict typed JSON parsing (`std.json.parseFromSlice`) and input validators (`src/utils/validation.zig`), SQL injection is neutralized at both application and database layers.

---

## 7. Rate Limiting (`src/server/middleware.zig`, `src/config/config.zig`)

- **Implementation**: Zero-heap-allocation, spinlock-protected **256-slot FNV-1a hashed per-IP + per-tier fixed-window token counter** (`RateLimiter`, 60-second window) executed in `Server.handleConnection` **before** authentication and routing.
- **Verified Production Defaults (overridable via env vars only)**:
  - **General Tier**: **`300` requests/minute** (`RATE_LIMIT_PER_MIN`)
  - **Authentication Tier** (`/users/login`, `/users/register`): **`60` requests/minute** (`RATE_LIMIT_AUTH_PER_MIN`) — defends against credential stuffing and brute-force logins
  - **AI / ML Tier** (`/ai/*`, `/suggestions/generate`): **`120` requests/minute** (`RATE_LIMIT_AI_PER_MIN`) — defends against compute exhaustion
  - **Health / Metrics Probes** (`/health*`, `/metrics*`): Exempt (prevents Kubernetes/Prometheus probes from being throttled)
- **Response Headers**: Emits `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `X-RateLimit-Reset` on normal responses; returns **`429 Too Many Requests`** with `Retry-After` and `X-RateLimit-Remaining: 0` when exceeded.
- **Anti-Manipulation Guarantee**: External client headers (such as `X-RateLimit-Test-Limit`) are **completely ignored** (code permanently removed in acceptance audit). Proven live: sending `X-RateLimit-Test-Limit: 999999` still enforces `300` / `120`, and the 61st auth request within 60 seconds returns `429`.

---

## 8. CORS & HTTP Security Headers (`src/server/cors.zig`, `src/server/response.zig`)

Every response written by `Response.sendRaw` attaches both CORS and OWASP hardening headers:
- `Access-Control-Allow-Origin: *` (configurable via `Cors.formatHeaders` / `Config.cors_allowed_origins`)
- `Access-Control-Allow-Methods: GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS`
- `Access-Control-Allow-Headers: Content-Type, Authorization, X-Request-ID, X-Correlation-ID`
- `Access-Control-Expose-Headers: X-Request-ID, X-RateLimit-Limit, X-RateLimit-Remaining, X-RateLimit-Reset, Retry-After`
- `X-Content-Type-Options: nosniff` (blocks MIME-type sniffing)
- `X-Frame-Options: DENY` (blocks clickjacking)
- `Strict-Transport-Security: max-age=31536000; includeSubDomains` (enforces HTTPS in browsers)
- `Referrer-Policy: no-referrer` (prevents URL leakage)
- `Content-Security-Policy: default-src 'none'; frame-ancestors 'none'` (strict API-only CSP)
- `Cache-Control: no-store` (prevents sensitive API responses from caching on shared devices)
- `X-Request-ID: <validated-or-generated-id>` (sanitized in `Tracing.resolveRequestId` to block HTTP header/CRLF injection)

**Why CORS Is NOT a Security Boundary for APIs:** CORS is enforced *only by web browsers* to protect browser users from malicious cross-origin JavaScript. Tools like `curl`, Postman, or an attacker's script completely ignore CORS headers. Therefore, CORS never replaces JWT authentication or RBAC authorization.

---

## 9. Input Validation & HTTP Transport Hardening (`src/server/server.zig`, `src/utils/validation.zig`)

- **Header Size Limit**: Fixed `8,192`-byte (`8 KB`) stack buffer for HTTP headers; oversized headers/request lines are immediately rejected with **`431 Request Header Fields Too Large`** without heap allocation.
- **Body Size Limit**: `Content-Length` is strictly validated as ASCII digits (`[0-9]`) and capped at `MAX_BODY_SIZE = 10 MB`; larger values (including `2 GB` / `4 GB` integer attacks) are rejected with **`413 Payload Too Large`** *before* allocating memory.
- **HTTP Request Smuggling Defense**: Duplicate conflicting `Content-Length` headers are detected and rejected with **`400 Bad Request`**.
- **Slowloris & Thread-Bombing Defense**: Every accepted client socket receives `5,000 ms` `SO_RCVTIMEO` / `SO_SNDTIMEO` kernel timeouts (`NetOs.configureClientSocket`), and connections are dispatched into a **bounded 16-thread `WorkerPool`** (`QUEUE_CAPACITY = 256`; queue saturation returns **`503 Service Unavailable`** cleanly).
- **RFC 9110 `HEAD` & `OPTIONS`**: `OPTIONS` immediately returns `204 No Content` with CORS headers; `HEAD` executes the corresponding `GET` handler with `response.suppress_body = true`, emitting accurate `Content-Length` and `0` body bytes.
- **Domain Input Validators (`src/utils/validation.zig`)**: Rejects `NaN`/`Infinity` floats, out-of-range GPS (`lat` in `[-90, 90]`, `lng` in `[-180, 180]`), impossible dates (e.g., `2026-02-29` non-leap year, `2026-04-31`), invalid enums (no silent fallback on pump types, borehole statuses, roles, or urgency), invalid emails/phones, and passwords `< 8` or `> 128` chars (preventing Argon2id/PBKDF2 CPU DoS).
- **Production Secret Guard (`src/app/application.zig#L85-L94`)**: When `ENVIRONMENT=production`, the server **refuses to start (`error.InsecureProductionConfiguration`)** if `JWT_SECRET` or `DB_PASSWORD` still equal the default development values.

---

## 10. Database Outage Security — Degraded Read-Only Fallback Mode

- **Why a DB outage is dangerous**: If a backend silently accepts `POST`/`PUT`/`PATCH`/`DELETE` writes into RAM when PostgreSQL is offline and returns `200 OK` / `201 Created`, users believe their critical water-quality certificates or emergency requests are saved — yet all data vanishes on restart!
- **How EquiWell Protects Data Integrity (`src/database/database.zig`, `src/server/router.zig`, `src/repositories/*`)**:
  1. When configured for PostgreSQL (`DATABASE_URL` starts with `postgres`), `Database.requires_durable_storage = true`. If PostgreSQL cannot be reached (`connect_timeout=2`), `self.pg` remains `null`, placing the server in **Degraded Read-Only Fallback Mode** (`isDegradedReadOnly() == true`).
  2. **`GET /api/v1/health/live`** returns `200 OK` (process is alive), while **`GET /api/v1/health/ready`** immediately returns **`503 Service Unavailable`** so load balancers stop routing write traffic.
  3. **Read-only public inspection** (`GET /boreholes`, `GET /dashboard/summary`) continues serving baseline Kunene Region seed fixtures (`200 OK`).
  4. **ALL state-mutating requests** (`POST /boreholes`, `POST /users/register`, `POST /community-requests`, `PUT`, `PATCH`, `DELETE`, lab tests, telemetry, suggestions, drilling logs) are rejected with **`503 Service Unavailable`** at both router and repository (`ensureWritable()`) layers.
  5. Even during normal operation, repositories execute PostgreSQL SQL **first** and verify `res.isOk()` **before** updating the in-memory cache — preventing cache-to-database divergence on mid-flight failures.
  6. Once PostgreSQL recovers, restarting the service cleanly re-hydrates all durable state from PostgreSQL 18.

---

## 11. Threat-to-Protection Traceability Matrix

| Threat | How the Attack Works | EquiWell Protection | Relevant Source File | Verification Evidence |
| :--- | :--- | :--- | :--- | :--- |
| **Brute-force login** | Rapid automated password guessing against `/users/login` | Auth tier per-IP rate limit (`60/min`, `429` + `Retry-After`) + memory-hard Argon2id (19 MiB) | `src/server/middleware.zig`, `src/auth/password.zig` | `rate-limit-proof.txt` (#61 -> `429`) |
| **JWT tampering** | Modifying base64 payload (e.g., changing role to `admin`) | HMAC-SHA256 signature verification with `constantTimeEql` | `src/auth/jwt.zig` | Postman Folder 04 (`401`) |
| **JWT `alg:none` bypass** | Setting header `"alg":"none"` with blank signature | Explicit header JSON parsing requiring `alg == "HS256"` & 3 non-empty segments | `src/auth/jwt.zig` | Postman Folder 04 + Native Zig test |
| **JWT claim injection** | Putting `","role":"admin"` inside user's `name` at signup | `appendJsonEscaped()` on sign + `std.json.parseFromSlice` on verify | `src/auth/jwt.zig` | Native Zig test `"JWT claim-injection immunity..."` |
| **Token expiration bypass** | Replaying an expired JWT indefinitely | Real OS wall-clock `iat`/`exp` enforced (`exp <= now` -> `null`) | `src/auth/jwt.zig` | Native Zig test (`expiry_seconds = 0` rejected) |
| **Privilege escalation** | Self-registering as admin or calling `PATCH /users/{id}/role` as Viewer | Registration hardcodes `.viewer`; role patch enforces `requireAdmin` (`403`) | `src/services/user_service.zig`, `src/routes/user_routes.zig` | Postman Folder 04 (`403`) |
| **IDOR (Cross-user / Hidden asset)** | Viewer requesting `GET`/`PUT /users/USR-001` or public reading hidden `BH-1004` | Owner-or-admin checks (`403`); hidden borehole check (`404` for non-staff) | `src/routes/user_routes.zig`, `src/routes/borehole_routes.zig` | Postman Folder 04 (`403` / `404`) |
| **SQL injection** | Injecting `' OR 1=1 --` or `; DROP TABLE users;` in JSON fields | Native `libpq` `PQexecParams` (`$1..$12`) binary parameter binding | `src/database/postgres.zig`, `src/repositories/*.zig` | Code audit + CRUD proof |
| **Rate-limit header spoofing** | Sending `X-RateLimit-Test-Limit: 999999` to disable limits | Override code deleted; server strictly uses config `300/60/120` | `src/server/middleware.zig`, `src/config/config.zig` | Postman Folder 04 + `rate-limit-proof.txt` |
| **Malformed / oversized requests** | Sending broken JSON, `4 GB` `Content-Length`, `>8 KB` headers, or duplicate `Content-Length` | Pre-allocation `10 MB` cap (`413`), `8 KB` header cap (`431`), smuggling check (`400`), strict JSON parse (`400`) | `src/server/server.zig`, `src/routes/*.zig` | Postman Folder 11 + Native tests |
| **Slowloris / Thread exhaustion** | Opening hundreds of slow TCP sockets to starve workers | `5000 ms` kernel socket timeouts + bounded 16-thread `WorkerPool` (`256` queue cap -> `503`) | `src/server/server.zig`, `src/server/net_os.zig` | Verified in `server.zig` & `net_os.zig` |
| **Silent non-durable DB writes** | Accepting writes in RAM during PostgreSQL outage | Degraded Read-Only Fallback rejects all mutating routes with `503` + `/health/ready` -> `503` | `src/database/database.zig`, `src/server/router.zig` | `degraded-fallback-proof.txt` + Native Zig test |
| **Offline password cracking** | Cracking leaked DB password hashes via GPU/rainbow tables | OWASP Argon2id (`19 MiB`, `t=2`, `p=1`) + 128-bit OS CSPRNG salt; raw SHA-256 rejected | `src/auth/password.zig` | Native Zig test + PostgreSQL hash audit |
| **Hardcoded production secrets** | Deploying to production with default dev `JWT_SECRET`/`DB_PASSWORD` | Startup fail-fast guard (`ENVIRONMENT=production` exits non-zero) | `src/app/application.zig` | `degraded-fallback-proof.txt` (`ExitCode=1`) |

---

## 12. Honest Security Limitations & Recommended Future Improvements

No honest engineer claims a system is "100% secure." Be transparent with your supervisor about these **5 known limitations**:

1. **No TLS Termination Directly Inside Zig Binary**: The server speaks plain HTTP (`127.0.0.1:8080`) and relies on a production reverse proxy (Nginx / Caddy / Envoy / Kubernetes Ingress) for TLS/HTTPS termination (while emitting `HSTS` headers).
2. **No Server-Side JWT Revocation / Logout Denylist**: JWTs are stateless and valid until `exp` (`3600 s`). Immediate logout revocation or forced session invalidation on role demotion would require a Redis/PostgreSQL token denylist or short-lived access + refresh tokens.
3. **AI Worker Callback Webhook (`POST /api/v1/callbacks/ai/siting-complete`)**: Currently accepts unauthenticated requests and returns a static acknowledgment (`{"acknowledged":true,"status":"SAVED"}`) without writing to PostgreSQL. Before enabling real async DB writes on callbacks, it must verify an HMAC webhook signature header (`X-EquiWell-Signature`).
4. **`X-Forwarded-For` Trust Assumption**: `RateLimiter.extractClientIp` reads `X-Forwarded-For` / `X-Real-IP`. If exposed directly to the public internet without a trusted reverse proxy overwriting those headers, an attacker could rotate spoofed `X-Forwarded-For` values. Adding a `TRUST_PROXY=true/false` config flag and falling back to the kernel `peer_addr` from `accept()` is recommended for direct-exposure deployments.
5. **Single Serialized `libpq` Connection + Transitional PBKDF2 Rows**: PostgreSQL writes currently share a mutex-protected `PgClient` connection (sufficient for single-node regional load; a production multi-connection pool like PgBouncer is recommended at national scale), and 37 historical test rows in `equiwelldb` retain `pbkdf2$10000$` hashes until lazy re-hash on next login.
