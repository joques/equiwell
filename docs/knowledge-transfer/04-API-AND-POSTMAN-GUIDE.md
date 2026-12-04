# EquiWell — Complete API & Postman Master Guide

> **Scope:** Complete reference of all **42 canonical `/api/v1/*` endpoints** (+ 42 legacy root aliases, `OPTIONS`, and `HEAD`), HTTP concepts, authentication headers, pagination/sorting, and a complete folder-by-folder walkthrough of the **83-request Postman collection**.

---

## 1. HTTP Fundamentals Used by EquiWell

### HTTP Methods
- **`GET`**: Read data without modifying server state (e.g., `GET /api/v1/boreholes`).
- **`HEAD`**: Identical to `GET` headers (`200 OK`, `Content-Length`, OWASP headers) with an **empty body** (RFC 9110 metadata check).
- **`POST`**: Create a new resource (`201 Created`), authenticate (`200 OK`), or execute a compute/AI calculation (`200 OK` / `202 Accepted`).
- **`PUT`**: Full replacement/update of an existing resource (`PUT /api/v1/boreholes/{id}`, `PUT /api/v1/users/{id}`).
- **`PATCH`**: Partial update of specific fields (`PATCH /api/v1/boreholes/{id}` status/visibility, `PATCH /api/v1/users/{id}/role`).
- **`DELETE`**: Permanently remove a resource (`DELETE /api/v1/boreholes/{id}`, `DELETE /api/v1/users/{id}`).
- **`OPTIONS`**: Browser CORS preflight (`204 No Content` with `Access-Control-Allow-*` headers).

