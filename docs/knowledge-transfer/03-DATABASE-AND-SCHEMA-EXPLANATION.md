# EquiWell Database & PostgreSQL 18 Schema Masterclass

> **Scope:** Complete, source-verified reference of EquiWell's live **PostgreSQL 18** database (`equiwelldb`), exact schema (`database/schema.sql`), Zig `libpq` persistence layer (`src/database/postgres.zig`, `src/database/database.zig`), repository SQL statements (`src/repositories/*.zig`), and step-by-step live persistence proof for your supervisor.  
> *(Zero real passwords, secrets, or sensitive credentials are disclosed in this document.)*

---

## 1. Model vs. Repository vs. Service vs. Database Table

A classic supervisor question is: *"Why do you have Models, Repositories, Services, and SQL Tables separately?"*

| Layer | File Location | Responsibility | Concrete Example (`Borehole`) |
| :--- | :--- | :--- | :--- |
| **Database Table** | `database/schema.sql` | Durable relational storage on disk in PostgreSQL 18, enforcing `PRIMARY KEY`, `FOREIGN KEY`, `CHECK`, `NOT NULL`, `UNIQUE`, and B-Tree indexes. | `CREATE TABLE boreholes (...)` in `equiwelldb` |
| **Model** | `src/models/borehole.zig` | Pure in-memory Zig data structure (`struct` / `enum`) representing the shape of a domain entity with compile-time type safety. Zero SQL or HTTP logic. | `pub const Borehole = struct { id, name, lat, lng, depth_m, pump_type, yield_lph, status, ... }` |
| **Repository** | `src/repositories/borehole_repository.zig` | Data-access boundary: acquires `db.mutex`, calls `ensureWritable()`, executes parameterized `libpq` SQL (`PQexecParams`) against PostgreSQL, and synchronizes the in-memory read cache. | `BoreholeRepository.create()`, `.findById()`, `.listAll()`, `.update()`, `.patchStatus()`, `.delete()` |
| **Service** | `src/services/borehole_service.zig` | Business logic & workflow coordination: generates atomic IDs (`BH-1006`), applies visibility policies (`visible_only = !is_admin_or_staff`), computes dashboard aggregates, and coordinates multiple repositories. | `BoreholeService.createBorehole()`, `.getDashboardSummary()` |

---

## 2. Entity-Relationship Diagram (Mermaid ER)

Verified directly from `database/schema.sql` (10 tables, 10 primary keys, 6 foreign keys, 13 secondary indexes):

