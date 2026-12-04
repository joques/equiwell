# EquiWell Source Code & File-by-File Walkthrough

> **Purpose:** Complete, verified code tour of the actual EquiWell Zig codebase so you can open any file in front of your supervisor, explain what every function does, trace any HTTP request end-to-end, and answer Zig language & memory-management questions confidently.

---

## 1. Essential Zig Concepts Used in EquiWell

Understanding these 6 Zig concepts lets you explain 95% of the codebase cleanly:

1. **Structs & Methods (`pub const Borehole = struct { ... }`)**: Zig has no classes or hidden inheritance. Data and functions live together in `struct` types (e.g., `Server`, `Router`, `Database`, `RateLimiter`). Methods take `self` (value copy) or `self: *Type` (mutable pointer).
2. **Enums with Methods (`UserRole`, `PumpType`, `BoreholeStatus`, `RateLimitTier`)**: Exhaustive compile-time enums (`src/models/user.zig`, `src/models/borehole.zig`). Every `switch` must cover every variant, preventing silent fallbacks. `fromString()` returns an optional (`?UserRole`, i.e., either a valid role or `null`), forcing callers to handle invalid input explicitly (`400 Bad Request`).
3. **Explicit Error Unions (`!T`, `try`, `catch`)**: Zig has no hidden exceptions. A function returning `!void` or `!*Application` can return either a value or an error (like `error.Conflict`, `error.Unauthorized`, `error.DatabaseUnavailable`). `try` propagates errors upward; `catch` handles them locally.
4. **Explicit Allocators & `std.heap.ArenaAllocator`**: Zig has no garbage collector. Every heap allocation takes an `std.mem.Allocator` parameter:
   - **Startup/Long-lived state** (`Application`, `Database`): uses `std.heap.page_allocator` (`src/main.zig`).
   - **Per-HTTP-Request Isolation** (`Server.handleConnection`, `src/server/server.zig#L239`): creates a fresh `var arena = std.heap.ArenaAllocator.init(self.allocator); defer arena.deinit();`. Every parsed JSON payload, formatted response string, and decoded JWT for that request lives in that arena and is freed **all at once in O(1)** when the request finishes — guaranteeing **zero per-request memory leaks**, even on error paths!
   - **Unit Tests** (`src/root.zig`): uses `std.testing.allocator`, which automatically fails any test if even 1 byte is leaked!
5. **`defer` and `errdefer`**: `defer` executes cleanup unconditionally when leaving a scope (e.g., `defer res.deinit();` calls `PQclear()` in `postgres.zig`, `defer self.db.mutex.unlock();` guarantees locks are never left stuck). `errdefer` runs cleanup only if a function exits via an error.
6. **Concurrency & Atomics**:
   - `std.atomic.Value(u64)` / `std.atomic.Value(bool)` provides lock-free counters in `Metrics`, atomic ID sequences in `Database`, and the graceful shutdown signal in `NetOs`.
   - `SpinMutex` (`server.zig`) / `Mutex` (`database.zig`) use atomic `cmpxchgWeak` + `spinLoopHint()` to synchronize the bounded `WorkerPool` ring buffer and database mutations.

---

## 2. Build, Root & Entry-Point Files

### `build.zig` & `build.zig.zon`
- **Purpose**: Declarative Zig `0.17.0` build script (`build.zig`) and package manifest (`build.zig.zon`).
- **Key facts**:
  - `build.zig.zon` has **zero third-party Zig package dependencies** — eliminating external package supply-chain vulnerabilities.
  - `build.zig` defines library module `Equiwell_02` (`src/root.zig`), executable `Equiwell_02` (`src/main.zig`), links `libc`, and on Windows links `ws2_32` (Winsock2 TCP sockets), `bcrypt` (`BCryptGenRandom` OS CSPRNG), and PostgreSQL 18 `libpq` (`C:/Program Files/PostgreSQL/18/lib`).
  - Defines `zig build` (Debug), `zig build -Doptimize=ReleaseSafe` (production binary with runtime safety checks), `zig build -Dtarget=x86_64-linux-gnu` (Linux ELF cross-compile), and `zig build test` (runs all unit tests in `src/root.zig` and `src/main.zig`).

