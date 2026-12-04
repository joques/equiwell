# EquiWell — Quick Revision Sheet (11:00 AM Presentation Cheat Sheet)

---

## 1. System Architecture at a Glance
```text
Postman / Client
   └─▶ TCP Server & 16-Thread WorkerPool (src/server/server.zig, net_os.zig)
         ├─ Per-Request ArenaAllocator (0 memory leaks), 5000ms Slowloris timeout, 8KB headers / 10MB body caps
         ├─ RateLimiter (src/server/middleware.zig): 300/min General | 60/min Auth | 120/min AI
         ├─ Middleware.authenticate -> JwtManager.verifyToken (HS256 + real exp + constant-time HMAC)
         ├─ Router (src/server/router.zig): 42 canonical /api/v1/* + 42 root aliases + OPTIONS + HEAD
         │    └─ Degraded Read-Only Guard: blocks all writes with 503 if PostgreSQL is offline
         ├─ Route Controllers (src/routes/*.zig): RBAC + IDOR checks + strict JSON & field validation
         ├─ Business Services (src/services/*.zig): atomic IDs, visibility rules, domain math (MCDA, Gini)
         └─ Repositories (src/repositories/*.zig) -> libpq PQexecParams ($1..$12) -> PostgreSQL 18 (equiwelldb)
```

---

## 2. Key Files & What Each Does
| File | Role |
| :--- | :--- |
| `src/main.zig` / `src/app/application.zig` | Entry point & Dependency Injection container + production hardcoded-secret startup guard |
| `src/server/server.zig` / `net_os.zig` | Cross-platform Winsock2/POSIX TCP listener, 16-thread `WorkerPool` (256 queue), `HEAD`/`OPTIONS`, graceful shutdown |
| `src/server/router.zig` | Strips `/api/v1`, dispatches 42 routes, handles `/health*`, `/metrics*`, enforces DB outage 503 write block |
| `src/server/middleware.zig` | Per-IP FNV-1a token-bucket `RateLimiter` (`300/60/120`), JWT Bearer extraction & auth guards |
| `src/auth/jwt.zig` | HS256 JWT signing (escaped JSON, real `iat`/`exp`) & verification (`alg==HS256`, `std.json`, `constantTimeEql`, `exp > now`) |
| `src/auth/password.zig` | OWASP **Argon2id** (`m=19456 KiB`, `t=2`, `p=1`), 128-bit OS CSPRNG salt (`BCryptGenRandom`/`getrandom`), rejects SHA-256 |
| `src/auth/rbac.zig` | 5-role evaluators (`isAdmin`, `isHealthOrAdmin`, `isMaintenanceOrAdmin`, `isLeaderOrAdmin`, `isNonViewer`) |
| `src/database/postgres.zig` / `database.zig` | Native `libpq` `PQexecParams` client, startup hydration, `isDegradedReadOnly()`, `ensureWritable()`, atomic ID sequences |
| `database/schema.sql` | PostgreSQL 18 DDL: 10 tables, 10 PKs, 6 FKs, 13 indexes, `CHECK` constraints, 5 Argon2id seed accounts |
| `postman/EquiWell_Enterprise_API.postman_collection.json` | 83 executable requests, 134 `pm.test()` assertions across 11 folders (0 Python files) |

---

## 3. All 5 Existing Roles
| Role | Permitted Scope | Key Restrictions (`403`) |
| :--- | :--- | :--- |
| `admin` | Full system admin, user/role management, `PUT`/`DELETE` boreholes, all domain endpoints | None |
| `health_inspector` | Lab tests (`POST`/`GET`), usage quotas, AI siting/yield/depletion, own profile | Users, boreholes writes, telemetry, alerts, logistics, community requests |
| `maintenance_crew` | `POST`/`PATCH` boreholes, hidden boreholes (`BH-1004`), telemetry, alerts, history, logistics, routes, drilling logs/maps, AI | Users admin, `PUT`/`DELETE` boreholes, lab tests, community requests |
| `community_leader` | `POST`/`GET` community requests, AI siting/yield/depletion/feasibility, own profile | Users, borehole writes, lab tests, telemetry, alerts, logistics |
| `viewer` | Public reads (`/dashboard/summary`, visible `/boreholes`, `/allocation-metrics`, `/factors`, `/suggestions/{id}`), own profile | All writes, all AI endpoints, `/tasks/{id}`, `/users`, hidden `BH-1004` |

---

## 4. All 10 PostgreSQL 18 Tables (`equiwelldb`)
1. `users` (PK `id`, UNIQUE `email`, `CHECK` 5 roles, Argon2id PHC hashes)
2. `boreholes` (PK `id`, `CHECK` GPS/depth/pump/yield/status, `is_visible`)
3. `lab_tests` (FK `borehole_id CASCADE`, FK `inspector_id RESTRICT`)
4. `usage_quotas` (1:1 PK+FK `borehole_id CASCADE`)
5. `telemetry_records` (FK `borehole_id CASCADE`, `CHECK` battery `0..100`)
6. `maintenance_alerts` (FK `borehole_id CASCADE`, `CHECK` urgency)
7. `yield_history` (FK `borehole_id CASCADE`, annual yields)
8. `community_requests` (PK `id`, `CHECK` urgency)
9. `siting_suggestions` (PK `id`, `CHECK` confidence `0..100`)
10. `drilling_logs` (PK `id`, empirical field strike/yield data)

---

