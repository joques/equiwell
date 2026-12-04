# EquiWell Supervisor Presentation Guide & 65-Question Defense Bank

> **Presentation Window:** 15–20 minutes (including live Postman Desktop + PostgreSQL 18 demonstration)  
> **Tone:** Speak naturally like a confident systems & backend engineer explaining code you built and audited yourself.

---

## PART 1: 15–20 MINUTE PRESENTATION SCRIPT

### Section 1: Introduction (1 min)
- **What to say:** *"Good morning. Today I am presenting EquiWell — a production-oriented backend platform for intelligent groundwater management and borehole lifecycle tracking, built natively in Zig 0.17 with PostgreSQL 18 persistence and verified end-to-end through Postman."*
- **What to show:** Open `docs/knowledge-transfer/01-PROJECT-ARCHITECTURE.md` (Mermaid architecture diagram).
- **Key terms:** Layered clean architecture, native HTTP backend, PostgreSQL 18 (`libpq`), 5-role RBAC.

### Section 2: Real-World Problem & Motivation (1.5 min)
- **What to say:** *"In Namibia's arid Kunene Region, rural communities depend heavily on boreholes for drinking water and livestock. When a solar pump or diesel borehole fails, or when water becomes contaminated with E. coli, arsenic, or high fluoride, fragmented spreadsheets delay maintenance and cause inequitable water access. EquiWell unifies borehole registries, water-safety lab certificates, IoT pump telemetry, field logistics, community emergency requests, and spatial siting analytics into a single secure REST API."*
- **What to show:** `database/schema.sql` seed data (Opuwo, Okangwati, Sesfontein, Epupa Falls).

### Section 3: System Objectives (1 min)
- **What to say:** *"Our four core engineering objectives were: (1) high performance and memory safety with zero garbage-collection pauses; (2) durable relational storage in PostgreSQL 18 with strict schema constraints; (3) defense-in-depth server security covering authentication, RBAC, IDOR, SQL injection, rate limiting, and outage safety; and (4) reproducible API testing directly in Postman without Python wrapper scripts."*

### Section 4: Technology Stack (1 min)
- **What to say:** *"The backend is written in Zig 0.17 with zero third-party Zig packages — linking only standard OS networking (`ws2_32` / POSIX), OS cryptographic RNG (`bcrypt` / `getrandom`), and PostgreSQL 18's native C driver `libpq`. We store all durable state in PostgreSQL 18 (`equiwelldb`) and verify all HTTP contracts through Postman Desktop and Newman CLI."*
- **What to show:** `build.zig` and `build.zig.zon`.

### Section 5: System Architecture (2 min)
- **What to say:** *"EquiWell follows a strict 5-layer Clean Architecture: Transport & Security Perimeter (`src/server/`), Route Controllers (`src/routes/`), Business Services (`src/services/`), Storage Repositories (`src/repositories/`), and PostgreSQL 18 (`src/database/`). Every layer has a single responsibility, so security checks, validation, business logic, and SQL never bleed into each other."*
- **What to show:** `src/app/application.zig` showing dependency wiring.

### Section 6: Zig Backend Implementation (2 min)
- **What to say:** *"Instead of spawning an unbounded thread per request, `server.zig` uses a bounded 16-thread `WorkerPool` with a 256-connection ring buffer backed by an OS semaphore. Each incoming request executes inside its own `ArenaAllocator`, which frees every byte allocated for that request in a single `defer arena.deinit()` call — eliminating memory leaks even when invalid payloads fail mid-request. Native `zig build test` validates 17 unit and security suites under `std.testing.allocator` with zero memory leaks."*
- **What to show:** `src/server/server.zig` (`WorkerPool` and `handleConnection`).

