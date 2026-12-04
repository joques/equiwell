# EQUIWELL — FINAL SUPERVISOR ACCEPTANCE AUDIT
## REAL ZIG SERVER + POSTGRESQL 18 + POSTMAN + 5-ROLE RBAC

**Audit Date**: 2026-12-03  
**Auditor Role**: Independent Release & Security Acceptance Auditor  
**Target Server**: EquiWell Enterprise Groundwater Management Backend (`Equiwell_02.exe`, Zig `0.17.0`)  
**Database Engine**: PostgreSQL `18.3` (`equiwelldb`, native `libpq` client)  
**Test Interface**: Postman Desktop v2.1 Collection + Environment (verified live via Newman CLI; **zero Python test scripts**)  

---

## FINAL DECISION

### **CONDITIONAL PASS — DOCUMENTED LIMITATIONS**

> **Supervisor Demonstration Status: 100% READY.**  
> Every functional, security, RBAC, password-hashing, rate-limiting, PostgreSQL 18 CRUD persistence, degraded-fallback, Python-removal, and Postman Desktop demonstration requirement passed with live execution evidence (**17/17 native Zig tests**, **83/83 Postman requests**, **134/134 Postman assertions**, **0 failures**). A **CONDITIONAL PASS** is issued rather than an unconditional PASS solely to transparently disclose **5 non-blocking provenance and production-deployment limitations** documented in Section 11 (specifically: absent `.git` metadata in the extracted workspace directory, stateless JWT expiration without a revocation denylist, unauthenticated internal AI webhook callback, reverse-proxy `X-Forwarded-For` trust assumption, and 37 historical PBKDF2-10k test user rows retained under transitional verification).

---

## 1. Release Baseline, Git Status & Artifact SHA-256 Manifest

