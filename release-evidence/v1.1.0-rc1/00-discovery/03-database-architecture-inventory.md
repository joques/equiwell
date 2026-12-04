# Phase 0 — Database Architecture Inventory

## 1. Database Engine & Driver Architecture
- **Production Engine:** **PostgreSQL 18.0** (`postgresql-x64-18` running on `127.0.0.1:5432`, database `equiwelldb`).
- **Native Zig Driver (`src/database/postgres.zig`):**
  - Uses direct C-ABI bindings to `libpq` (`PQconnectdb`, `PQstatus`, `PQexec`, `PQexecParams`, `PQresultStatus`, `PQntuples`, `PQgetvalue`, `PQclear`, `PQfinish`).
  - **Windows:** Links directly to `C:\Program Files\PostgreSQL\18\lib\libpq.lib` (`libpq.dll`).
  - **Linux / POSIX:** Dynamically loads `libpq.so.5` / `libpq.so` via `dlopen`/`dlsym`.
  - **Parameterized Queries:** All write operations use `PQexecParams` (`$1, $2, ...`) to guarantee structural immunity against SQL injection.
- **Concurrency & Synchronization (`src/database/database.zig` & `src/database/postgres.zig`):**
  - Hybrid write-through architecture: on startup, `Database.loadFromPostgres` hydrates all tables from PostgreSQL into memory and initializes atomic sequence counters (`next_user_seq`, `next_borehole_seq`, `next_lab_seq`, `next_telemetry_seq`, `next_community_req_seq`, `next_suggestion_seq`, `next_drilling_log_seq`) to `max(id) + 1`.
  - All repository mutations acquire `Database.mutex` and `PgClient.mutex` (atomic spinlocks), ensuring thread-safe serialization across all 16 worker threads.
  - Graceful fallback: if `DATABASE_URL` is set to `inmemory://` or PostgreSQL is unreachable at boot, `Database.initWithPostgres` logs a warning and falls back to `SeedData` in-memory fixtures without crashing.

## 2. Schema Inventory (`database/schema.sql` — 10 Tables)

| # | Table Name | Primary Key | Foreign Keys | CHECK Constraints | Indexes |
| :---: | :--- | :--- | :--- | :--- | :--- |
| 1 | `users` | `id VARCHAR(50)` | — | `role IN ('admin', 'health_inspector', 'maintenance_crew', 'community_leader', 'viewer')`, `email UNIQUE NOT NULL` | PK + `users_email_key` |
| 2 | `boreholes` | `id VARCHAR(50)` | — | `pump_type IN ('solar', 'diesel', 'hand_pump', 'hybrid')`, `status IN ('working', 'broken', 'maintenance_required')` | PK |
| 3 | `lab_tests` | `id VARCHAR(50)` | `borehole_id -> boreholes(id) ON DELETE CASCADE`, `inspector_id -> users(id) ON DELETE SET NULL` | — | PK + `idx_lab_tests_borehole` |
| 4 | `usage_quotas` | `borehole_id VARCHAR(50)` | `borehole_id -> boreholes(id) ON DELETE CASCADE` | `status IN ('within_safe_limits', 'approaching_limit', 'exceeded')` | PK |
| 5 | `telemetry_records` | `id VARCHAR(50)` | `borehole_id -> boreholes(id) ON DELETE CASCADE` | `solar_battery_level BETWEEN 0 AND 100` | PK + `idx_telemetry_borehole` |
| 6 | `maintenance_alerts` | `id SERIAL` | `borehole_id -> boreholes(id) ON DELETE CASCADE` | `urgency IN ('low', 'medium', 'high', 'critical')` | PK + `idx_alerts_borehole` |
| 7 | `yield_history` | `id SERIAL` | `borehole_id -> boreholes(id) ON DELETE CASCADE` | `UNIQUE(borehole_id, year)` | PK + `idx_yield_history_borehole` |
| 8 | `community_requests` | `id VARCHAR(50)` | — | `urgency IN ('low', 'medium', 'high', 'critical')` | PK |
| 9 | `siting_suggestions` | `id VARCHAR(50)` | — | `confidence_score BETWEEN 0 AND 100` | PK |
| 10 | `drilling_logs` | `id VARCHAR(50)` | — | — | PK |