### Section 7: PostgreSQL 18 Database Design (2 min)
- **What to say:** *"Our PostgreSQL 18 database `equiwelldb` has 10 normalized tables, 10 primary keys, 6 foreign keys, 13 B-Tree indexes, and database-level `CHECK` constraints on GPS coordinates, borehole depths, pump types, battery percentages, and urgency levels. Borehole deletion cascades cleanly to dependent telemetry and lab records, while deleting a health inspector referenced by a lab certificate is blocked by `FOREIGN KEY RESTRICT` to preserve statutory audit trails."*
- **What to show:** Mermaid ER diagram in `03-DATABASE-AND-SCHEMA-EXPLANATION.md` and `database/schema.sql`.

### Section 8: API Functionality (1.5 min)
- **What to say:** *"The router exposes 42 canonical `/api/v1/*` endpoints plus 42 backward-compatible root aliases, global `OPTIONS` CORS preflight, and RFC 9110 `HEAD` support. Collection endpoints support `?limit=`, `?offset=`, `?page=`, `?sort_by=`, `?order=`, `?search=`, and `?envelope=true`. Operational observability is exposed via both JSON `/api/v1/metrics` and OpenMetrics 0.0.4 `/api/v1/metrics/prometheus`."*
- **What to show:** `src/server/router.zig`.

### Section 9: User Roles & RBAC (1.5 min)
- **What to say:** *"We enforce strictly 5 domain roles: `admin`, `health_inspector`, `maintenance_crew`, `community_leader`, and `viewer`. Registration always assigns `viewer`; only an admin can elevate roles. Every protected route enforces deny-by-default authorization — for instance, a health inspector can record lab tests but gets `403 Forbidden` on telemetry or logistics, while a maintenance technician can submit telemetry and calculate routes but gets `403 Forbidden` on water lab tests or admin-only deletions."*
- **What to show:** RBAC matrix in `05-SECURITY-MASTERCLASS.md` and `src/auth/rbac.zig`.

### Section 10: Security Architecture (3 min — Emphasize Strongly!)
- **What to say:** *"Because server security is critical, we implemented defense in depth across 7 layers:*
  1. *Passwords use OWASP Argon2id (`19 MiB` memory-hard, `t=2`, `p=1`, unique 128-bit OS CSPRNG salt, constant-time verify) — ordinary fast SHA-256 is completely rejected.*
  2. *JWT tokens use HS256 with JSON-escaped claim serialization, strict `alg == HS256` validation, structural JSON parsing to prevent claim injection, real wall-clock `exp` enforcement, and constant-time HMAC verification.*
  3. *IDOR protection enforces user-ownership checks on `GET`/`PUT /users/{id}` and hides restricted boreholes like `BH-1004` (`404`) from non-staff.*
  4. *All SQL writes use native `libpq` `PQexecParams` binary parameter binding (`$1..$12`) to neutralize SQL injection.*
  5. *Per-IP token-bucket rate limiting enforces `300/min` general, `60/min` auth, and `120/min` AI limits, ignoring untrusted client override headers.*
  6. *HTTP transport enforces `8 KB` header caps (`431`), `10 MB` body caps (`413`), duplicate `Content-Length` smuggling rejection (`400`), `5000ms` Slowloris timeouts, and full OWASP security headers.*
  7. *If PostgreSQL goes offline, the server enters Degraded Read-Only Fallback Mode: `/health/ready` switches to `503` and every state-mutating write returns `503` so we never silently lose data in volatile RAM."*
- **What to show:** `src/auth/password.zig`, `src/auth/jwt.zig`, `src/server/middleware.zig`.

### Section 11–12: Live Postman Desktop & PostgreSQL Demo (3–4 min)
- **What to say:** *"Let me demonstrate this live — with zero Python scripts."*
- **What to show:** Run `.\start-server.ps1` -> Open Postman Desktop -> Run `GET /health/ready` -> Login as Admin & Viewer -> Show `403 Forbidden` IDOR block when Viewer tries `PUT /users/USR-001` -> Run `POST /boreholes` -> Run `psql SELECT` to prove the row is in PostgreSQL 18 -> Run `DELETE` -> Or click **Run Collection** to watch all **83/83 requests & 134/134 assertions pass**.