### `src/main.zig` (14 lines)
- **Purpose**: Lean application entry point.
- **Execution**: Obtains `std.heap.page_allocator`, invokes `Application.create(allocator)`, schedules `defer app.destroy()`, and blocks in `try app.start()` until `SIGINT`/`SIGTERM` triggers graceful shutdown.

### `src/root.zig`
- **Purpose**: Public module export tree and central native Zig test suite (`17` `test` blocks covering JWT signing/verification/claim-injection/expiry, OWASP Argon2id hashing & SHA-256 rejection, Gini coefficient, MCDA suitability, input validation, metrics counters & Prometheus exposition, IPv4 & graceful shutdown state, per-IP rate limiting, pagination/sorting, request tracing & OWASP headers, 5-role RBAC matrix, full zero-leak domain lifecycle, and degraded DB read-only fallback).

---

## 3. Core Directory & File-by-File Breakdown

### `src/app/application.zig` — Dependency Injection Container
- **Struct**: `Application` owns every subsystem (`Config`, `Logger`, `Metrics`, `*Database`, all 6 repositories, 2 integration adapters, `JwtManager`, `RateLimiter`, `Middleware`, all 9 domain services, `Router`, `Server`).
- **`Application.create(allocator)`**:
  1. Loads env overrides via `Config.initFromEnv(allocator)`.
  2. **Production Secret Guard**: If `config.environment == .production` and `jwt_secret` or `db_password` still match dev defaults, logs `[FATAL]` and returns `error.InsecureProductionConfiguration`.
  3. Initializes PostgreSQL (`Database.initWithPostgres`) with `connect_timeout=2` if `database_url` starts with `"postgres"`, otherwise initializes in-memory store.
  4. Wires Repositories -> Integrations -> `JwtManager` & `RateLimiter` (`300/60/120`) -> `Middleware` -> Services -> `Router` -> `Server`.
- **`Application.start()`** delegates to `self.server.start()`; **`Application.destroy()`** cleanly disconnects PostgreSQL (`self.db.deinit()`) and frees `Application`.

### `src/config/config.zig` — Runtime Configuration
- **Struct**: `Config` + `Environment` enum (`development`, `staging`, `production`, `testing`).
- **Key Function**: `Config.initFromEnv(allocator)` reads cross-platform environment variables (`GetEnvironmentVariableA` on Windows, `getenv` on POSIX) for `HOST`, `PORT`, `JWT_SECRET`, `ENVIRONMENT`, `DATABASE_URL`, `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER`, `DB_PASSWORD`, `GOOGLE_MAPS_API_KEY`, `AI_WORKER_URL`, `RATE_LIMIT_PER_MIN` (default `300`), `RATE_LIMIT_AUTH_PER_MIN` (default `60`), `RATE_LIMIT_AI_PER_MIN` (default `120`). Malformed numeric env vars safely fall back to defaults instead of crashing.

