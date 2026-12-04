# EquiWell — Request Lifecycle & System Execution Flows

> Visual trace of all 15 runtime flows mapped directly to actual Zig functions and source files.

---

## 1. Server Startup & PostgreSQL 18 Connection Flow (`main.zig` -> `application.zig` -> `database.zig` -> `server.zig`)

```mermaid
sequenceDiagram
    participant OS as Windows / Linux OS
    participant Main as src/main.zig:main
    participant App as src/app/application.zig:Application.create
    participant Cfg as src/config/config.zig:Config.initFromEnv
    participant DB as src/database/database.zig:Database.initWithPostgres
    participant PG as PostgreSQL 18 (equiwelldb)
    participant Srv as src/server/server.zig:Server.start

    OS->>Main: Launch Equiwell_02.exe
    Main->>App: Application.create(page_allocator)
    App->>Cfg: Read HOST, PORT, DB_*, JWT_SECRET, RATE_LIMIT_*
    App->>App: Production Secret Guard (exit if prod + dev defaults)
    App->>DB: Database.initWithPostgres(conninfo + "connect_timeout=2")
    DB->>PG: PQconnectdb()
    alt PostgreSQL Reachable
        PG-->>DB: CONNECTION_OK
        DB->>PG: loadFromPostgres() SELECT 8 tables + sync atomic IDs
        PG-->>DB: Rows hydrated into cache
    else PostgreSQL Offline / Timeout
        PG-->>DB: PostgresConnectionFailed
        DB->>DB: pg = null, requires_durable_storage = true (Degraded Read-Only Mode)
        DB->>DB: SeedData.seed* baseline fixtures
    end
    App->>App: Wire 6 Repos -> 9 Services -> Middleware -> Router -> Server
    Main->>Srv: Server.start()
    Srv->>Srv: NetOs.initSubsystems() + createListenerSocket(127.0.0.1:8080)
    Srv->>Srv: WorkerPool.init(16 threads, 256 queue) -> Enter accept() loop
```

---

## 2. User Registration & Login -> Argon2id + HS256 JWT Issuance

```mermaid
sequenceDiagram
    participant Client as Postman
    participant Route as user_routes.zig
    participant Svc as user_service.zig
    participant Pwd as password.zig
    participant JWT as jwt.zig
    participant Repo as user_repository.zig
    participant PG as PostgreSQL 18

    Note over Client,PG: A. Registration (POST /api/v1/users/register)
    Client->>Route: handleRegister() - Parse JSON + Validation.isValidEmail/Password
    Route->>Svc: registerUser(name, email, password)
    Svc->>Repo: findByEmail(email) -> 400 Conflict if exists
    Svc->>Pwd: Password.hash() -> BCryptGenRandom/getrandom 16B salt + Argon2id (m=19456,t=2,p=1)
    Svc->>Repo: create(user with hardcoded .role = .viewer)
    Repo->>PG: PQexecParams INSERT INTO users ($1..$6)
    PG-->>Client: 201 Created {message, user_id}

    Note over Client,PG: B. Login (POST /api/v1/users/login)
    Client->>Route: handleLogin() - Parse JSON
    Route->>Svc: loginUser(email, password)
    Svc->>Repo: findByEmail(email) -> 401 if null
    Svc->>Pwd: Password.verify() -> Constant-time Argon2id PHC verification (rejects SHA-256)
    Svc->>JWT: JwtManager.generateToken() -> Escaped JSON + real iat/exp + HMAC-SHA256
    JWT-->>Client: 200 OK {token, expires_in: 3600, role}
```

---

## 3. Authenticated Request -> Middleware -> Router -> RBAC -> Service -> PostgreSQL -> Response