### Section 13–14: Honest Limitations & Conclusion (1 min)
- **What to say:** *"To be transparent about production roadmap items: TLS termination is delegated to a reverse proxy; JWTs are stateless without a server-side revocation blacklist; the AI worker callback needs HMAC webhook verification before writing to the DB; `X-Forwarded-For` assumes a trusted reverse proxy; and multi-node scaling would add a PgBouncer connection pool. Overall, EquiWell is a clean, memory-safe, PostgreSQL-backed Zig API ready for further production integration. I welcome your questions."*

---

## PART 2: 65 SUPERVISOR QUESTIONS & SOURCE-VERIFIED ANSWERS

### A. Project Purpose & Architecture (Q1–Q6)
1. **What real-world problem does EquiWell solve?**  
   In Namibia's arid Kunene Region, borehole failures, unmonitored water contamination (*E. coli*, arsenic, fluoride), and uneven water distribution threaten rural communities. EquiWell centralizes asset registries, water quality certification, IoT telemetry alerts, field logistics, community requests, and spatial siting analytics in one secure API.
2. **Why did you choose a Clean / Layered Architecture?**  
   Separating Transport (`server/`), Controllers (`routes/`), Business Logic (`services/`), Persistence (`repositories/`), and Database (`database/`) isolates changes: swapping in-memory storage for PostgreSQL 18 required updating only `database/` and `repositories/`, without rewriting route handlers or auth logic.
3. **What is the difference between a Repository and a Service?**  
   A **Repository** (`borehole_repository.zig`) only reads/writes storage (`db.mutex`, `PQexecParams`, cache sync). A **Service** (`borehole_service.zig`, `telemetry_service.zig`) implements business workflows—like generating sequential IDs, hiding restricted boreholes from non-staff, or automatically creating a `critical` maintenance alert when telemetry reports battery `< 10%` or flow `<= 0`.
4. **Why is `Application` (`src/app/application.zig`) structured as a dependency container?**  
   It performs explicit constructor dependency injection at startup (`Config` -> `Database` -> `Repositories` -> `Services` -> `Router` -> `Server`), avoiding hidden global mutable state and making every service unit-testable in isolation.
5. **How does the system handle both `/api/v1/*` and legacy root paths?**  
   `Router.normalizePath()` (`src/server/router.zig#L66`) strips `/api/v1` before dispatch, so `/api/v1/boreholes` and `/boreholes` execute the exact same handler, preserving 100% backward compatibility with older clients.
6. **What domain calculations are implemented natively in `src/domain/`?**  
   Multi-Criteria Decision Analysis (`mcda.zig`), geological factor weights (`factors.zig`), ML yield inference heuristics (`yield_prediction.zig`), aquifer depletion simulation (`depletion.zig`), Gini fairness coefficient (`gini.zig`), water stress classification (`water_stress.zig`), and 20-ton drilling rig slope feasibility (`feasibility.zig`).

### B. Zig Language & Source-Code Organization (Q7–Q13)
7. **Why did you choose Zig instead of Python, Node.js, or Java?**  
   Zig compiles to a tiny, zero-GC native executable (~20 MB RSS, sub-15 ms average latency) with direct C ABI interop (`libpq`, Winsock2, `BCryptGenRandom`), explicit error handling, compile-time exhaustive `switch` checks, and zero third-party dependency bloat (`0` packages in `build.zig.zon`).
8. **How does EquiWell prevent memory leaks without a garbage collector?**  
   Every HTTP request in `Server.handleConnection` allocates exclusively from a local `std.heap.ArenaAllocator` paired with `defer arena.deinit()`. All JSON parse trees, strings, and response buffers are freed deterministically when the connection completes. `zig build test` also runs all 17 suites under `std.testing.allocator`, which flags even a 1-byte leak as a build failure.
9. **What is the difference between `zig build` (Debug) and `zig build -Doptimize=ReleaseSafe`?**  
   `Debug` disables compiler optimizations for fast builds and debugging. `ReleaseSafe` enables machine-code optimization *while keeping* runtime safety checks (integer overflow, out-of-bounds slice access, null unwrap checks), making it ideal for security-critical backend servers.