### `src/server/` — Native Cross-Platform HTTP & Concurrency Engine
| File | Key Types & Functions | Purpose & Failure Behavior |
| :--- | :--- | :--- |
| **`net_os.zig`** | `OsSemaphore`, `NetOs` (`initSubsystems`, `createListenerSocket`, `acceptClient`, `configureClientSocket`, `recv`, `send`, `requestShutdown`, `shutdownAndClose`) | Cross-platform abstraction over Winsock2 (`ws2_32.dll` + `SetConsoleCtrlHandler`) and Linux POSIX sockets (`signal(SIGINT/SIGTERM)` + `sem_t`). Sets `SO_REUSEADDR` and `5000ms` `SO_RCVTIMEO`/`SO_SNDTIMEO`. |
| **`server.zig`** | `WorkerPool` (`16` threads, `256` queue capacity, `post`, `workerThreadFn`, `drainAndDeinit`), `Server` (`start`, `processSocket`, `handleConnection`) | Main TCP accept loop dispatches sockets to bounded `WorkerPool` (returns `503` if queue full). Each worker reads up to `8 KB` headers (`431` if exceeded), validates `Content-Length` against smuggling (`400`) & `10 MB` cap (`413`), resolves `X-Request-ID`, handles `OPTIONS` (`204`) and `HEAD` (`suppress_body=true`), enforces `RateLimiter` (`429`), runs `Middleware.authenticate`, dispatches via `Router`, catches `error.DatabaseUnavailable` (`503`), records metrics, frees request `ArenaAllocator`, and closes the socket. |
| **`router.zig`** | `Router.normalizePath()`, `Router.dispatch()` | Strips `/api/v1` prefix so all 42 canonical routes and 42 legacy root aliases hit identical handlers. Serves `/health`, `/health/live`, `/health/ready`, `/metrics`, `/metrics/prometheus`. Enforces **Degraded Read-Only Fallback Mode** (blocks all state-mutating writes with `503` when PostgreSQL is offline). Dispatches remaining routes to `src/routes/*.zig` or returns `404`. |
| **`middleware.zig`** | `RateLimiter` (`classifyPath`, `extractClientIp`, `check`), `Middleware` (`checkRateLimit`, `authenticate`, `requireAuth`, `requireAdmin`, `requireNonViewer`) | Enforces per-IP `300/60/120` rate limits in a lock-protected 256-slot FNV-1a table (zero heap allocations). Extracts Bearer JWT and verifies signature/expiry. |
| **`request.zig`** | `Request`, `getQueryParam(key)` | Holds parsed HTTP method, path, full URL, raw headers, body slice, optional verified `user: ?TokenPayload`, `request_id`, and request `allocator`. |
| **`response.zig`** | `Response` (`sendRaw`, `ok`, `created`, `accepted`, `noContent`, `badRequest`, `unauthorized`, `forbidden`, `notFound`, `payloadTooLarge`, `tooManyRequests`, `requestHeaderFieldsTooLarge`, `internalError`, `serviceUnavailable`) | Formats HTTP/1.1 responses with `Content-Length`, `X-Request-ID`, `X-RateLimit-*`, and OWASP/CORS headers. Suppresses body bytes automatically when `suppress_body == true` (`HEAD`). |
| **`cors.zig`** | `Cors.headers`, `Cors.formatHeaders` | Supplies CORS + OWASP hardening headers (`nosniff`, `DENY`, `HSTS`, `no-referrer`, `CSP`, `no-store`). |

### `src/auth/` — Cryptographic Identity & Access Control
| File | Key Types & Functions | Purpose |
| :--- | :--- | :--- |
| **`jwt.zig`** | `TokenPayload`, `JwtManager` (`generateToken`, `verifyToken`), `appendJsonEscaped`, `constantTimeEql` | Signs/verifies HS256 JWTs with JSON escaping, strict `alg == "HS256"`, structural JSON parsing, real wall-clock `iat`/`exp`, and constant-time HMAC comparison. |
| **`password.zig`** | `Password` (`hash`, `hashWithSalt`, `verify`, `verifyArgon2id`, `verifyPbkdf2`), `fillCsprngBytes` | OWASP Argon2id (`m=19456, t=2, p=1`, 16-byte OS CSPRNG salt, PHC format) + constant-time verify; rejects ordinary fast SHA-256. |
| **`rbac.zig`** | `Rbac` (`extractBearerToken`, `hasPermission`, `isAdmin`, `isHealthOrAdmin`, `isMaintenanceOrAdmin`, `isLeaderOrAdmin`, `isNonViewer`) | Centralized 5-role authorization evaluators used by all route controllers. |
| **`permissions.zig`** | `Permission` enum (`18` domain capabilities), `isGranted(role)` | Declarative mapping of fine-grained domain permissions to the 5 roles. |