```mermaid
sequenceDiagram
    participant Client as Postman
    participant Srv as Server.handleConnection (server.zig)
    participant MW as Middleware (middleware.zig)
    participant Rtr as Router.dispatch (router.zig)
    participant Ctrl as Route Controller (routes/*.zig)
    participant Svc as Domain Service (services/*.zig)
    participant Repo as Repository (repositories/*.zig)
    participant PG as PostgreSQL 18
    participant Res as Response.sendRaw (response.zig)

    Client->>Srv: TCP Request (e.g. POST /api/v1/boreholes)
    Srv->>Srv: Init per-request ArenaAllocator (defer arena.deinit)
    Srv->>Srv: Check headers <= 8KB (431), Content-Length <= 10MB (413), no smuggling (400)
    Srv->>Srv: Tracing.resolveRequestId() | Handle OPTIONS (204) / HEAD (suppress_body)
    Srv->>MW: checkRateLimit() -> 300/60/120 per-IP FNV-1a bucket (429 if exceeded)
    Srv->>MW: authenticate() -> extractBearerToken() -> JwtManager.verifyToken()
    Srv->>Rtr: dispatch(&request, &response)
    Rtr->>Rtr: normalizePath(/api/v1 -> /) | Check isDegradedReadOnly() -> 503 on writes
    Rtr->>Ctrl: Match method+path -> handleCreateBorehole()
    Ctrl->>Ctrl: Middleware.requireAuth (401) + Rbac.isMaintenanceOrAdmin (403)
    Ctrl->>Ctrl: Parse JSON + Validation (GPS, depth, PumpType, leap-year date -> 400)
    Ctrl->>Svc: BoreholeService.createBorehole() -> Atomic ID BH-1187
    Svc->>Repo: BoreholeRepository.create() -> db.mutex.lock() + ensureWritable()
    Repo->>PG: PQexecParams INSERT INTO boreholes ($1..$12)
    PG-->>Repo: PGRES_COMMAND_OK (defer PQclear)
    Repo->>Repo: Append to db.boreholes cache + db.mutex.unlock()
    Ctrl->>Res: Response.created(json) + OWASP/CORS/RateLimit/Request-ID headers
    Res-->>Client: HTTP/1.1 201 Created
    Srv->>Srv: metrics.recordRequestComplete() + arena.deinit() + shutdownAndClose()
```

---

## 4. PostgreSQL Outage Behavior (Degraded Read-Only Fallback)

```mermaid
flowchart LR
    Req["Incoming Request while PostgreSQL Offline\n(isDegradedReadOnly() == true)"]
    Req --> Live{"GET /health/live?"}
    Live -- Yes --> R200L["200 OK (Process Alive)"]
    Live -- No --> Ready{"GET /health/ready?"}
    Ready -- Yes --> R503R["503 Service Unavailable\n(Remove from Load Balancer)"]
    Ready -- No --> Write{"Mutating Method?\nPUT/PATCH/DELETE or Mutating POST"}
    Write -- Yes --> R503W["503 Service Unavailable\n(Zero Silent Volatile Writes)"]
    Write -- No --> Read["Read-Only Endpoint\n(GET /boreholes, /dashboard/summary)"] --> R200S["200 OK (Seed Store)"]
```

---

## 5. Graceful Server Shutdown Flow (`SIGINT` / `SIGTERM` / `Ctrl+C`)

```mermaid
sequenceDiagram
    participant Op as Operator (Ctrl+C / SIGTERM)
    participant Net as NetOs (net_os.zig)
    participant Srv as Server.start (server.zig)
    participant Pool as WorkerPool.drainAndDeinit
    participant App as Application.destroy

    Op->>Net: Console Ctrl-C / SIGINT / SIGTERM
    Net->>Net: requestShutdown() -> shutdown_flag = true + close listener socket
    Note over Net: /health/ready now returns 503 Service Unavailable
    Srv->>Srv: acceptClient() returns null -> exits accept loop
    Srv->>Pool: drainAndDeinit(server, max_drain_ms=5000)
    Pool->>Pool: Wait until queued == 0 && active_requests <= 0 (up to 5s)
    Pool->>Pool: running = false, wake all 16 workers via OsSemaphore.post(), thread.join()
    Srv-->>App: Returns cleanly to main.zig defer app.destroy()
    App->>App: Database.deinit() -> PQfinish() closes PostgreSQL + NetOs.deinitSubsystems()
```