10. **How does Zig's error handling differ from `try/catch` exceptions?**  
    Errors are explicit return values (`!T`). Nothing throws silently; callers must explicitly propagate (`try`) or handle (`catch`) every error path, such as `error.Conflict`, `error.Unauthorized`, `error.DatabaseUnavailable`, or `error.InsecureProductionConfiguration`.
11. **How does EquiWell achieve Windows + Linux cross-platform portability?**  
    `src/server/net_os.zig`, `src/auth/password.zig`, `src/config/config.zig`, `src/observability/metrics.zig`, and `src/database/postgres.zig` branch on `@import("builtin").os.tag == .windows` at compile time — choosing Winsock2/`BCryptGenRandom`/`libpq.dll` on Windows and POSIX sockets/`getrandom`/`dlopen("libpq.so.5")` on Linux.
12. **How are unique entity IDs generated safely under concurrency?**  
    `Database` maintains `std.atomic.Value(usize)` sequence counters (`next_user_seq`, `next_borehole_seq`, etc.) initialized during `loadFromPostgres` to `max_existing_id + 1`. `fetchAdd(1, .monotonic)` guarantees collision-free IDs across all 16 worker threads.
13. **What does `defer` vs. `errdefer` do in your code?**  
    `defer` always runs at scope exit (e.g., `defer res.deinit()` calls `PQclear`, `defer self.db.mutex.unlock()` releases locks). `errdefer` runs only if the function exits with an error (e.g., `errdefer closeSocket(sock)` in `NetOs.createListenerSocket`).

### C. HTTP Server & Networking (Q14–Q20)
14. **How does the server handle multiple concurrent clients?**  
    `Server.start()` accepts TCP sockets on the main thread and enqueues them into a bounded **16-thread `WorkerPool`** (`QUEUE_CAPACITY = 256`) synchronized by `SpinMutex` and an OS kernel semaphore (`OsSemaphore`).
15. **What happens if more than 256 connections arrive simultaneously and saturate the queue?**  
    `pool.post(client_socket)` returns `false`; `Server.start` increments `metrics.queue_rejections`, immediately responds with **`503 Service Unavailable`** ("Server is under heavy load"), and closes the socket cleanly rather than crashing or spawning unlimited threads.
16. **How does the server defend against Slowloris attacks?**  
    Immediately after `accept()`, `NetOs.configureClientSocket()` applies `5,000 ms` `SO_RCVTIMEO` and `SO_SNDTIMEO` kernel timeouts, so a slow attacker holding a socket open is automatically evicted after 5 seconds without starving the worker pool.
17. **How does the server prevent HTTP request smuggling?**  
    `Server.handleConnection` scans every header line case-insensitively for `Content-Length:`. It rejects non-digit values (`400`), empty values (`400`), and **conflicting duplicate `Content-Length` headers** (`400`).
18. **How does `HEAD` work in your server?**  
    In `src/server/server.zig#L375`, `HEAD` requests set `response.suppress_body = true` and dispatch through the matching `GET` route. `Response.sendRaw` computes and sends the full `Content-Length` header and status code (`200 OK`), then omits the body bytes per RFC 9110.
19. **How does `OPTIONS` work?**  
    `Server.handleConnection` intercepts `OPTIONS` immediately and returns `204 No Content` with `Access-Control-Allow-Origin`, `Access-Control-Allow-Methods: GET, HEAD, POST, PUT, PATCH, DELETE, OPTIONS`, and `Access-Control-Allow-Headers`.
20. **How does graceful shutdown work when you press `Ctrl+C`?**  
    `SetConsoleCtrlHandler` (Windows) or `SIGINT`/`SIGTERM` (Linux) calls `NetOs.requestShutdown()`, which sets atomic `shutdown_flag = true` and closes the listener socket. `/health/ready` flips to `503`, the accept loop exits, `WorkerPool.drainAndDeinit(server, 5000)` waits up to 5 seconds for active requests to finish, joins all 16 threads, and `app.destroy()` calls `PQfinish()` to close PostgreSQL cleanly.