### `src/routes/` — HTTP Controllers (8 Files)
Each controller validates auth/RBAC/IDOR, parses & validates JSON/query/path inputs via `std.json.parseFromSlice` + `Validation`, calls a Service, and formats the JSON response:
- `dashboard_routes.zig` (`handleSummary`)
- `user_routes.zig` (`handleRegister`, `handleLogin`, `handleListUsers`, `handleGetUserById`, `handleUpdateUser`, `handleUpdateUserRole`, `handleDeleteUser`)
- `borehole_routes.zig` (`handleGetBoreholes`, `handleGetBoreholeById`, `handleCreateBorehole`, `handleUpdateBorehole`, `handlePatchBorehole`, `handleDeleteBorehole`)
- `health_routes.zig` (`handleCreateLabTest`, `handleGetLabTests`, `handleGetUsageQuota`)
- `maintenance_routes.zig` (`handleIngestTelemetry`, `handleGetMaintenanceAlerts`, `handleGetYieldHistory`)
- `allocation_routes.zig` (`handleGetAllocationMetrics`, `handleGetCommunityRequests`, `handleCreateCommunityRequest`)
- `logistics_routes.zig` (`handleGetBoreholeLogistics`, `handleCalculateRoute`, `handleGoogleMapsDirections`)
- `ai_routes.zig` (`handleGetFactors`, `handleGenerateSuggestion`, `handleGetSuggestionById`, `handlePredictYield`, `handleAquiferDepletionRisk`, `handleAsyncSitingTask`, `handleGetTaskStatus`, `handleSitingCompleteCallback`, `handleIngestDrillingLogs`, `handleIngestYieldMaps`, `handleTerrainFeasibility`)

### `src/services/` — Business Logic Layer (9 Files)
Coordinates atomic ID generation (`Ids`), domain rules, calculations, integrations, and repositories:
- `user_service.zig`, `borehole_service.zig`, `health_service.zig`, `telemetry_service.zig` (auto-creates `critical` maintenance alert when `solar_battery_level < 10` or `flow_rate_lpm <= 0`), `maintenance_service.zig`, `allocation_service.zig`, `community_service.zig`, `logistics_service.zig`, `ai_service.zig`.

### `src/repositories/` & `src/database/` — Persistence Layer
- **Repositories (6 files)**: `user_repository.zig`, `borehole_repository.zig`, `lab_repository.zig`, `telemetry_repository.zig`, `allocation_repository.zig`, `community_repository.zig` — acquire `db.mutex`, verify `ensureWritable()`, execute parameterized PostgreSQL queries via `PgClient.execParamsSlice`, check `res.isOk()`, and update the synchronized in-memory cache.
- **`src/database/postgres.zig`**: Cross-platform C ABI wrapper (`PgClient`, `PgResult`) around `libpq` (`PQconnectdb`, `PQexec`, `PQexecParams`, `PQclear`, `PQfinish`).
- **`src/database/database.zig`**: `Database` struct managing `pg: ?*PgClient`, `requires_durable_storage`, `isDegradedReadOnly()`, `ensureWritable()`, `loadFromPostgres()`, and atomic sequence generators.
- **`src/database/seed.zig`**: Kunene Region baseline fixtures (5 Argon2id users, 4 boreholes including hidden `BH-1004`, lab test, alerts, community request, siting suggestion) used for unit tests and read-only emergency fallback.
- **`src/database/migrations.zig`**: Schema version marker (`current_version = 1`; SQL DDL lives in `database/schema.sql`).

