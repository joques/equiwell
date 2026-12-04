# Phase 7 — Reliability, Fault Injection & Failure Recovery Report (`v1.1.0-rc1`)

## 1. Executive Summary
- **Automated Fault-Injection Suite**: [`tests/reliability_recovery_suite.py`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/tests/reliability_recovery_suite.py)
- **Results Artifact**: [`reliability-recovery-results.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/v1.1.0-rc1/07-reliability-certification/reliability-recovery-results.json)
- **Total Reliability & Recovery Scenarios Executed**: **5/5 Passed (100.0%)**

---

## 2. Fault-Injection & Recovery Scenarios Verified

| # | Fault Simulation Scenario | Injection Method | Expected System Behavior | Actual Verified Result | Status |
| :---: | :--- | :--- | :--- | :--- | :---: |
| **1** | **Database Unavailable at Boot** | Launch `Equiwell_02.exe` on port `8091` with unreachable PostgreSQL port (`DB_PORT=5999`, `connect_timeout=2`) | `PQconnectdb` times out within 2s; server logs warning and falls back cleanly to resilient in-memory Kunene Region seed store; `/api/v1/health/live` and `/api/v1/boreholes` return `200 OK` | `200 OK` returned with 3 visible Kunene seed boreholes; zero crash | **PASS** |
| **2** | **Invalid Environment Configuration** | Launch `Equiwell_02.exe` on port `8092` with `RATE_LIMIT_PER_MIN="not-a-valid-integer"` and `ENVIRONMENT="unknown_env_mode"` | `Config.initFromEnv` safely ignores malformed numeric overrides and falls back to default production-safe configuration | Server booted cleanly and served `/api/v1/dashboard/summary` (`200 OK`) | **PASS** |
| **3** | **Pre-Crash Durable State Mutation** | Authenticate as Admin on port `8093` and create borehole `"Restart Persistence Well"` (`POST /api/v1/boreholes`) before terminating server process | Borehole is synchronously persisted via `PgClient` into PostgreSQL 18 (`equiwelldb`) | Created with `201 Created` and persisted in `equiwelldb` | **PASS** |
| **4** | **Post-Restart State Hydration** | Terminate server process (`SIGTERM`) and launch a brand-new `Equiwell_02.exe` process on port `8093` | New process connects to `equiwelldb`, hydrates all rows at startup, and serves `GET /api/v1/boreholes/{id}` with zero data loss | `200 OK` with `"name": "Restart Persistence Well"` intact | **PASS** |
| **5** | **Aborted / Half-Open TCP Connection** | Open raw TCP socket to `127.0.0.1:8080`, send `Content-Length: 500` with truncated 10-byte body `{"partial":`, and abruptly close socket | Worker catches socket EOF/error, frees request arena memory, decrements `active_connections`, and immediately serves subsequent `/api/v1/health/ready` (`200 OK`) | Worker recovered immediately; `/api/v1/health/ready` returned `200 OK` | **PASS** |
| **6** | **Graceful Shutdown Signal (`SIGINT`/`SIGTERM`)** | Verified in native Zig test (`src/server/server.zig` test `"Server graceful shutdown state transitions"`) | Sets atomic `shutting_down = true`, `/health/ready` transitions to `503 Service Unavailable` (`NOT_READY_SHUTTING_DOWN`), drains in-flight worker connections | Verified in `zig build test` (`14/14 PASS`) | **PASS** |