```mermaid
erDiagram
    users {
        varchar id PK
        varchar name "NOT NULL"
        varchar email UK "NOT NULL"
        varchar password_hash "NOT NULL (Argon2id PHC)"
        varchar role "CHECK 5 roles"
        timestamptz created_at "DEFAULT CURRENT_TIMESTAMP"
    }

    boreholes {
        varchar id PK
        varchar name "NOT NULL"
        double lat "CHECK -90..90"
        double lng "CHECK -180..180"
        double depth_m "CHECK 0..2000"
        varchar pump_type "CHECK solar|diesel|hand_pump|hybrid"
        integer yield_lph "CHECK >= 0"
        varchar status "CHECK working|broken|maintenance_required"
        varchar water_quality "DEFAULT untested"
        date implemented_date "NOT NULL"
        date last_maintained
        boolean is_visible "DEFAULT TRUE"
    }

    lab_tests {
        varchar id PK
        varchar borehole_id FK "ON DELETE CASCADE"
        varchar inspector_id FK "REFERENCES users(id) RESTRICT"
        date test_date "NOT NULL"
        boolean e_coli_detected "DEFAULT FALSE"
        double arsenic_mg_l "DEFAULT 0.0"
        double fluoride_mg_l "DEFAULT 0.0"
        boolean is_safe_for_consumption "DEFAULT TRUE"
        timestamptz created_at
    }

    usage_quotas {
        varchar borehole_id PK,FK "1:1 ON DELETE CASCADE"
        bigint monthly_quota_liters "NOT NULL"
        bigint current_usage_liters "DEFAULT 0"
        varchar status "DEFAULT normal"
        varchar billing_period "NOT NULL"
    }

    telemetry_records {
        varchar id PK
        varchar borehole_id FK "ON DELETE CASCADE"
        double drawdown_m "NOT NULL"
        integer recovery_time_mins "NOT NULL"
        smallint solar_battery_level "CHECK 0..100"
        double flow_rate_lpm "NOT NULL"
        timestamptz timestamp
    }

    maintenance_alerts {
        serial id PK
        varchar borehole_id FK "ON DELETE CASCADE"
        varchar borehole_name "NOT NULL"
        varchar status "DEFAULT open"
        text issue "NOT NULL"
        timestamptz reported_at
        varchar urgency "CHECK low|medium|high|critical"
    }

    yield_history {
        serial id PK
        varchar borehole_id FK "ON DELETE CASCADE"
        smallint year "NOT NULL"
        integer average_yield_lph "NOT NULL"
    }

    community_requests {
        varchar id PK
        varchar community_name "NOT NULL"
        varchar contact_person "NOT NULL"
        varchar contact_phone "NOT NULL"
        text issue "NOT NULL"
        varchar urgency "CHECK low|medium|high|critical"
        varchar status "DEFAULT under_review"
        timestamptz submitted_at
    }

    siting_suggestions {
        varchar id PK
        varchar target_area "NOT NULL"
        varchar status "DEFAULT complete"
        double recommended_lat "NOT NULL"
        double recommended_lng "NOT NULL"
        smallint confidence_score "CHECK 0..100"
        text justification "NOT NULL"
        timestamptz created_at
    }

    drilling_logs {
        varchar id PK
        varchar borehole_code "NOT NULL"
        double lat "NOT NULL"
        double lng "NOT NULL"
        double total_depth_m "NOT NULL"
        double water_strike_depth_m "NOT NULL"
        integer tested_yield_lph "NOT NULL"
        double static_water_level_m "NOT NULL"
        timestamptz created_at
    }

    boreholes ||--o{ lab_tests : "has water tests (1:N)"
    users ||--o{ lab_tests : "certified by inspector (1:N)"
    boreholes ||--o| usage_quotas : "has monthly quota (1:1)"
    boreholes ||--o{ telemetry_records : "emits IoT readings (1:N)"
    boreholes ||--o{ maintenance_alerts : "triggers repair alerts (1:N)"
    boreholes ||--o{ yield_history : "tracks annual yield (1:N)"
```

---

## 3. Complete Table-by-Table Specification (All 10 Tables)

### 1. `users`
- **Purpose**: Stores registered accounts, OWASP Argon2id password hashes, and 5-tier RBAC roles.
- **Primary Key**: `id VARCHAR(50)` (e.g., `USR-001`).
- **Constraints**: `email VARCHAR(255) UNIQUE NOT NULL`; `name`, `password_hash`, `role`, `created_at` all `NOT NULL`; `CHECK (role IN ('admin', 'health_inspector', 'maintenance_crew', 'community_leader', 'viewer'))`; `created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP`.
- **Indexes**: `idx_users_email ON users(email)`, `idx_users_role ON users(role)`.
- **Relationships**: One-to-Many parent to `lab_tests(inspector_id)` (restricts deleting an inspector referenced by certified lab tests).
- **Zig Access**: `UserRepository` (`src/repositories/user_repository.zig`) -> `UserService` -> `/users/register`, `/users/login`, `/users`, `/users/{id}`, `/users/{id}/role`.

### 2. `boreholes`
- **Purpose**: Core spatial registry of physical groundwater assets across the Kunene Region.
- **Primary Key**: `id VARCHAR(50)` (e.g., `BH-1001`).
- **Constraints**:
  - `CHECK (lat >= -90.0 AND lat <= 90.0)` and `CHECK (lng >= -180.0 AND lng <= 180.0)`
  - `CHECK (depth_m > 0 AND depth_m <= 2000.0)`
  - `CHECK (pump_type IN ('solar', 'diesel', 'hand_pump', 'hybrid'))`
  - `CHECK (yield_lph >= 0)` (Default `0`)
  - `CHECK (status IN ('working', 'broken', 'maintenance_required'))`
  - `water_quality VARCHAR(50) NOT NULL DEFAULT 'untested'`, `is_visible BOOLEAN NOT NULL DEFAULT TRUE`, `implemented_date DATE NOT NULL`, `last_maintained DATE` (nullable).