### `src/models/`, `src/domain/`, `src/integrations/`, `src/observability/`, `src/utils/`
- **`src/models/`** (8 files): Pure data structs/enums (`user.zig`, `borehole.zig`, `health.zig`, `telemetry.zig`, `allocation.zig`, `logistics.zig`, `community.zig`, `ai.zig`).
- **`src/domain/`** (7 files): Pure scientific algorithms — `hydrogeology/` (`factors.zig`, `mcda.zig`, `yield_prediction.zig`, `depletion.zig`), `equity/` (`gini.zig`, `water_stress.zig`), `terrain/` (`feasibility.zig`).
- **`src/integrations/`** (3 files): External adapters — `google_maps.zig`, `ai_worker.zig`, `iot.zig`.
- **`src/observability/`** (3 files): `metrics.zig` (lock-free atomic counters + JSON & OpenMetrics 0.0.4 formatter), `tracing.zig` (sanitized `X-Request-ID`), `logger.zig`.
- **`src/utils/`** (5 files): `validation.zig`, `pagination.zig` (`?limit=&offset=&page=&sort_by=&order=&search=&envelope=`), `ids.zig`, `datetime.zig`, `json.zig`.
- **`src/errors/api_error.zig`**: Standardized API error taxonomy.

### Project Support Directories (`postman/`, `tests/`, `.github/workflows/`, `docs/`)
- **`postman/`**: `EquiWell_Enterprise_API.postman_collection.json` (83 requests, 134 assertions), `EquiWell_Local.postman_environment.json`, `POSTMAN_TESTING_GUIDE.md`.
- **`tests/`**: Native Zig tests (`unit/`, `integration/`, `e2e/`) and k6 load scripts (`performance/*.js`). **Zero Python test files.**
- **`.github/workflows/ci-release-gate.yml`**: Automated CI pipeline running `zig fmt`, `zig build test`, PostgreSQL 18 + `npx newman run`, and Trivy scan.
- **`start-server.ps1` & `run-postman-tests.ps1`**: One-command PowerShell server launcher and Postman/Newman verification runner.

---

## 4. Tracing One Complete Request End-to-End (`POST /api/v1/boreholes`)

1. **TCP Accept (`server.zig: Server.start`)**: Accepts client TCP socket, sets `5000ms` socket timeout (`NetOs.configureClientSocket`), queues socket into 16-thread `WorkerPool`.
2. **HTTP Parsing & Security Perimeter (`server.zig: Server.handleConnection`)**: Creates per-request `ArenaAllocator`, validates headers (`<= 8 KB`) and `Content-Length` (`<= 10 MB`), resolves `X-Request-ID`, runs `Middleware.checkRateLimit` (`300/min` general tier), runs `Middleware.authenticate` -> `JwtManager.verifyToken` populates `req.user` (`USR-001`, `.admin`).
3. **Routing & Outage Guard (`router.zig: Router.dispatch`)**: Strips `/api/v1` -> `/boreholes`. Checks `isDegradedReadOnly()` (if PostgreSQL offline, immediately returns `503`). Matches `POST /boreholes` -> calls `borehole_routes.handleCreateBorehole`.
4. **Controller Validation & RBAC (`routes/borehole_routes.zig`)**: Calls `Middleware.requireAuth` and `Rbac.isMaintenanceOrAdmin` (`403` for Viewer/Health Inspector/Community Leader). Parses JSON body with `std.json.parseFromSlice`, validates name, GPS bounds, depth (`<= 2000m`), enum `PumpType`, yield, and ISO leap-year date.
5. **Service Business Logic (`services/borehole_service.zig`)**: Atomically increments `next_borehole_seq`, formats ID (`BH-1187`), constructs `Borehole` struct, calls `BoreholeRepository.create`.
6. **Repository & PostgreSQL 18 (`repositories/borehole_repository.zig` -> `database/postgres.zig`)**: Acquires `db.mutex`, verifies `ensureWritable()`, executes parameterized `INSERT INTO boreholes ... VALUES ($1..$12)` via `PQexecParams`, verifies `res.isOk()`, appends to in-memory cache, releases lock.
7. **HTTP Response & Cleanup (`server/response.zig` -> `server/server.zig`)**: Sends `HTTP/1.1 201 Created` with `{"message":"...","borehole_id":"BH-1187"}`, OWASP headers, `X-RateLimit-*`, and `X-Request-ID`. `defer arena.deinit()` frees all request memory; `metrics.recordRequestComplete()` updates atomic counters; `NetOs.shutdownAndClose` closes the TCP connection.
