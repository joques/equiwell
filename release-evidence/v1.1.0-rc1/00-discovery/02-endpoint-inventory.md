# Phase 0 — Authoritative Endpoint Inventory

## Summary
- **Router Normalization (`Router.normalizePath` in `src/server/router.zig`):** Every route is exposed both under its canonical `/api/v1/...` prefix and its legacy root path `/...`.
- **Total Distinct Route Handlers in `src/server/router.zig`:** **43 Routes** (39 functional/domain API routes + 4 additive observability/readiness routes: `GET /health/live`, `GET /health/ready`, `GET /metrics`, `GET /metrics/prometheus`, plus `OPTIONS *` CORS preflight).

## Complete Route Table

| # | Module | Method | Canonical Path (`/api/v1` + Legacy Root) | Auth / RBAC Requirement | Pagination / Query Params | Success Status |
| :---: | :--- | :---: | :--- | :--- | :--- | :---: |
| 1 | Health & Probes | `GET` | `/api/v1/health` (`/health`) | Public (Exempt from Rate Limit) | — | `200 OK` |
| 2 | Health & Probes | `GET` | `/api/v1/health/live` (`/health/live`) | Public (Exempt from Rate Limit) | — | `200 OK` |
| 3 | Health & Probes | `GET` | `/api/v1/health/ready` (`/health/ready`) | Public (Exempt from Rate Limit) | — | `200 OK` (`503` on drain) |
| 4 | Observability | `GET` | `/api/v1/metrics` (`/metrics`) | Public (Exempt from Rate Limit) | `?format=prometheus` or `Accept: text/plain` | `200 OK` |
| 5 | Observability | `GET` | `/api/v1/metrics/prometheus` (`/metrics/prometheus`) | Public (Exempt from Rate Limit) | — | `200 OK` |
| 6 | Dashboard | `GET` | `/api/v1/dashboard/summary` | Public | — | `200 OK` |
| 7 | Users & Auth | `POST` | `/api/v1/users/register` | Public (`.auth` Rate Limit Tier) | — | `201 Created` |
| 8 | Users & Auth | `POST` | `/api/v1/users/login` | Public (`.auth` Rate Limit Tier) | — | `200 OK` |
| 9 | Users & Auth | `GET` | `/api/v1/users` | `admin` only (`401`/`403`) | `?role=&search=&sort_by=&order=&limit=&offset=&page=&envelope=` | `200 OK` |
| 10 | Users & Auth | `GET` | `/api/v1/users/{id}` | Public / Authenticated | — | `200 OK` |
| 11 | Users & Auth | `PUT` | `/api/v1/users/{id}` | Authenticated (`requireAuth`) | — | `200 OK` |
| 12 | Users & Auth | `PATCH` | `/api/v1/users/{id}/role` | `admin` only (`401`/`403`) | — | `200 OK` |
| 13 | Users & Auth | `DELETE` | `/api/v1/users/{id}` | `admin` only (`401`/`403`) | — | `200 OK` |
| 14 | Boreholes | `GET` | `/api/v1/boreholes` | Public (Staff sees hidden assets) | `?status=&pump_type=&search=&sort_by=&order=&limit=&offset=&page=&envelope=` | `200 OK` |
| 15 | Boreholes | `GET` | `/api/v1/boreholes/{id}` | Public | — | `200 OK` |
| 16 | Boreholes | `POST` | `/api/v1/boreholes` | `admin` or `maintenance_crew` | — | `201 Created` |
| 17 | Boreholes | `PUT` | `/api/v1/boreholes/{id}` | `admin` only | — | `200 OK` |
| 18 | Boreholes | `PATCH` | `/api/v1/boreholes/{id}` | `admin` or `maintenance_crew` | — | `200 OK` |
| 19 | Boreholes | `DELETE` | `/api/v1/boreholes/{id}` | `admin` only | — | `200 OK` |
| 20 | Water Quality | `POST` | `/api/v1/boreholes/{id}/lab-tests` | `admin` or `health_inspector` | — | `201 Created` |
| 21 | Water Quality | `GET` | `/api/v1/boreholes/{id}/lab-tests` | Authenticated (`requireAuth`) | — | `200 OK` |
| 22 | Water Quality | `GET` | `/api/v1/boreholes/{id}/usage-quotas` | Authenticated (`requireAuth`) | — | `200 OK` |
| 23 | Telemetry | `POST` | `/api/v1/boreholes/{id}/telemetry` | `admin` or `maintenance_crew` | — | `201 Created` |
| 24 | Maintenance | `GET` | `/api/v1/maintenance-alerts` | `admin` or `maintenance_crew` | `?urgency=&status=&search=&sort_by=&order=&limit=&offset=&page=&envelope=` | `200 OK` |
| 25 | Maintenance | `GET` | `/api/v1/boreholes/{id}/history` | `admin` or `maintenance_crew` | — | `200 OK` |
| 26 | Allocation | `GET` | `/api/v1/allocation-metrics` | Public | — | `200 OK` |
| 27 | Community | `POST` | `/api/v1/community-requests` | `admin` or `community_leader` | — | `201 Created` |
| 28 | Community | `GET` | `/api/v1/community-requests` | `admin` or `community_leader` | `?urgency=&status=&search=&sort_by=&order=&limit=&offset=&page=&envelope=` | `200 OK` |
| 29 | Logistics | `GET` | `/api/v1/boreholes/{id}/logistics` | Authenticated (`requireAuth`) | — | `200 OK` |
| 30 | Logistics | `POST` | `/api/v1/routes/calculate` | Authenticated (`requireAuth`) | — | `200 OK` |
| 31 | Logistics | `POST` | `/api/v1/routes/google-maps-directions` | Authenticated (`requireAuth`) | — | `200 OK` |
| 32 | AI & Siting | `GET` | `/api/v1/factors` | Public | — | `200 OK` |
| 33 | AI & Siting | `POST` | `/api/v1/suggestions/generate` | Non-Viewer (`requireNonViewer`) | — | `201 Created` |
| 34 | AI & Siting | `GET` | `/api/v1/suggestions/{id}` | Public | — | `200 OK` |
| 35 | AI & Siting | `POST` | `/api/v1/ai/predict-yield` | Non-Viewer (`requireNonViewer`) | — | `200 OK` |
| 36 | AI & Siting | `POST` | `/api/v1/ai/aquifer-depletion-risk` | Non-Viewer (`requireNonViewer`) | — | `200 OK` |
| 37 | AI & Siting | `POST` | `/api/v1/ai/siting-tasks/async` | `admin` only | — | `202 Accepted` |
| 38 | AI & Siting | `GET` | `/api/v1/tasks/{id}` | Authenticated (`requireAuth`) | — | `200 OK` |
| 39 | AI & Siting | `POST` | `/api/v1/callbacks/ai/siting-complete` | Public / Webhook | — | `200 OK` |
| 40 | AI & Siting | `POST` | `/api/v1/ai/training-data/borehole-logs` | `admin` or `maintenance_crew` | — | `201 Created` |
| 41 | AI & Siting | `POST` | `/api/v1/ai/training-data/yield-maps` | `admin` only | — | `201 Created` |
| 42 | AI & Siting | `POST` | `/api/v1/ai/routes/terrain-feasibility` | Authenticated (`requireAuth`) | — | `200 OK` |
| 43 | CORS Preflight | `OPTIONS` | `/*` (All Paths) | Public | — | `204 No Content` |