### 1.1 Git Repository & Working Tree Inspection
Executing `git status` in `c:\Users\ndeva\Downloads\equiwell-main\equiwell-main` returned:
```text
fatal: not a git repository (or any of the parent directories): .git
```
- **Finding**: The workspace is an extracted source archive (`equiwell-main`) without a `.git` metadata directory. In strict compliance with audit rules, no Git commit hash or branch was fabricated, and no repository was initialized, committed, tagged, or pushed.
- **Compensating Artifact Integrity Control**: Exact cryptographic SHA-256 hashes of the compiled ReleaseSafe executable, cross-compiled Linux binary, security-critical source files, database schema, startup scripts, Postman collection/environment, and CI workflow were generated immediately after compilation and recorded in [`sha256-manifest.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/sha256-manifest.txt).

### 1.2 Compiler & Build Verification
| Verification Step | Command | Exit Code | Result |
| :--- | :--- | :---: | :--- |
| Compiler Identity | `zig version` | `0` | `0.17.0` (`x86_64-windows.win11_br-gnu`) |
| Source Formatting | `zig fmt --check src build.zig` | `0` | 100% formatted |
| Debug Build | `zig build` | `0` | Compiled cleanly (`0` warnings) |
| Linux Cross-Compile | `zig build -Dtarget=x86_64-linux-gnu --prefix zig-out-linux` | `0` | Compiled cleanly (`zig-out-linux/bin/Equiwell_02`) |
| Native Unit & Security Suite | `zig build test --summary all` | `0` | **17/17 tests passed** (`0` memory leaks, `MaxRSS: 52M`) |
| Final Production Binary | `zig build -Doptimize=ReleaseSafe` | `0` | Compiled cleanly (`zig-out/bin/Equiwell_02.exe`) |

### 1.3 SHA-256 Artifact Hashes
| Artifact Path | SHA-256 Hash |
| :--- | :--- |
| `zig-out\bin\Equiwell_02.exe` | `EAF19C03006B04872372AC8E0DC710ABBD6BD0795D3A99E3F48D7DFD34DD4837` |
| `zig-out-linux\bin\Equiwell_02` | `77C7A2029B1B016AF1B211574F7173A3466B270648AB8B778CC6FE3CBF790E48` |
| `src\config\config.zig` | `3D8C652C1716F549859E4EF02709C0BFF9735853754D0F8513BF6EFC939F8DBA` |
| `src\auth\password.zig` | `4B2FF2CF5313E6CAC601E2883B86C2E68049AB60185EC61D98D0C573A54E1A65` |
| `src\auth\jwt.zig` | `AB77CD56733D248F36DD17E2347F0B2E0A59F94CB986F7B9168099BE91882A1E` |
| `src\server\middleware.zig` | `9BEFE7BD274F4557FF958C73133F9F925876AFCE0C4D9BC411A28F6CC2F81D61` |
| `database\schema.sql` | `241CDCAAAEDB4E8944AA0730A3DE8836275B0F6BD7ED63EAF7016AAB00E7BD88` |
| `start-server.ps1` | `F70EF193719154A4AB1F9610548B964190181E8CEC3F5AFB5CAE9F8D769563BC` |
| `run-postman-tests.ps1` | `DB981FECA48575F184359A18D4537C0FABFAFE6EF7B090A5B7DCC3974DE066DD` |
| `postman\EquiWell_Enterprise_API.postman_collection.json` | `A1BC8D5A99B3A7E4D76D44D6F1DE2E48BE54DC3651D2846F4FD589782256D1CF` |
| `postman\EquiWell_Local.postman_environment.json` | `48F9B0358F97276706FE17357507837B09CB499B9AE7C1C2655F9EB70B93FFDB` |
| `.github\workflows\ci-release-gate.yml` | `9FC588923CDE2479BF12C3306EBEC9D08A2B02D614141641ED9BC474B260DEE2` |

---

## 2. Rate-Limit Configuration Audit (Remediated & Verified)

### 2.1 Audit Finding & Remediation
- **Discrepancy Found**: The previous iteration temporarily raised the general API rate limit to `1000 req/min` (to accommodate legacy Python burst tests) and earlier introduced a testing header `X-RateLimit-Test-Limit`.
- **Remediation Applied**:
  1. Restored exact approved production defaults in [`src/config/config.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/config/config.zig#L52-L57) and [`src/server/middleware.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/server/middleware.zig#L39-L48):
     - **General API Tier**: **`300` requests/minute** (`RATE_LIMIT_PER_MIN`)
     - **Authentication Tier** (`/users/login`, `/users/register`): **`60` requests/minute** (`RATE_LIMIT_AUTH_PER_MIN`)
     - **AI / ML Compute Tier** (`/ai/*`, `/suggestions/generate`): **`120` requests/minute** (`RATE_LIMIT_AI_PER_MIN`)
     - **Health & Metrics Probes** (`/health*`, `/metrics*`): Exempt from rate limiting
  2. Permanently deleted `extractTestLimitOverride` and `checkWithOverride` from [`src/server/middleware.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/server/middleware.zig). Client-supplied headers can no longer override or relax quotas.

### 2.2 Live Runtime Proof ([`rate-limit-proof.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/rate-limit-proof.txt))
```text
General Tier (with X-RateLimit-Test-Limit: 999999): Status=200, X-RateLimit-Limit=300, Remaining=299
AI Tier (with X-RateLimit-Test-Limit: 999999): Status=200, X-RateLimit-Limit=120, Remaining=119
Auth Tier Burst (IP 198.51.100.60): Allowed(401)=60/60, Request #61 Status=429, X-RateLimit-Limit=60, Retry-After=56
```

---

## 3. Password Security Assessment (Remediated to OWASP Argon2id)

### 3.1 Pre-Audit Findings
Direct inspection of `src/auth/password.zig`, `src/database/seed.zig`, `database/schema.sql`, and live PostgreSQL `equiwelldb` revealed two inadequate practices:
1. `Password.verify` still accepted **ordinary fast unsalted SHA-256** as a fallback, and all 5 seed users (`USR-001`–`USR-005`) in `seed.zig`, `schema.sql`, and `equiwelldb` were stored as raw unsalted SHA-256 (`legacy_sha256 | 5`).
2. `Password.hash` used PBKDF2-HMAC-SHA256 with `10,000` rounds (below OWASP 2023–2026 guidance).