### D. PostgreSQL & Database Schema (Q21–Q28)
21. **How does Zig talk to PostgreSQL 18?**  
    Directly via PostgreSQL's native C client library `libpq` (`src/database/postgres.zig`) using `PQconnectdb`, `PQexec`, `PQexecParams`, `PQntuples`, `PQgetvalue`, `PQclear`, and `PQfinish` — no ORM overhead.
22. **How do you prove Postman actually writes to PostgreSQL and not just RAM?**  
    Create a borehole via Postman `POST /api/v1/boreholes`, note the returned `borehole_id`, and run `SELECT id, name, pump_type, yield_lph, status FROM boreholes WHERE id = '<id>';` in `psql` or pgAdmin 4. Update/patch/delete via Postman and re-run the SQL query to see live changes—and restart the server to confirm records survive process restart.
23. **How many tables exist in `equiwelldb` and how are they related?**  
    10 tables (`users`, `boreholes`, `lab_tests`, `usage_quotas`, `telemetry_records`, `maintenance_alerts`, `yield_history`, `community_requests`, `siting_suggestions`, `drilling_logs`), with 10 PKs, 6 FKs (`1:1` on `usage_quotas`, `1:N` on the rest), and 13 B-Tree indexes.
24. **Why does `lab_tests` use `ON DELETE CASCADE` for `borehole_id` but `RESTRICT` for `inspector_id`?**  
    If a borehole is removed, its dependent lab records cannot exist without it (`CASCADE` prevents orphans). Conversely, you must never silently erase or orphan a health inspector's identity from signed drinking-water safety certificates (`RESTRICT` blocks deleting a referenced inspector).
25. **Why does the schema include `CHECK` constraints if the Zig server already validates input?**  
    Defense in depth: even if another tool, migration script, or future microservice writes directly to PostgreSQL, `CHECK` constraints enforce valid roles, GPS bounds, depth `(0, 2000]`, pump types, statuses, battery `[0, 100]`, and urgency levels inside the database engine itself.
26. **What happens if a PostgreSQL `INSERT` or `UPDATE` fails mid-flight?**  
    Repositories execute `pg.execParamsSlice` **first** and check `if (!res.isOk()) return error.DatabaseUnavailable;` **before** mutating the in-memory slice. `Server.handleConnection` catches `error.DatabaseUnavailable` and returns `503 Service Unavailable`, so RAM and PostgreSQL never diverge.
27. **How are backups and restorations handled?**  
    Standard PostgreSQL `pg_dump` exports SQL backups and `psql -v ON_ERROR_STOP=1` restores into isolated databases (verified in Phase 3 with `10/10` table count parity).
28. **Is there a connection pool for PostgreSQL?**  
    **Honest answer (Limitation):** Currently `Database` holds a single mutex-serialized `*PgClient` connection, which guarantees thread safety for `libpq` on a single regional node. For multi-node high-write production scale, placing **PgBouncer** in front of PostgreSQL or implementing an internal connection pool is recommended.

### E. Authentication & JWT (Q29–Q36)
29. **What is the difference between authentication and authorization?**  
    Authentication verifies *identity* (`who you are` -> `401 Unauthorized` on failure). Authorization verifies *permissions* (`what you are allowed to do` -> `403 Forbidden` on failure).
30. **Why use JWT instead of server-side sessions/cookies?**  
    JWTs are stateless, work natively with REST APIs, mobile clients, and Postman (`Authorization: Bearer <token>`), avoid CSRF vulnerabilities associated with browser cookies, and allow any worker thread or server instance to verify requests without a database lookup.
31. **Explain the 3 parts of a JWT and what HMAC-SHA256 does.**  
    `Header.Payload.Signature`. Header declares `{"alg":"HS256","typ":"JWT"}`. Payload holds claims (`sub`, `name`, `email`, `role`, `iat`, `exp`). Signature is `HMAC-SHA256(secret, header_b64 + "." + payload_b64)` — a keyed cryptographic hash that proves integrity and authenticity without encrypting the payload.