- **Indexes**: `idx_boreholes_status`, `idx_boreholes_pump_type`, `idx_boreholes_coords(lat, lng)`, `idx_boreholes_visible`.
- **Relationships**: Parent to `lab_tests` (1:N), `usage_quotas` (1:1), `telemetry_records` (1:N), `maintenance_alerts` (1:N), `yield_history` (1:N) — all `ON DELETE CASCADE`.
- **Zig Access**: `BoreholeRepository` -> `BoreholeService`, `HealthService`, `TelemetryService`, `MaintenanceService`, `LogisticsService` -> `/boreholes*`, `/dashboard/summary`.

### 3. `lab_tests`
- **Purpose**: Water quality potability certificates (*E. coli*, arsenic, fluoride) issued by health inspectors.
- **Primary Key**: `id VARCHAR(50)` (e.g., `LAB-2026-081`).
- **Foreign Keys**: `borehole_id REFERENCES boreholes(id) ON DELETE CASCADE`; `inspector_id REFERENCES users(id)` (`NO ACTION` / `RESTRICT` — preserves audit trail of who certified drinking water).
- **Constraints & Defaults**: `e_coli_detected BOOLEAN DEFAULT FALSE`, `arsenic_mg_l DOUBLE PRECISION DEFAULT 0.0`, `fluoride_mg_l DOUBLE PRECISION DEFAULT 0.0`, `is_safe_for_consumption BOOLEAN DEFAULT TRUE`, `test_date DATE NOT NULL`.
- **Indexes**: `idx_lab_tests_borehole`, `idx_lab_tests_date`.
- **Zig Access**: `LabRepository` -> `HealthService` -> `POST/GET /boreholes/{id}/lab-tests`.

### 4. `usage_quotas`
- **Purpose**: Monthly groundwater extraction quota limits per borehole (prevents over-extraction of fragile aquifers).
- **Primary Key & Foreign Key (1:1)**: `borehole_id VARCHAR(50) PRIMARY KEY REFERENCES boreholes(id) ON DELETE CASCADE`.
- **Columns**: `monthly_quota_liters BIGINT NOT NULL`, `current_usage_liters BIGINT NOT NULL DEFAULT 0`, `status VARCHAR(50) NOT NULL DEFAULT 'normal'`, `billing_period VARCHAR(50) NOT NULL`.
- **Zig Access**: `HealthService.getUsageQuota()` -> `GET /boreholes/{id}/usage-quotas`. *(Note: currently `HealthService.getUsageQuota` validates borehole existence in the repository and returns a deterministic quota structure; direct SQL read/write on `usage_quotas` is a future enhancement.)*

### 5. `telemetry_records`
- **Purpose**: Time-series smart water meter and solar pump IoT sensor readings.
- **Primary Key**: `id VARCHAR(50)` (e.g., `TEL-00001`).
- **Foreign Key**: `borehole_id REFERENCES boreholes(id) ON DELETE CASCADE`.
- **Constraints**: `CHECK (solar_battery_level >= 0 AND solar_battery_level <= 100)`; `drawdown_m DOUBLE PRECISION`, `recovery_time_mins INTEGER`, `flow_rate_lpm DOUBLE PRECISION`, `timestamp TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP`.
- **Index**: Composite `idx_telemetry_borehole_time ON telemetry_records(borehole_id, timestamp DESC)` (optimized for newest-first sensor queries).
- **Zig Access**: `TelemetryRepository.createTelemetry()` -> `TelemetryService.ingestTelemetry()` -> `POST /boreholes/{id}/telemetry`.

### 6. `maintenance_alerts`
- **Purpose**: Automated and manual fault alerts when boreholes fail (auto-created by `TelemetryService` if `solar_battery_level < 10` or `flow_rate_lpm <= 0.0`).
- **Primary Key**: `id SERIAL PRIMARY KEY` (auto-incrementing integer).
- **Foreign Key**: `borehole_id REFERENCES boreholes(id) ON DELETE CASCADE`.
- **Constraints**: `CHECK (urgency IN ('low', 'medium', 'high', 'critical'))`, `status DEFAULT 'open'`, `reported_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP`.
- **Indexes**: `idx_maintenance_alerts_status`, `idx_maintenance_alerts_urgency`.
- **Zig Access**: `TelemetryRepository.listAlerts()`, `.createAlert()` -> `MaintenanceService` / `TelemetryService` -> `GET /maintenance-alerts`.

