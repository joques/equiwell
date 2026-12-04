# EquiWell — Complete Project Architecture

---

## 1. What EquiWell Is & The Real-World Problem It Solves

**EquiWell** (*EquiWell Intelligent Groundwater Allocation & Borehole Lifecycle Platform*) is an enterprise backend REST API engineered to monitor, maintain, certify, and equitably allocate rural groundwater infrastructure — specifically tailored for the **Kunene Region of northwestern Namibia** (serving settlements including Opuwo, Okangwati, Sesfontein, Epupa Falls, and Otjondeka).

### The Kunene Region Groundwater Challenge
- **Extreme aridity & dispersed pastoral communities**: Villages rely on deep drilled boreholes powered by solar arrays, diesel generators, hybrid systems, or manual handpumps.
- **Maintenance delays**: Broken pumps (e.g., cracked diesel cylinder heads or sheared handpump levers) often go unreported or untracked until livestock and residents face critical water distress.
- **Water-safety risks**: Without traceable laboratory certification for *E. coli*, arsenic, and fluoride, communities risk consuming unsafe water.
- **Inequitable access & blind drilling**: Drilling new boreholes without spatial hydrogeological scoring (lineament density, lithology, rainfall recharge, slope gradient, population distance) wastes funding and deepens inequality (measured by the Gini coefficient).

---

## 2. Major System Objectives

1. **Unified Asset Lifecycle Management**: Track every borehole's GPS coordinates, depth, pump type, yield (`L/h`), operational status, visibility, and maintenance history.
2. **Water Safety & Compliance**: Record and audit official laboratory potability certificates and monthly extraction quotas.
3. **Proactive IoT Maintenance**: Ingest sensor telemetry (drawdown, recovery time, solar battery, flow rate) and automatically generate critical repair alerts on pump anomalies.
4. **Equitable Allocation & Field Logistics**: Compute regional Gini equity / water-stress metrics, log emergency community requests, and generate 4x4 / 20-ton drilling rig transit routes and terrain feasibility assessments.
5. **AI & Hydrogeological Decision Support**: Provide Multi-Criteria Decision Analysis (MCDA) siting recommendations, yield inference, 10-year aquifer depletion simulations, and empirical drilling log ingestion.
6. **Production-Grade Security, Performance & Reliability**: Deliver a memory-safe, zero-GC native Zig server backed by PostgreSQL 18 with Argon2id passwords, HS256 JWTs, 5-role RBAC, IDOR guards, rate limiting, and safe DB outage handling.

---

## 3. Functional Modules (9 Domain Modules)

| Module | Source Services & Routes | Core Capabilities |
| :--- | :--- | :--- |
| **1. Health & Observability** | `router.zig`, `metrics.zig`, `tracing.zig` | `/health`, `/health/live`, `/health/ready`, `/metrics` (JSON), `/metrics/prometheus` (OpenMetrics 0.0.4), `X-Request-ID` |
| **2. Dashboard Analytics** | `dashboard_routes.zig`, `borehole_service.zig` | Real-time counts of total, working, broken, and maintenance-required boreholes |
| **3. Identity & Users (RBAC)** | `user_routes.zig`, `user_service.zig`, `src/auth/*` | Registration, Argon2id login, HS256 JWT issuance, paginated user directory, owner/admin profile updates, admin role elevation |
| **4. Borehole Asset Registry** | `borehole_routes.zig`, `borehole_service.zig` | Full CRUD, pagination/sorting/search, visibility concealment for restricted assets (`BH-1004`) |
| **5. Water Quality & Quotas** | `health_routes.zig`, `health_service.zig` | *E. coli*/arsenic/fluoride lab certificates & monthly aquifer extraction quotas |
| **6. Telemetry & Maintenance** | `maintenance_routes.zig`, `telemetry_service.zig`, `maintenance_service.zig` | IoT sensor ingestion, automatic critical alert generation, repair alert queue, yearly yield histories |
| **7. Equity & Community** | `allocation_routes.zig`, `allocation_service.zig`, `community_service.zig` | Regional Gini coefficient, water stress index, traditional authority emergency requests |
| **8. Logistics & Routing** | `logistics_routes.zig`, `logistics_service.zig`, `google_maps.zig` | Terrain difficulty profiles, 4x4 route calculations, turn-by-turn navigation & Google Maps URLs |
| **9. AI Siting & Hydrogeology** | `ai_routes.zig`, `ai_service.zig`, `src/domain/*`, `ai_worker.zig` | MCDA factors, siting suggestions, yield prediction, depletion risk simulation, async AI tasks, drilling logs & GIS layers, rig terrain feasibility |