32. **What happens if someone decodes a JWT, edits `"role":"viewer"` to `"role":"admin"`, and sends it back?**  
    Because they do not have the server's `jwt_secret`, they cannot generate a valid HMAC-SHA256 signature for the modified payload. `JwtManager.verifyToken` recomputes the expected HMAC, `constantTimeEql` returns `false`, and the server returns **`401 Unauthorized`**.
33. **How do you prevent `alg: none` downgrade attacks?**  
    `verifyToken` requires exactly 3 non-empty dot-separated parts, Base64-decodes and parses the header JSON, and rejects any token whose `alg` field is not strictly `"HS256"`.
34. **What is JWT claim injection, and how did you prevent it?**  
    If a user sets their name to `Bob","role":"admin","x":"` and a server formats JSON raw and parses claims via `indexOf`, the signed JWT can be tricked into granting admin access. EquiWell prevents this by escaping all string values via `appendJsonEscaped()` on generation AND parsing with strict `std.json.parseFromSlice()` on verification (proven by native Zig test).
35. **How is token expiration enforced?**  
    `generateToken` sets `iat = currentUnixTime()` and `exp = iat + 3600` using real OS wall-clock time. `verifyToken` rejects any token where `parsed.value.exp <= currentUnixTime()`.
36. **Can a compromised JWT be revoked immediately before it expires?**  
    **Honest answer (Limitation):** Not yet. Because JWTs are stateless, a stolen token stays valid until `exp` (1 hour). Adding a Redis/PostgreSQL token denylist or shorter 15-minute access tokens + revocable refresh tokens is a documented production improvement.

### F. Password Security (Q37–Q42)
37. **What password hashing algorithm does EquiWell use and why?**  
    **Argon2id (RFC 9106)** via Zig stdlib `std.crypto.pwhash.argon2` with OWASP's recommended `owasp_2id` parameters (`m = 19,456 KiB` [19 MiB], `t = 2` passes, `p = 1` lane, 32-byte key). It is memory-hard and resistant to both GPU cracking and cache-timing attacks.
38. **Why is ordinary SHA-256 unacceptable for password storage?**  
    SHA-256 is designed for speed (billions of hashes/second on consumer GPUs). EquiWell **strictly rejects** ordinary SHA-256 in `Password.verify`, and all 5 seed accounts were upgraded to Argon2id PHC hashes (`0` SHA-256 rows remain in `equiwelldb`).
39. **Why do you use a unique random salt per password?**  
    A unique 128-bit (16-byte) salt ensures two users with identical passwords produce completely different hashes, defeating rainbow tables and preventing attackers from cracking multiple accounts simultaneously.
40. **How are salts generated securely?**  
    Via OS CSPRNG: `BCryptGenRandom` (`BCRYPT_USE_SYSTEM_PREFERRED_RNG`) on Windows and `getrandom()` on Linux (`src/auth/password.zig`). If the OS CSPRNG fails, hashing fails closed (`error.CsprngFailure`) instead of using a predictable seed.
41. **Why is constant-time comparison important in `Password.verify` and `JwtManager.verifyToken`?**  
    Standard string comparison (`==`) exits on the first differing byte, creating nanosecond timing differences that attackers can statistically measure (timing side-channel attack). `constantTimeEql` XORs every byte across the entire slice so comparison time is constant regardless of where bytes differ.
42. **Why does `Password.verify` still have a `pbkdf2$` branch?**  
    37 historical test accounts in `equiwelldb` were created earlier with PBKDF2-HMAC-SHA256 (`10,000` rounds). Retaining constant-time `pbkdf2$` verification (enforcing `rounds >= 10,000`) preserves backward compatibility for existing accounts while all new registrations and all 5 core seed accounts use Argon2id.

### G. RBAC & Endpoint Permissions (Q43–Q48)
43. **What are the 5 roles in EquiWell?**  
    `admin`, `health_inspector`, `maintenance_crew`, `community_leader`, and `viewer` (`src/models/user.zig`).