### 7. `yield_history`
- **Purpose**: Historical annual average borehole yield (`L/h`) for tracking long-term aquifer decline.
- **Primary Key**: `id SERIAL PRIMARY KEY`.
- **Foreign Key**: `borehole_id REFERENCES boreholes(id) ON DELETE CASCADE`.
- **Columns**: `year SMALLINT NOT NULL`, `average_yield_lph INTEGER NOT NULL`.
- **Zig Access**: `MaintenanceService.getYieldHistory()` -> `GET /boreholes/{id}/history`. *(Note: table exists and is seeded in PostgreSQL; the current service verifies borehole existence and returns structured multi-year telemetry entries.)*

### 8. `community_requests`
- **Purpose**: Emergency groundwater intervention requests submitted by village headmen (`community_leader`).
- **Primary Key**: `id VARCHAR(50)` (e.g., `COM-REQ-101`).
- **Constraints**: `CHECK (urgency IN ('low', 'medium', 'high', 'critical'))`, `status DEFAULT 'under_review'`, `submitted_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP`.
- **Indexes**: `idx_community_requests_status`, `idx_community_requests_urgency`.
- **Zig Access**: `CommunityRepository` -> `CommunityService` -> `POST/GET /community-requests`.

### 9. `siting_suggestions`
- **Purpose**: AI / MCDA recommended coordinates and geological justifications for drilling new boreholes.
- **Primary Key**: `id VARCHAR(50)` (e.g., `SUG-1001`).
- **Constraints**: `CHECK (confidence_score >= 0 AND confidence_score <= 100)`, `status DEFAULT 'complete'`.
- **Zig Access**: `AiService.generateSuggestion()`, `.getSuggestionById()` -> `POST /suggestions/generate`, `GET /suggestions/{id}`.

### 10. `drilling_logs`
- **Purpose**: Empirical geological field drilling logs (total depth, water strike depth, static water level, tested yield) ingested to train ML yield models.
- **Primary Key**: `id VARCHAR(50)` (e.g., `DLOG-00001`).
- **Columns**: `borehole_code VARCHAR(50)`, `lat`, `lng`, `total_depth_m`, `water_strike_depth_m`, `tested_yield_lph`, `static_water_level_m`, `created_at TIMESTAMPTZ`.
- **Zig Access**: `AiService.ingestDrillingLog()` -> `POST /ai/training-data/borehole-logs`.

---

## 4. Relational Design Concepts Applied to EquiWell

- **Normalization (3NF)**: User profiles live solely in `users`, boreholes solely in `boreholes`, and lab tests reference them by foreign keys (`borehole_id`, `inspector_id`) rather than duplicating inspector emails or borehole coordinates across every test record. *(Intentional controlled denormalization: `maintenance_alerts.borehole_name` stores a snapshot of the borehole name for fast alert-dashboard reads without joins.)*
- **Relationships**:
  - **One-to-One (`1:1`)**: `boreholes` -> `usage_quotas` (`borehole_id` is simultaneously PK and FK).
  - **One-to-Many (`1:N`)**: `boreholes` -> `lab_tests`, `telemetry_records`, `maintenance_alerts`, `yield_history`; `users` -> `lab_tests`.
  - **Many-to-Many (`M:N`)**: Not required by current domain model (no junction tables needed).
- **Cascading vs. Restricted Deletes**:
  - Deleting a borehole cascades (`ON DELETE CASCADE`) to its dependent `lab_tests`, `usage_quotas`, `telemetry_records`, `maintenance_alerts`, and `yield_history`, preventing orphan records.
  - Deleting a health inspector who signed a `lab_tests` certificate is **blocked (`RESTRICT`)** by `lab_tests.inspector_id REFERENCES users(id)` to preserve statutory water-safety audit trails.
- **Indexes (13 Secondary Indexes)**: B-Tree indexes speed up filtering (`status`, `pump_type`, `urgency`, `role`, `is_visible`), login email lookups (`idx_users_email`), spatial lookups (`idx_boreholes_coords(lat, lng)`), and newest-first sensor history (`idx_telemetry_borehole_time(borehole_id, timestamp DESC)`).
- **Transactions (`BEGIN` / `COMMIT` / `ROLLBACK` / `SAVEPOINT`)**: Every single SQL command in `libpq` runs atomically (auto-committed on success, rolled back on constraint violation). Explicit multi-statement `BEGIN`/`COMMIT`/`ROLLBACK` and nested `SAVEPOINT` behavior was verified in Phase 3 against PostgreSQL 18 (`21/21 PASS`).
- **Migrations & Backups**: Schema creation and idempotent baseline seeding (`ON CONFLICT DO NOTHING`) live in `database/schema.sql`; `src/database/migrations.zig` provides a version placeholder (`current_version = 1`). Backups are performed with native `pg_dump` and verified via isolated restoration (`10/10` table count parity).