### Key Request & Response Headers
- **Request**: `Content-Type: application/json`, `Authorization: Bearer <jwt_token>`, optional `X-Request-ID: <safe-token>` (echoed back for tracing).
- **Response**: `Content-Type`, `Content-Length`, `X-Request-ID`, `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `X-RateLimit-Reset`, `Retry-After` (on `429`), CORS headers, and OWASP headers (`X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Strict-Transport-Security`, `Referrer-Policy`, `Content-Security-Policy`, `Cache-Control: no-store`).

### Pagination, Filtering & Sorting (`src/utils/pagination.zig`)
Supported on `GET /api/v1/users`, `GET /api/v1/boreholes`, `GET /api/v1/maintenance-alerts`, and `GET /api/v1/community-requests`:
- `?limit=1..500` (default `100`), `?offset=0+` or `?page=1+`
- `?sort_by=<field>` & `?order=asc|desc`
- `?search=<substring>` (case-insensitive search across ID, name, etc.)
- `?envelope=true` -> wraps array into `{"total":N,"limit":L,"offset":O,"has_more":true|false,"data":[...]}` (backward-compatible raw array `[...]` when omitted).

---

## 2. Complete 42-Endpoint Catalog (Canonical `/api/v1/*` + Legacy `/` Aliases)

| # | Method | Canonical URL | Auth | Permitted Roles | Key Params / Body | Success | DB Operation | Handler -> Service |
| :---: | :---: | :--- | :---: | :--- | :--- | :---: | :--- | :--- |
| 1 | `GET` | `/api/v1/health` | No | Public | — | `200` | None | `Router.dispatch` |
| 2 | `GET` | `/api/v1/health/live` | No | Public | — | `200` | None | `Router.dispatch` |
| 3 | `GET` | `/api/v1/health/ready` | No | Public | — | `200`/`503` | DB status check | `Router.dispatch` |
| 4 | `GET` | `/api/v1/metrics` | No | Public | `?format=prometheus` | `200` | None (atomics) | `Router.dispatch` -> `Metrics` |
| 5 | `GET` | `/api/v1/metrics/prometheus` | No | Public | — | `200` | None (atomics) | `Router.dispatch` -> `Metrics` |
| 6 | `GET` | `/api/v1/dashboard/summary` | No | Public | — | `200` | Read `boreholes` | `dashboard_routes.handleSummary` -> `BoreholeService` |
| 7 | `POST` | `/api/v1/users/register` | No | Public | `{name, email, password}` | `201` | `INSERT users` | `user_routes.handleRegister` -> `UserService` |
| 8 | `POST` | `/api/v1/users/login` | No | Public | `{email, password}` | `200` | Read `users` | `user_routes.handleLogin` -> `UserService` |
| 9 | `GET` | `/api/v1/users` | Yes | `admin` | `?role=&limit=&sort_by=&order=&search=&envelope=` | `200` | Read `users` | `user_routes.handleListUsers` -> `UserService` |
| 10 | `GET` | `/api/v1/users/{id}` | Yes | `admin` or self (`sub==id`) | Path `{id}` | `200` | Read `users` | `user_routes.handleGetUserById` -> `UserService` |
| 11 | `PUT` | `/api/v1/users/{id}` | Yes | `admin` or self (`sub==id`) | `{name?, email?}` | `200` | `UPDATE users` | `user_routes.handleUpdateUser` -> `UserService` |
| 12 | `PATCH` | `/api/v1/users/{id}/role` | Yes | `admin` | `{role}` | `200` | `UPDATE users` | `user_routes.handleUpdateUserRole` -> `UserService` |
| 13 | `DELETE` | `/api/v1/users/{id}` | Yes | `admin` | Path `{id}` | `200` | `DELETE users` | `user_routes.handleDeleteUser` -> `UserService` |
| 14 | `GET` | `/api/v1/boreholes` | Opt | Public (visible); `admin`/`maintenance_crew` (all) | `?status=&pump_type=&search=&sort_by=&order=&limit=&envelope=` | `200` | Read `boreholes` | `borehole_routes.handleGetBoreholes` -> `BoreholeService` |
| 15 | `POST` | `/api/v1/boreholes` | Yes | `admin`, `maintenance_crew` | `{name, lat, lng, depth_m, pump_type, yield_lph, implemented_date?}` | `201` | `INSERT boreholes` | `borehole_routes.handleCreateBorehole` -> `BoreholeService` |
| 16 | `GET` | `/api/v1/boreholes/{id}` | Opt | Public (visible); staff (hidden) | Path `{id}` | `200`/`404` | Read `boreholes` | `borehole_routes.handleGetBoreholeById` -> `BoreholeService` |
| 17 | `PUT` | `/api/v1/boreholes/{id}` | Yes | `admin` | `{name, depth_m, pump_type, yield_lph, implemented_date?}` | `200` | `UPDATE boreholes` | `borehole_routes.handleUpdateBorehole` -> `BoreholeService` |
| 18 | `PATCH` | `/api/v1/boreholes/{id}` | Yes | `admin`, `maintenance_crew` | `{status?, is_visible?}` | `200` | `UPDATE boreholes` | `borehole_routes.handlePatchBorehole` -> `BoreholeService` |
| 19 | `DELETE` | `/api/v1/boreholes/{id}` | Yes | `admin` | Path `{id}` | `200` | `DELETE boreholes` (CASCADE) | `borehole_routes.handleDeleteBorehole` -> `BoreholeService` |
| 20 | `POST` | `/api/v1/boreholes/{id}/lab-tests` | Yes | `admin`, `health_inspector` | `{test_date, e_coli_detected, arsenic_mg_l, fluoride_mg_l, is_safe_for_consumption}` | `201` | `INSERT lab_tests` | `health_routes.handleCreateLabTest` -> `HealthService` |
| 21 | `GET` | `/api/v1/boreholes/{id}/lab-tests` | Yes | `admin`, `health_inspector` | Path `{id}` | `200` | Read `lab_tests` | `health_routes.handleGetLabTests` -> `HealthService` |
| 22 | `GET` | `/api/v1/boreholes/{id}/usage-quotas` | Yes | `admin`, `health_inspector` | Path `{id}` | `200` | Verify borehole exists | `health_routes.handleGetUsageQuota` -> `HealthService` |
| 23 | `POST` | `/api/v1/boreholes/{id}/telemetry` | Yes | `admin`, `maintenance_crew` | `{drawdown_m, recovery_time_mins, solar_battery_level, flow_rate_lpm}` | `201` | `INSERT telemetry_records` (+ alert on fault) | `maintenance_routes.handleIngestTelemetry` -> `TelemetryService` |
| 24 | `GET` | `/api/v1/boreholes/{id}/history` | Yes | `admin`, `maintenance_crew` | Path `{id}` | `200` | Verify borehole exists | `maintenance_routes.handleGetYieldHistory` -> `MaintenanceService` |
| 25 | `GET` | `/api/v1/boreholes/{id}/logistics` | Yes | `admin`, `maintenance_crew` | Path `{id}` | `200` | Read `boreholes` | `logistics_routes.handleGetBoreholeLogistics` -> `LogisticsService` |
| 26 | `GET` | `/api/v1/maintenance-alerts` | Yes | `admin`, `maintenance_crew` | `?urgency=&status=&search=&sort_by=&limit=&envelope=` | `200` | Read `maintenance_alerts` | `maintenance_routes.handleGetMaintenanceAlerts` -> `MaintenanceService` |
| 27 | `GET` | `/api/v1/allocation-metrics` | No | Public | — | `200` | Read borehole counts | `allocation_routes.handleGetAllocationMetrics` -> `AllocationService` |
| 28 | `GET` | `/api/v1/community-requests` | Yes | `admin`, `community_leader` | `?urgency=&status=&search=&limit=&envelope=` | `200` | Read `community_requests` | `allocation_routes.handleGetCommunityRequests` -> `CommunityService` |
| 29 | `POST` | `/api/v1/community-requests` | Yes | `admin`, `community_leader` | `{community_name, contact_person, contact_phone, issue, urgency}` | `201` | `INSERT community_requests` | `allocation_routes.handleCreateCommunityRequest` -> `CommunityService` |
| 30 | `POST` | `/api/v1/routes/calculate` | Yes | `admin`, `maintenance_crew` | `{start_coordinates, destination_borehole_id, vehicle_type}` | `200` | Read `boreholes` | `logistics_routes.handleCalculateRoute` -> `LogisticsService` |
| 31 | `POST` | `/api/v1/routes/google-maps-directions` | Yes | `admin`, `maintenance_crew` | `{origin_lat, origin_lng, destination_lat, destination_lng}` | `200` | None | `logistics_routes.handleGoogleMapsDirections` -> `LogisticsService` |
| 32 | `GET` | `/api/v1/factors` | No | Public | — | `200` | None | `ai_routes.handleGetFactors` -> `AiService` |
| 33 | `POST` | `/api/v1/suggestions/generate` | Yes | All except `viewer` | `{target_area, required_yield, priority_metric}` | `201` | `INSERT siting_suggestions` | `ai_routes.handleGenerateSuggestion` -> `AiService` |
| 34 | `GET` | `/api/v1/suggestions/{id}` | No | Public | Path `{id}` | `200` | Read `siting_suggestions` | `ai_routes.handleGetSuggestionById` -> `AiService` |
| 35 | `POST` | `/api/v1/ai/predict-yield` | Yes | All except `viewer` | `{latitude, longitude, target_aquifer_depth_m}` | `200` | None (ML math) | `ai_routes.handlePredictYield` -> `AiService` |
| 36 | `POST` | `/api/v1/ai/aquifer-depletion-risk` | Yes | All except `viewer` | `{borehole_id, planned_daily_extraction_liters, simulation_horizon_years}` | `200` | None (sim math) | `ai_routes.handleAquiferDepletionRisk` -> `AiService` |
| 37 | `POST` | `/api/v1/ai/siting-tasks/async` | Yes | All except `viewer` | `{target_area, required_yield, priority_metric}` | `202` | None (worker dispatch) | `ai_routes.handleAsyncSitingTask` -> `AiService` |
| 38 | `GET` | `/api/v1/tasks/{id}` | Yes | All except `viewer` | Path `{id}` | `200` | None (worker query) | `ai_routes.handleGetTaskStatus` -> `AiService` |
| 39 | `POST` | `/api/v1/callbacks/ai/siting-complete` | No | Webhook | `{task_id, status, ...}` | `200` | None (static ack) | `ai_routes.handleSitingCompleteCallback` -> `AiService` |
| 40 | `POST` | `/api/v1/ai/training-data/borehole-logs` | Yes | `admin`, `maintenance_crew` | `{borehole_code, lat, lng, total_depth_m, water_strike_depth_m, tested_yield_lph, static_water_level_m}` | `201` | `INSERT drilling_logs` | `ai_routes.handleIngestDrillingLogs` -> `AiService` |
| 41 | `POST` | `/api/v1/ai/training-data/yield-maps` | Yes | `admin`, `maintenance_crew` | `{layer_name, resolution_m}` | `201` | None (indexed ack) | `ai_routes.handleIngestYieldMaps` -> `AiService` |
| 42 | `POST` | `/api/v1/ai/routes/terrain-feasibility` | Yes | All except `viewer` | `{origin_coordinates, destination_coordinates, vehicle_type}` | `200` | None (terrain physics) | `ai_routes.handleTerrainFeasibility` -> `AiService` |

---

## 3. How Postman Communicates With the Running Zig Server

1. **Environment Variables (`postman/EquiWell_Local.postman_environment.json`)**:
   - `root_url = http://127.0.0.1:8080`, `base_url = http://127.0.0.1:8080/api/v1`.
   - Placeholder variables `admin_token`, `inspector_token`, `maintenance_token`, `leader_token`, `viewer_token`, `created_user_id`, `created_borehole_id`, `created_suggestion_id`, `async_task_id` start empty.
2. **Automatic Token & ID Chaining**:
   - When Folder `02. Authentication` runs `POST {{base_url}}/users/login`, its Postman `Tests` script runs `pm.environment.set("admin_token", pm.response.json().token);`.
   - Downstream requests configure `Auth -> Bearer Token -> {{admin_token}}` (or the matching role's token), so Postman automatically injects `Authorization: Bearer eyJhbGci...` on every protected request!
3. **11 Collection Folders (`postman/EquiWell_Enterprise_API.postman_collection.json`, 83 requests, 134 assertions)**:
   - `01. Health, Probes & Transport (CORS / HEAD)` (5 requests)
   - `02. Authentication & Multi-Role Login (All 5 RBAC Roles)` (8 requests)
   - `03. User Management (CRUD, Pagination & Filtering)` (5 requests)
   - `04. Security, RBAC & IDOR Protection` (23 requests — proves `401`, `403`, `404`, IDOR blocks, `alg:none` block, and `300/min` header immunity)
   - `05. Dashboard & Boreholes Lifecycle (PostgreSQL 18)` (8 requests)
   - `06. Water Quality (Lab Tests & Usage Quotas)` (3 requests)
   - `07. IoT Telemetry & Maintenance Operations` (3 requests)
   - `08. Equity Allocation & Community Requests` (3 requests)
   - `09. Field Logistics & Routing` (3 requests)
   - `10. AI Siting, Hydrogeology & ML Pipelines` (11 requests — includes `120/min` AI rate limit check)
   - `11. Input Validation, Error Handling, Metrics & Cleanup` (11 requests — malformed JSON, bad GPS, non-leap date `2026-02-29`, `limit=0`, `404`, JSON + Prometheus metrics, legacy alias, and `DELETE` cleanup)

### Safe Demonstration Request & Response Example
**Request:** `POST http://127.0.0.1:8080/api/v1/boreholes` (`Authorization: Bearer {{admin_token}}`)
```json
{
  "name": "Postman Kunene Solar Well",
  "lat": -18.4215,
  "lng": 13.7912,
  "depth_m": 108.5,
  "pump_type": "solar",
  "yield_lph": 2950,
  "implemented_date": "2026-08-19"
}
```
**Response (`201 Created`):**
```json
{
  "message": "Borehole registered successfully.",
  "borehole_id": "BH-1187",
  "implemented_date": "2026-08-19"
}
```