44. **What happens when a user sends an unauthorized vs. forbidden request?**  
    No token / invalid token / expired token -> **`401 Unauthorized`**. Valid token, but wrong role or trying to access another user's private profile -> **`403 Forbidden`**.
45. **How does EquiWell prevent privilege escalation during registration or profile update?**  
    `UserService.registerUser` hardcodes `.role = .viewer`. `user_routes.handleUpdateUser` only deserializes `name` and `email` (mass-assignment immunity). Only `admin` can call `PATCH /users/{id}/role`.
46. **Can a `maintenance_crew` user delete a borehole or view water lab tests?**  
    No. `DELETE /boreholes/{id}` and `PUT /boreholes/{id}` require `admin` (`403` for maintenance crew). Water lab tests (`/lab-tests`) and `/usage-quotas` require `health_inspector` or `admin` (`403` for maintenance crew).
47. **Can a `viewer` run AI yield prediction or poll async AI tasks?**  
    No. All AI compute routes (`/suggestions/generate`, `/ai/predict-yield`, `/ai/aquifer-depletion-risk`, `/ai/siting-tasks/async`, `/ai/routes/terrain-feasibility`, `/tasks/{id}`) enforce `Rbac.isNonViewer` (`403 Forbidden` for viewers).
48. **Are there any unauthenticated POST endpoints besides login/register?**  
    Yes: `POST /api/v1/callbacks/ai/siting-complete` (an AI worker callback stub returning a static acknowledgment without modifying the database). We document adding HMAC webhook signature verification before enabling DB writes on this route.

### H. IDOR & SQL Injection (Q49–Q53)
49. **What is IDOR and how does EquiWell stop it on `/users/{id}`?**  
    IDOR (Insecure Direct Object Reference) occurs when a user changes an ID in a URL to access someone else's data. Both `GET /users/{id}` and `PUT /users/{id}` check `Rbac.isAdmin(req.user.?) or std.mem.eql(u8, req.user.?.sub, user_id)` — blocking `USR-005` from reading or overwriting `USR-001` with `403 Forbidden`.
50. **How does EquiWell stop IDOR on hidden boreholes?**  
    Borehole `BH-1004` has `is_visible = false`. `GET /boreholes` filters it out for non-staff, and `GET /boreholes/BH-1004` returns **`404 Not Found`** to public/non-staff callers (preventing asset existence disclosure) while returning `200 OK` to `admin` and `maintenance_crew`.
51. **How does EquiWell protect against SQL injection?**  
    Every repository uses `PgClient.execParamsSlice()` (`libpq` `PQexecParams`), sending SQL templates (`$1..$12`) and parameter values separately over PostgreSQL's wire protocol so user input is never parsed as SQL syntax.
52. **What if an attacker sends `' OR 1=1 --` in the login email field?**  
    First, `Validation.isValidEmail()` rejects spaces and invalid characters with **`400 Bad Request`**. Second, even if it bypassed validation, user lookup compares strings safely in memory and writes use `PQexecParams`.
53. **Could an attacker inject JSON control characters into a JWT or response?**  
    In `jwt.zig`, `appendJsonEscaped()` escapes quotes, backslashes, and control characters before signing. *(Honest limitation: route handlers outside `jwt.zig` still use `std.fmt.allocPrint` for JSON responses; migrating all route serializers to a shared JSON escaper is a recommended enhancement.)*

### I. Rate Limiting, CORS & Validation (Q54–Q57)
54. **How does EquiWell enforce rate limits, and what are the exact limits?**  
    A spinlock-protected 256-slot FNV-1a per-IP, per-tier 60-second window counter (`src/server/middleware.zig`) enforces **300 req/min** (General), **60 req/min** (Auth), and **120 req/min** (AI), returning **`429 Too Many Requests`** + `Retry-After` when exceeded. Health and metrics probes are exempt.