---

## 5. How Zig Executes Real PostgreSQL 18 Queries (`libpq`)

1. **Native C ABI Binding (`src/database/postgres.zig`)**:
   - On Windows, `build.zig` links `C:/Program Files/PostgreSQL/18/lib/libpq` directly (`extern "libpq" fn PQconnectdb`, `PQexec`, `PQexecParams`, `PQclear`, `PQfinish`).
   - On Linux, `postgres.zig` dynamically loads `libpq.so.5` via `dlopen`/`dlsym`, enabling seamless cross-platform portability.
2. **Startup Hydration (`Database.initWithPostgres` -> `loadFromPostgres` in `src/database/database.zig`)**:
   - Connects with `connect_timeout=2`.
   - Executes `SELECT` queries across all 8 active tables (`users`, `boreholes`, `lab_tests`, `telemetry_records`, `maintenance_alerts`, `community_requests`, `siting_suggestions`, `drilling_logs`), populating the in-memory read cache AND syncing atomic ID sequence counters (`next_user_seq`, `next_borehole_seq`, etc.) to `max_existing_id + 1` so restarts never collide with existing IDs.
3. **Line-by-Line Representative Parameterized SQL (`src/repositories/borehole_repository.zig#L65-L83`)**:
   ```zig
   // 1. Fail-closed check: reject immediately if PostgreSQL is offline
   try self.db.ensureWritable();

   // 2. Execute parameterized INSERT via libpq PQexecParams
   var res = pg.execParamsSlice(
       "INSERT INTO boreholes (id, name, lat, lng, depth_m, pump_type, yield_lph, status, water_quality, implemented_date, last_maintained, is_visible) " ++
       "VALUES ($1, $2, $3::float8, $4::float8, $5::float8, $6, $7::int4, $8, $9, $10::date, $11::date, $12::bool) " ++
       "ON CONFLICT (id) DO NOTHING;",
       &.{ borehole.id, borehole.name, lat_str, lng_str, depth_str, borehole.pump_type.toString(), yield_str, borehole.status.toString(), borehole.water_quality, borehole.implemented_date, borehole.last_maintained, vis_str },
   );
   defer res.deinit(); // Always calls PQclear() to prevent C-heap leaks

   // 3. Only mutate in-memory cache AFTER PostgreSQL confirms PGRES_COMMAND_OK
   if (!res.isOk()) return error.DatabaseUnavailable;
   ```

---

## 6. How to Prove Real PostgreSQL Persistence Live to Your Supervisor

1. **In Postman**: Run **`02. Authentication -> POST /users/login (Admin)`**, then run **`05. Dashboard & Boreholes -> POST /boreholes`**. Note the returned `borehole_id` (e.g., `BH-1187`).
2. **In a second PowerShell window** (using `psql` or pgAdmin 4 — never displaying passwords):
   ```powershell
   & "C:\Program Files\PostgreSQL\18\bin\psql.exe" -h 127.0.0.1 -p 5432 -U postgres -d equiwelldb -c "SELECT id, name, pump_type, yield_lph, status FROM boreholes ORDER BY id DESC LIMIT 5;"
   ```
   Your supervisor immediately sees `BH-1187 | Postman Kunene Solar Well | solar | 2950 | working` stored live in PostgreSQL 18!
3. **In Postman**: Run **`PUT /boreholes/{{created_borehole_id}}`** and **`PATCH /boreholes/{{created_borehole_id}}`**, then re-run the same `SELECT` query -> your supervisor sees `pump_type = hybrid`, `yield_lph = 3400`, `status = maintenance_required` updated in real time!
4. **In Postman**: Run **`11. Cleanup -> DELETE /boreholes/{{created_borehole_id}}`**, then re-run the `SELECT` query -> the row is gone from PostgreSQL!