---

## 4. Technical Architecture Diagram

```mermaid
flowchart TD
    Client["Postman Desktop / Mobile / Web Client"]
    
    subgraph Transport["1. Transport & Security Perimeter (src/server/)"]
        Net["NetOs (Winsock2 / POSIX Sockets + 5000ms Timeouts + SIGINT/SIGTERM)"]
        Pool["Bounded WorkerPool (16 Threads, 256 Queue Cap, OsSemaphore)"]
        HTTP["HTTP Parser (8KB Header Cap, 10MB Body Cap, Smuggling Defense, HEAD/OPTIONS)"]
        RL["Per-IP RateLimiter (300 General / 60 Auth / 120 AI req/min)"]
        Auth["Middleware.authenticate (HS256 JWT + Real Exp + Constant-Time HMAC)"]
        Router["Router (/api/v1 & Legacy Root + Degraded DB 503 Write Guard)"]
    end

    subgraph Controllers["2. Route Controllers (src/routes/)"]
        RC["8 Domain Controllers: RBAC + IDOR Ownership + Strict JSON & Field Validation"]
    end

    subgraph Services["3. Business Services & Domain Math (src/services/, src/domain/)"]
        SVC["9 Domain Services + MCDA, Yield ML, Depletion, Gini, Terrain Physics"]
    end

    subgraph Data["4. Repositories & Persistence (src/repositories/, src/database/)"]
        Repo["6 Thread-Safe Repositories (db.mutex + ensureWritable)"]
        PG["PgClient (Native libpq PQexecParams $1..$12)"]
        Cache["Hydrated In-Memory Read Cache + Atomic ID Sequences"]
        DB[("PostgreSQL 18 (equiwelldb)\n10 Tables, 6 FKs, 13 Indexes")]
    end

    Client --> Net --> Pool --> HTTP --> RL --> Auth --> Router --> RC --> SVC --> Repo
    Repo --> PG --> DB
    Repo --> Cache
```

---

## 5. Technology Stack & Engineering Rationale

| Technology | Selected Version | Why It Was Selected |
| :--- | :--- | :--- |
| **Zig** | `0.17.0` | Deterministic native performance (~20 MB RAM, ~13 ms average response), zero GC pauses, explicit error unions, `ArenaAllocator` leak safety, direct C ABI interop with `libpq` & OS crypto, zero third-party packages (`build.zig.zon`). |
| **PostgreSQL** | `18.3` (`equiwelldb`) | Enterprise ACID relational database enforcing `PRIMARY KEY`, `FOREIGN KEY` (`CASCADE` & `RESTRICT`), `UNIQUE`, `CHECK` constraints, and native `libpq` parameterized binary binding (`PQexecParams`). |
| **Argon2id (RFC 9106)** | `std.crypto.pwhash.argon2` (`owasp_2id`) | OWASP's #1 memory-hard password-hashing standard (`19 MiB`, `t=2`, `p=1`) with unique 128-bit OS CSPRNG salts (`BCryptGenRandom` / `getrandom`). |
| **Postman / Newman** | Collection v2.1 | Real HTTP API verification directly testable by supervisors in Postman Desktop and automated in CI via Newman — zero Python testing scripts. |

---

## 6. How All Components Communicate & Handle PostgreSQL Outages

1. **Normal Request Path**: Client TCP -> `NetOs` -> `WorkerPool` -> Per-request `ArenaAllocator` -> Header/Body/Smuggling checks -> `RateLimiter` -> `Middleware.authenticate` (JWT) -> `Router.dispatch` -> Route Controller (RBAC + IDOR + Input Validation) -> Business Service -> Repository (`db.mutex` -> `PQexecParams` to PostgreSQL 18 -> cache sync) -> `Response.sendRaw` (with OWASP headers, `X-Request-ID`, `X-RateLimit-*`) -> `arena.deinit()`.
2. **PostgreSQL Communication**: Connected via `libpq` at startup (`connect_timeout=2`), hydrating the in-memory read cache and syncing atomic sequence IDs. Every write executes parameterized SQL in PostgreSQL **first** and checks `res.isOk()` before updating RAM.
3. **PostgreSQL Outage Response (Degraded Read-Only Fallback Mode)**: If PostgreSQL is unreachable at boot (`requires_durable_storage == true` and `pg == null`), `/health/live` stays `200 OK`, `/health/ready` flips to **`503 Service Unavailable`**, baseline Kunene seed data remains readable (`200 OK`), and **all state-mutating write endpoints immediately return `503 Service Unavailable`** so the system never implies volatile RAM writes are durably saved.