55. **Can an external client bypass rate limiting by sending a custom header?**  
    No. The old `X-RateLimit-Test-Limit` code was completely deleted from `middleware.zig`. Sending `X-RateLimit-Test-Limit: 999999` is ignored (verified live in Postman & `rate-limit-proof.txt`). *(Limitation: `X-Forwarded-For` assumes deployment behind a trusted reverse proxy that overwrites it.)*
56. **Why is CORS not sufficient for API security?**  
    CORS is only a browser policy protecting users' browsers from cross-site JavaScript. Non-browser clients (`curl`, Postman, Python, attackers) completely ignore CORS headers, so real API security relies on JWT, RBAC, IDOR checks, and rate limiting.
57. **How does input validation prevent bad dates or NaN floats?**  
    `Validation.isValidDate()` enforces `YYYY-MM-DD`, leap-year rules (`2024-02-29` valid, `2026-02-29` rejected with `400`), and per-month day caps (`2026-04-31` rejected). `Validation.isFiniteFloat()` rejects `NaN` and `±Infinity`.

### J. Reliability & Database Outage Handling (Q58–Q60)
58. **What happens if PostgreSQL goes offline?**  
    On startup timeout (`connect_timeout=2`), `Database.isDegradedReadOnly()` becomes `true`. `/health/live` stays `200 OK`, `/health/ready` returns **`503 Service Unavailable`**, read-only seed queries continue returning `200 OK`, and **every state-mutating write returns `503 Service Unavailable`** so the server never falsely claims volatile RAM writes are durably saved.
59. **Why return `503 Service Unavailable` instead of `500 Internal Server Error` during a DB outage?**  
    `503` explicitly communicates a temporary dependency unavailability to clients, load balancers, and Kubernetes readiness probes (telling them to pause traffic/retry safely), whereas `500` implies an unexpected software bug.
60. **What prevents someone from accidentally deploying to production with hardcoded dev secrets?**  
    `Application.create()` checks `if (config.environment == .production)` and refuses to start (`error.InsecureProductionConfiguration`, exit code `1`) if `JWT_SECRET` or `DB_PASSWORD` still equal development defaults.

### K. Postman & Testing (Q61–Q63)
61. **How do you prove Postman is communicating with a real server and not mocks?**  
    The PowerShell terminal shows live `[PostgreSQL] Connected...` and `Listening on http://127.0.0.1:8080`, Postman hits `127.0.0.1:8080`, stopping the server causes immediate `ECONNREFUSED`, and `psql` confirms live rows appearing/updating/deleting in PostgreSQL 18.
62. **Why did you eliminate Python test scripts?**  
    To align testing with real industry HTTP testing workflows: native compiled Zig tests (`zig build test`, `17/17`) cover internal unit/crypto/memory-leak safety, while **Postman Desktop & Newman** (`83/83` requests, `134/134` assertions) verify every live HTTP endpoint and RBAC rule directly against the running binary.
63. **How would you investigate a failed API request in production?**  
    Capture the `X-Request-ID` response header returned to the client, check `/api/v1/metrics` or `/api/v1/metrics/prometheus` for spikes in `4xx`/`5xx`/`queue_rejections`, check `/api/v1/health/ready` to verify PostgreSQL connectivity, and inspect server stderr logs and PostgreSQL logs.

### L. GitHub, Deployment & Maintenance (Q64–Q65)
64. **How is the project built and verified in CI?**  
    `.github/workflows/ci-release-gate.yml` runs 3 automated gates: (1) `zig fmt --check`, `zig build test`, Debug + ReleaseSafe builds; (2) real `postgres:18` service container + idempotent `schema.sql` + ReleaseSafe binary + `npx newman run` Postman collection; and (3) Aqua Trivy filesystem vulnerability scan.
65. **How can EquiWell be deployed to Linux containers?**  
    The repository includes a `Dockerfile` and `docker-compose.yml`, and the Zig backend cross-compiles cleanly to `x86_64-linux-gnu` (`zig-out-linux/bin/Equiwell_02`) using POSIX sockets, `getrandom`, and dynamic `libpq.so.5` loading.