## 5. Essential HTTP Status Codes
- **`200 OK`**: Successful read, update, patch, login, or delete.
- **`201 Created`**: Resource created (`register`, `boreholes`, `lab-tests`, `telemetry`, `community-requests`, `suggestions/generate`, training data).
- **`202 Accepted`**: Async AI siting job dispatched (`/ai/siting-tasks/async`).
- **`204 No Content`**: CORS `OPTIONS` preflight.
- **`400 Bad Request`**: Malformed JSON, invalid bounds/date (`2026-02-29`), invalid enum, duplicate email, conflicting `Content-Length`.
- **`401 Unauthorized`**: Missing/invalid/tampered/expired/`alg:none` JWT or wrong login password.
- **`403 Forbidden`**: Valid JWT, but insufficient RBAC role or IDOR attempt (`GET`/`PUT /users/USR-001` as Viewer).
- **`404 Not Found`**: Unknown route, nonexistent ID, or hidden borehole (`BH-1004`) accessed by non-staff.
- **`413 Payload Too Large`**: `Content-Length > 10 MB`.
- **`429 Too Many Requests`**: Rate limit exceeded (`300`/`60`/`120`) + `Retry-After` header.
- **`431 Header Fields Too Large`**: HTTP headers `> 8 KB`.
- **`503 Service Unavailable`**: PostgreSQL offline (Degraded Read-Only write rejection or `/health/ready`), graceful shutdown drain, or 256-slot worker queue full.

---

## 6. 20 Hard Supervisor Questions — Fast Answers
1. **Why Zig?** Zero-GC native binary (~20 MB RSS), sub-15 ms latency, direct C `libpq`/OS crypto interop, explicit error handling, 0 third-party packages.
2. **AuthN vs. AuthZ?** AuthN = who you are (JWT -> `401`); AuthZ = what you can do (RBAC + ownership -> `403`).
3. **Why not SHA-256 for passwords?** Too fast on GPUs. We use OWASP **Argon2id** (`19 MiB` RAM, `t=2`, `p=1`, 128-bit OS CSPRNG salt) and strictly reject SHA-256.
4. **Why constant-time comparison?** Prevents timing side-channel leaks in both `Password.verify` and `JwtManager.verifyToken`.
5. **Can someone edit JWT `role` to `admin`?** No — HMAC-SHA256 signature verification fails (`401`).
6. **How is `alg: none` blocked?** Header JSON is parsed and strictly checked for `alg == "HS256"`.
7. **How is JWT claim injection blocked?** `appendJsonEscaped()` on generation + `std.json.parseFromSlice()` on verification.
8. **How is IDOR blocked?** `GET`/`PUT /users/{id}` check `isAdmin || sub == id` (`403`); hidden `BH-1004` returns `404` to non-staff.
9. **How is SQL injection blocked?** Native `libpq` `PQexecParams` (`$1..$12`) binary parameter binding — never string concatenation.
10. **What are your rate limits?** `300/min` General, `60/min` Auth, `120/min` AI; client override headers are deleted/ignored.
11. **Why isn't CORS enough for API security?** Browsers enforce CORS; Postman, `curl`, and attackers ignore it.
12. **What happens if PostgreSQL goes down?** Degraded Read-Only Fallback Mode: `/health/live = 200`, `/health/ready = 503`, reads serve seed data, **all writes return `503`** (zero silent data loss).
13. **How do you prevent memory leaks?** Per-request `ArenaAllocator` + `defer arena.deinit()`, verified by 17 native `std.testing.allocator` tests (0 leaks).
14. **How do you handle concurrency?** Bounded 16-thread `WorkerPool` (256 queue), `OsSemaphore`, atomic counters, `db.mutex`.
15. **How do you defend against Slowloris?** `5000 ms` `SO_RCVTIMEO`/`SO_SNDTIMEO` kernel socket timeouts.
16. **Repository vs. Service?** Repository = SQL & storage lock; Service = business rules, atomic IDs, multi-repo orchestration.
17. **Why `CASCADE` on boreholes but `RESTRICT` on inspectors?** Deleting a borehole removes orphan telemetry/lab tests; `RESTRICT` protects statutory water-safety inspector audit trails.
18. **How many endpoints?** 42 canonical `/api/v1/*` + 42 root aliases + `OPTIONS` + `HEAD`.
19. **Any Python test files left?** Zero Python test files (all 10 deleted); verified via Postman Desktop & Newman (`83/83`, `134/134` pass).
20. **Honest limitations?** TLS at reverse proxy; stateless JWT lacks revocation denylist; AI webhook needs HMAC before DB writes; `X-Forwarded-For` assumes trusted proxy; single mutex-guarded `libpq` connection (PgBouncer recommended at scale).

---

## 7. Key Terminology
- **Argon2id**: Memory-hard password hashing standard (RFC 9106) resisting GPU/ASIC & side-channel attacks.
- **CSPRNG**: Cryptographically Secure Pseudo-Random Number Generator (`BCryptGenRandom` / `getrandom`).
- **HMAC-SHA256**: Keyed cryptographic hash guaranteeing JWT integrity and authenticity.
- **IDOR**: Insecure Direct Object Reference — accessing another user's resource by altering an ID parameter.
- **PHC Format**: Modular password hash string encoding algorithm, version, cost params, salt, and hash.
- **Slowloris**: DoS attack holding connections open slowly to exhaust server threads.
- **ArenaAllocator**: Allocator freeing all allocations for one request simultaneously in O(1) via `deinit()`.