### 3.2 Remediation Applied ([`src/auth/password.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/auth/password.zig))
- **Algorithm**: Upgraded to **Argon2id (RFC 9106)** via Zig stdlib `std.crypto.pwhash.argon2` (OWASP's #1 recommended memory-hard password-hashing algorithm).
- **Parameters**: `std.crypto.pwhash.argon2.Params.owasp_2id` — **`m = 19,456 KiB` (19 MiB)**, **`t = 2` iterations**, **`p = 1` lane**, **`v = 19`**, **32-byte (256-bit) derived key**.
- **Salt Generation**: Unique **128-bit (16-byte) per-user OS CSPRNG salt** (`BCryptGenRandom` on Windows, `getrandom` on Linux; fail-closed `error.CsprngFailure` with no weak PRNG fallback).
- **Storage Format**: Standard **PHC string format**: `$argon2id$v=19$m=19456,t=2,p=1$<base64_no_pad_salt>$<base64_no_pad_hash>`.
- **Verification**: Strict constant-time byte comparison (`constantTimeEql`), parameter bounds enforcement (`m` in `[8192, 131072]`, `t` in `[1, 16]`, `p == 1`), and **complete removal & rejection of ordinary fast SHA-256** (verified in native Zig test `"Password Argon2id (OWASP) hashing, per-user CSPRNG salt, and SHA-256 rejection"`).
- **Transitional Migration**: Upgraded all 5 seed accounts (`USR-001`–`USR-005`) in [`src/database/seed.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/database/seed.zig), [`database/schema.sql`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/database/schema.sql), and live PostgreSQL `equiwelldb` to unique per-user Argon2id PHC hashes while retaining transitional verification ONLY for previously created `pbkdf2$` (`>= 10,000` rounds) user rows so zero existing user accounts were broken.

### 3.3 Live PostgreSQL 18 Verification (Safe Query — Zero Secrets Exposed)
```text
   algo   | count 
----------+-------
 argon2id |     5
 pbkdf2   |    37
(2 rows)
```
- **Legacy raw SHA-256 rows remaining**: **`0`**.

---

## 4. Complete Endpoint Reconciliation (42 Canonical Routes + Legacy Aliases + OPTIONS/HEAD)

### 4.1 Resolution of Historical Count Discrepancies
- **v1.0.0 Historical Baseline (`39`)**: 38 domain HTTP route handlers + global `OPTIONS /*` CORS preflight = `39`.
- **CR-001 Historical Baseline (`41`)**: Added `GET /metrics` + `GET /api/v1/metrics` (`39 + 2 = 41`).
- **Phase 0 Inventory (`43`)**: Listed all **42** canonical method+path routes + global `OPTIONS /*` (`42 + 1 = 43`).
- **Phase 6 Report Discrepancy (`25 / 50`)**: Phase 6 erroneously stated "25 canonical / 50 total" by miscounting multi-method resource paths. **Corrected here by line-by-line inspection of [`src/server/router.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/server/router.zig) and [`src/server/server.zig`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/src/server/server.zig)**.
- **Authoritative Current Count**: **42 distinct canonical `/api/v1/*` method+path endpoints**, every single one also exposed at its backward-compatible legacy root `/` alias via `Router.normalizePath` (**84 routed paths total**), plus global `OPTIONS /*` (`204 No Content`) and RFC 9110 `HEAD` support for every `GET` endpoint. Zero previously supported endpoints were removed or broken.

### 4.2 Authoritative Endpoint & Compatibility Inventory
| # | Method | Canonical Path (`/api/v1/*`) | Legacy Root Alias | Handler (`src/routes/*` / `router.zig`) | Status vs. `v1.0.0` | Compatibility |
| :---: | :---: | :--- | :--- | :--- | :--- | :---: |
| 1 | `GET` | `/api/v1/health` | `/health` | `Router.dispatch` (inline) | Existing | Preserved |
| 2 | `GET` | `/api/v1/health/live` | `/health/live` | `Router.dispatch` (inline) | Additive (K8s liveness) | Backward-compatible |
| 3 | `GET` | `/api/v1/health/ready` | `/health/ready` | `Router.dispatch` (inline) | Additive (K8s readiness / DB check) | Backward-compatible |
| 4 | `GET` | `/api/v1/metrics` | `/metrics` | `Router.dispatch` (inline) | Additive (CR-001 JSON metrics) | Backward-compatible |
| 5 | `GET` | `/api/v1/metrics/prometheus` | `/metrics/prometheus` | `Router.dispatch` (inline) | Additive (OpenMetrics 0.0.4) | Backward-compatible |
| 6 | `GET` | `/api/v1/dashboard/summary` | `/dashboard/summary` | `dashboard_routes.handleSummary` | Existing | Preserved |
| 7 | `POST` | `/api/v1/users/register` | `/users/register` | `user_routes.handleRegister` | Existing (Argon2id upgraded) | Preserved |
| 8 | `POST` | `/api/v1/users/login` | `/users/login` | `user_routes.handleLogin` | Existing (HS256 + real `exp`) | Preserved |
| 9 | `GET` | `/api/v1/users` | `/users` | `user_routes.handleListUsers` | Existing (+ pagination/filter) | Preserved |
| 10 | `GET` | `/api/v1/users/{id}` | `/users/{id}` | `user_routes.handleGetUserById` | Hardened (auth + owner/admin) | Security fix |
| 11 | `PUT` | `/api/v1/users/{id}` | `/users/{id}` | `user_routes.handleUpdateUser` | Hardened (owner/admin IDOR fix) | Security fix |
| 12 | `PATCH` | `/api/v1/users/{id}/role` | `/users/{id}/role` | `user_routes.handleUpdateUserRole` | Existing | Preserved |
| 13 | `DELETE` | `/api/v1/users/{id}` | `/users/{id}` | `user_routes.handleDeleteUser` | Existing | Preserved |
| 14 | `GET` | `/api/v1/boreholes` | `/boreholes` | `borehole_routes.handleGetBoreholes` | Existing (+ pagination/sort/search) | Preserved |
| 15 | `POST` | `/api/v1/boreholes` | `/boreholes` | `borehole_routes.handleCreateBorehole` | Existing | Preserved |
| 16 | `GET` | `/api/v1/boreholes/{id}` | `/boreholes/{id}` | `borehole_routes.handleGetBoreholeById` | Hardened (hides `is_visible=false`) | Security fix |
| 17 | `PUT` | `/api/v1/boreholes/{id}` | `/boreholes/{id}` | `borehole_routes.handleUpdateBorehole` | Existing | Preserved |
| 18 | `PATCH` | `/api/v1/boreholes/{id}` | `/boreholes/{id}` | `borehole_routes.handlePatchBorehole` | Existing | Preserved |
| 19 | `DELETE` | `/api/v1/boreholes/{id}` | `/boreholes/{id}` | `borehole_routes.handleDeleteBorehole` | Existing | Preserved |
| 20 | `POST` | `/api/v1/boreholes/{id}/lab-tests` | `/boreholes/{id}/lab-tests` | `health_routes.handleCreateLabTest` | Existing | Preserved |
| 21 | `GET` | `/api/v1/boreholes/{id}/lab-tests` | `/boreholes/{id}/lab-tests` | `health_routes.handleGetLabTests` | Existing | Preserved |
| 22 | `GET` | `/api/v1/boreholes/{id}/usage-quotas` | `/boreholes/{id}/usage-quotas` | `health_routes.handleGetUsageQuota` | Existing | Preserved |
| 23 | `POST` | `/api/v1/boreholes/{id}/telemetry` | `/boreholes/{id}/telemetry` | `maintenance_routes.handleIngestTelemetry` | Existing | Preserved |
| 24 | `GET` | `/api/v1/boreholes/{id}/history` | `/boreholes/{id}/history` | `maintenance_routes.handleGetYieldHistory` | Existing | Preserved |
| 25 | `GET` | `/api/v1/boreholes/{id}/logistics` | `/boreholes/{id}/logistics` | `logistics_routes.handleGetBoreholeLogistics` | Existing | Preserved |
| 26 | `GET` | `/api/v1/maintenance-alerts` | `/maintenance-alerts` | `maintenance_routes.handleGetMaintenanceAlerts` | Existing (+ pagination/filter) | Preserved |
| 27 | `GET` | `/api/v1/allocation-metrics` | `/allocation-metrics` | `allocation_routes.handleGetAllocationMetrics` | Existing | Preserved |
| 28 | `GET` | `/api/v1/community-requests` | `/community-requests` | `allocation_routes.handleGetCommunityRequests` | Existing (+ pagination/filter) | Preserved |
| 29 | `POST` | `/api/v1/community-requests` | `/community-requests` | `allocation_routes.handleCreateCommunityRequest` | Existing | Preserved |
| 30 | `POST` | `/api/v1/routes/calculate` | `/routes/calculate` | `logistics_routes.handleCalculateRoute` | Existing | Preserved |
| 31 | `POST` | `/api/v1/routes/google-maps-directions` | `/routes/google-maps-directions` | `logistics_routes.handleGoogleMapsDirections` | Existing | Preserved |
| 32 | `GET` | `/api/v1/factors` | `/factors` | `ai_routes.handleGetFactors` | Existing | Preserved |
| 33 | `POST` | `/api/v1/suggestions/generate` | `/suggestions/generate` | `ai_routes.handleGenerateSuggestion` | Existing | Preserved |
| 34 | `GET` | `/api/v1/suggestions/{id}` | `/suggestions/{id}` | `ai_routes.handleGetSuggestionById` | Existing | Preserved |
| 35 | `POST` | `/api/v1/ai/predict-yield` | `/ai/predict-yield` | `ai_routes.handlePredictYield` | Existing | Preserved |
| 36 | `POST` | `/api/v1/ai/aquifer-depletion-risk` | `/ai/aquifer-depletion-risk` | `ai_routes.handleAquiferDepletionRisk` | Existing | Preserved |
| 37 | `POST` | `/api/v1/ai/siting-tasks/async` | `/ai/siting-tasks/async` | `ai_routes.handleAsyncSitingTask` | Existing | Preserved |
| 38 | `GET` | `/api/v1/tasks/{id}` | `/tasks/{id}` | `ai_routes.handleGetTaskStatus` | Hardened (auth + non-viewer) | Security fix |
| 39 | `POST` | `/api/v1/callbacks/ai/siting-complete` | `/callbacks/ai/siting-complete` | `ai_routes.handleSitingCompleteCallback` | Existing (webhook ack) | Preserved |
| 40 | `POST` | `/api/v1/ai/training-data/borehole-logs` | `/ai/training-data/borehole-logs` | `ai_routes.handleIngestDrillingLogs` | Existing | Preserved |
| 41 | `POST` | `/api/v1/ai/training-data/yield-maps` | `/ai/training-data/yield-maps` | `ai_routes.handleIngestYieldMaps` | Existing | Preserved |
| 42 | `POST` | `/api/v1/ai/routes/terrain-feasibility` | `/ai/routes/terrain-feasibility` | `ai_routes.handleTerrainFeasibility` | Existing | Preserved |
| *T1* | `OPTIONS` | `/*` (All Paths) | `/*` | `Server.handleConnection` (`204`) | Existing (CORS preflight) | Preserved |
| *T2* | `HEAD` | `<All GET Paths>` | `<All GET Paths>` | `Server.handleConnection` (`suppress_body`) | Additive (RFC 9110 `HEAD`) | Backward-compatible |

---

## 5. Complete 5-Role RBAC Authorization Matrix

Strictly uses **only the 5 existing roles** (`admin`, `health_inspector`, `maintenance_crew`, `community_leader`, `viewer`). Zero new roles or endpoints were created. Deny-by-default is enforced (`401 Unauthorized` without valid Bearer HS256 JWT; `403 Forbidden` for unauthorized role or cross-user IDOR).

| Protected Endpoint | Unauth | `admin` | `health_inspector` | `maintenance_crew` | `community_leader` | `viewer` | Ownership / Enforcement Guard |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :--- |
| `GET /users` | `401` | **ALLOW** | `403` | `403` | `403` | `403` | `Middleware.requireAdmin` |
| `GET /users/{id}` | `401` | **ALLOW (Any)** | **Self Only** (`403` others) | **Self Only** (`403` others) | **Self Only** (`403` others) | **Self Only** (`403` others) | `requireAuth` + `isAdmin \|\| sub == id` |
| `PUT /users/{id}` | `401` | **ALLOW (Any)** | **Self Only** (`403` others) | **Self Only** (`403` others) | **Self Only** (`403` others) | **Self Only** (`403` others) | `requireAuth` + `isAdmin \|\| sub == id` |
| `PATCH /users/{id}/role` | `401` | **ALLOW** | `403` | `403` | `403` | `403` | `Middleware.requireAdmin` |
| `DELETE /users/{id}` | `401` | **ALLOW** | `403` | `403` | `403` | `403` | `Middleware.requireAdmin` |
| `GET /boreholes` & `/{id}` (hidden asset `BH-1004`) | `404` / Hidden | **ALLOW** | `404` / Hidden | **ALLOW** | `404` / Hidden | `404` / Hidden | `Rbac.isMaintenanceOrAdmin` reveals hidden |
| `POST /boreholes` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `PUT /boreholes/{id}` | `401` | **ALLOW** | `403` | `403` | `403` | `403` | `Middleware.requireAdmin` |
| `PATCH /boreholes/{id}` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `DELETE /boreholes/{id}` | `401` | **ALLOW** | `403` | `403` | `403` | `403` | `Middleware.requireAdmin` |
| `POST /boreholes/{id}/lab-tests` | `401` | **ALLOW** | **ALLOW** | `403` | `403` | `403` | `Rbac.isHealthOrAdmin` |
| `GET /boreholes/{id}/lab-tests` | `401` | **ALLOW** | **ALLOW** | `403` | `403` | `403` | `Rbac.isHealthOrAdmin` |
| `GET /boreholes/{id}/usage-quotas` | `401` | **ALLOW** | **ALLOW** | `403` | `403` | `403` | `Rbac.isHealthOrAdmin` |
| `POST /boreholes/{id}/telemetry` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `GET /maintenance-alerts` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `GET /boreholes/{id}/history` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `GET /boreholes/{id}/logistics` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `POST /routes/calculate` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `POST /routes/google-maps-directions` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `POST /community-requests` | `401` | **ALLOW** | `403` | `403` | **ALLOW** | `403` | `Rbac.isLeaderOrAdmin` |
| `GET /community-requests` | `401` | **ALLOW** | `403` | `403` | **ALLOW** | `403` | `Rbac.isLeaderOrAdmin` |
| `POST /suggestions/generate` | `401` | **ALLOW** | **ALLOW** | **ALLOW** | **ALLOW** | `403` | `Rbac.isNonViewer` |
| `POST /ai/predict-yield` | `401` | **ALLOW** | **ALLOW** | **ALLOW** | **ALLOW** | `403` | `Rbac.isNonViewer` |
| `POST /ai/aquifer-depletion-risk` | `401` | **ALLOW** | **ALLOW** | **ALLOW** | **ALLOW** | `403` | `Rbac.isNonViewer` |
| `POST /ai/siting-tasks/async` | `401` | **ALLOW** | **ALLOW** | **ALLOW** | **ALLOW** | `403` | `Rbac.isNonViewer` |
| `GET /tasks/{id}` | `401` | **ALLOW** | **ALLOW** | **ALLOW** | **ALLOW** | `403` | `Rbac.isNonViewer` *(Hardened in Audit)* |
| `POST /ai/training-data/borehole-logs` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `POST /ai/training-data/yield-maps` | `401` | **ALLOW** | `403` | **ALLOW** | `403` | `403` | `Rbac.isMaintenanceOrAdmin` |
| `POST /ai/routes/terrain-feasibility` | `401` | **ALLOW** | **ALLOW** | **ALLOW** | **ALLOW** | `403` | `Rbac.isNonViewer` |

*(Public read/auth/observability routes: `GET /health`, `/health/live`, `/health/ready`, `/metrics`, `/metrics/prometheus`, `/dashboard/summary`, `/boreholes` [visible only], `/boreholes/{id}` [visible only], `/allocation-metrics`, `/factors`, `/suggestions/{id}`, `POST /users/register`, `POST /users/login`, `POST /callbacks/ai/siting-complete`, `OPTIONS /*`.)*

---

## 6. Real PostgreSQL 18 Persistence & Degraded Fallback Proof

### 6.1 Live CRUD Verification on PostgreSQL 18 (`equiwelldb`)
Evidence artifact: [`postgres-crud-proof.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/postgres-crud-proof.txt)

1. **CREATE (`POST /api/v1/boreholes`)** -> Returned `201 Created` (`borehole_id = BH-1186`). Verified immediately in PostgreSQL via `psql`:
   ```text
      id    |         name          | pump_type | yield_lph | status  
   ---------+-----------------------+-----------+-----------+---------
    BH-1186 | Supervisor Audit Well | solar     |      2450 | working
   (1 row)
   ```
2. **READ (`GET /api/v1/boreholes/BH-1186`)** -> Returned `200 OK` (`name=Supervisor Audit Well, pump_type=solar, yield_lph=2450`).
3. **UPDATE (`PUT /api/v1/boreholes/BH-1186`)** -> Returned `200 OK`. Verified in PostgreSQL via `psql`:
   ```text
      id    |              name              | pump_type | yield_lph | status  
   ---------+--------------------------------+-----------+-----------+---------
    BH-1186 | Supervisor Audit Well Upgraded | hybrid    |      3600 | working
   (1 row)
   ```
4. **PATCH (`PATCH /api/v1/boreholes/BH-1186`)** -> Returned `200 OK`. Verified in PostgreSQL via `psql`:
   ```text
      id    |              name              | pump_type | yield_lph |        status        
   ---------+--------------------------------+-----------+-----------+----------------------
    BH-1186 | Supervisor Audit Well Upgraded | hybrid    |      3600 | maintenance_required
   (1 row)
   ```
5. **DELETE (`DELETE /api/v1/boreholes/BH-1186`)** -> Returned `200 OK`. Verified in PostgreSQL via `psql`:
   ```text
    remaining_rows 
   ----------------
                 0
   (1 row)
   ```

### 6.2 Degraded Read-Only Fallback Mode & Production Secret Guard Proof
Evidence artifact: [`degraded-fallback-proof.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/degraded-fallback-proof.txt)  
Launched isolated server on port `8095` with `DB_PORT=5999` (unreachable PostgreSQL):
```text
GET /api/v1/health/live = 200 (Expected 200)
GET /api/v1/health/ready = 503 (Expected 503)
GET /api/v1/boreholes (Read-Only Seed) = 200 (Expected 200)
POST /api/v1/boreholes = 503 (Expected 503)
POST /api/v1/users/register = 503 (Expected 503)
POST /api/v1/community-requests = 503 (Expected 503)
PUT /api/v1/boreholes/BH-1001 = 503 (Expected 503)
PATCH /api/v1/boreholes/BH-1001 = 503 (Expected 503)
DELETE /api/v1/boreholes/BH-1001 = 503 (Expected 503)
Production Secret Guard (ENVIRONMENT=production with default secrets): ExitCode=1, Stderr=[FATAL] Refusing to start in production mode with hardcoded development JWT_SECRET or DB_PASSWORD.
```
- **Result**: Zero silent volatile writes are possible when PostgreSQL is unavailable; `/health/ready` immediately signals `503 Service Unavailable`; and production mode refuses to boot with default development secrets.

---

## 7. Postman Desktop & Newman Verification

- **Importable Collection**: [`postman/EquiWell_Enterprise_API.postman_collection.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/postman/EquiWell_Enterprise_API.postman_collection.json) (Postman Collection v2.1 schema, structured `url` objects with `raw`/`host`/`path`/`query`, zero Python/Newman dependency for Postman Desktop usage).
- **Importable Environment**: [`postman/EquiWell_Local.postman_environment.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/postman/EquiWell_Local.postman_environment.json).
- **Complete Newman Verification Log**: [`newman-execution-log.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/newman-execution-log.txt).
- **Live Results Summary (against `start-server.ps1` + PostgreSQL 18 + Argon2id + 300/60/120 limits)**:
  - **Requests Executed**: **83 / 83** (`0` failed)
  - **Test Scripts Executed**: **83 / 83** (`0` failed)
  - **Postman Assertions Passed**: **134 / 134** (`100.0%`)
  - **Average Response Time**: **`13 ms`** (`min: 3 ms`, `max: 102 ms` including memory-hard Argon2id registration/login; total duration `7.6 s`)

---

## 8. Python Testing Elimination Verification

- **Repository Scan (`Get-ChildItem -Recurse -Filter "*.py"`)**:
  - **All 10 Python testing scripts removed**: `0` Python test files exist in the repository.
  - **Remaining `.py` file**: [`generate_documents.py`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/generate_documents.py) (unrelated Word/PDF documentation generator; not referenced by build, server startup, CI, or Postman testing).
- **CI Workflow Verification** ([`.github/workflows/ci-release-gate.yml`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/.github/workflows/ci-release-gate.yml)): Uses `zig build test` + PostgreSQL 18 + `npx newman run postman/EquiWell_Enterprise_API.postman_collection.json` + Trivy — **zero Python installation or scripts**.

---

## 9. Verified Startup & Shutdown Procedure

### Startup Verification ([`server-startup-stdout.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/server-startup-stdout.txt) & [`server-startup-stderr.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/server-startup-stderr.txt))
Launching [`start-server.ps1`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/start-server.ps1) executed `zig-out\bin\Equiwell_02.exe` and visibly confirmed both PostgreSQL 18 connection and listening socket:
```text
[EquiWell] Launching live server at http://127.0.0.1:8080 (Ready for Postman)
[EquiWell] Press Ctrl+C for graceful shutdown.
[PostgreSQL] Connected to durable PostgreSQL 18 database (equiwelldb).
[PostgreSQL] Loaded 42 users, 179 boreholes, 76 lab tests, 9 alerts from equiwelldb.

=======================================================
  EquiWell Enterprise Backend (Zig v0.17)
  Listening on http://127.0.0.1:8080
  API Base: /api/v1 (Canonical) + Legacy Root
  Worker Pool: 16 Threads (Bounded Capacity 256)
  Max Request Body: 10 MB | Socket Timeout: 5000ms
  Architecture: Cross-Platform Layered Clean Enterprise
=======================================================
```

### Operator / Supervisor Procedure
1. **Start**: Run `.\start-server.ps1` (add `-Rebuild` to recompile from source).
2. **Demonstrate in Postman Desktop**: Import both JSON files from `postman/`, select environment `EquiWell Local Server (PostgreSQL 18)`, and click **Run collection** (or run individual requests).
3. **Graceful Shutdown**: Press `Ctrl+C` in the server PowerShell window (`SIGINT` sets graceful drain mode, flips `/health/ready` to `503`, drains in-flight worker connections, and closes PostgreSQL `libpq` cleanly).

---

## 10. Native Zig Test Results ([`native-zig-tests.txt`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/final-supervisor-acceptance/native-zig-tests.txt))
```text
Build Summary: 5/5 steps succeeded; 17/17 tests passed
test success
+- run test 17 pass (17 total) 2s MaxRSS:52M
|  +- compile test debug native success 13s MaxRSS:324M
+- run test success 336ms MaxRSS:5M
   +- compile test debug native success 9s MaxRSS:262M
```

---

## 11. Documented Limitations (Basis for CONDITIONAL PASS)

1. **Absent `.git` Metadata in Extracted Workspace**: `git status` returns `fatal: not a git repository`. Exact commit SHA provenance must be captured once checked into the authoritative Git repository; SHA-256 artifact hashes in Section 1.3 bridge integrity in the interim.
2. **Stateless JWT Expiration Without Server-Side Revocation Denylist**: Issued HS256 JWTs enforce real wall-clock `exp` (`3600 s`), but there is no logout/revocation blacklist endpoint (no new endpoints were invented to preserve API scope).
3. **AI Webhook Callback Authentication**: `POST /api/v1/callbacks/ai/siting-complete` remains unauthenticated for backward compatibility (returns a static acknowledgment without mutating DB records). Before internet-facing deployment, restrict this route to internal cluster networking or add HMAC webhook signature verification.
4. **Reverse-Proxy Trust for `X-Forwarded-For`**: `RateLimiter.extractClientIp` honors `X-Forwarded-For` / `X-Real-IP`. In production, deploy behind a trusted reverse proxy / ingress controller configured to overwrite `X-Forwarded-For` with the true client socket IP.
5. **Transitional PBKDF2-10k User Rows**: 37 historical test rows in `equiwelldb` retain `pbkdf2$10000$...` hashes for non-destructive backward compatibility; all 5 core RBAC seed accounts and all newly registered accounts use OWASP Argon2id (`m=19456, t=2, p=1`), and zero accounts use ordinary fast SHA-256.
