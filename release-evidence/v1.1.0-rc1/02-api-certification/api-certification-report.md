# Phase 2 — API Functional Certification Report (`v1.1.0-rc1`)

## 1. Executive Summary
- **Executable Collection Artifact**: [`postman_collection.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/v1.1.0-rc1/02-api-certification/postman_collection.json) (Postman Collection v2.1.0 format, zero hardcoded credentials)
- **Environment Template Artifact**: [`postman_environment.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/v1.1.0-rc1/02-api-certification/postman_environment.json)
- **Automated Certification Harness**: [`tests/api_functional_certification_suite.py`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/tests/api_functional_certification_suite.py) + [`test_api_suite.py`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/test_api_suite.py)
- **Execution Results JSON**: [`api-certification-results.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/v1.1.0-rc1/02-api-certification/api-certification-results.json)
- **Total Discovered Route Registrations Covered**: **50/50 (100%)** (25 `/api/v1/*` routes + 25 legacy root routes)
- **Total Certification Assertions**: **66/66 Passed (100.0%)** + **39/39 Historical Functional Suite Passed (100.0%)**

---

## 2. Results by Required Functional Folder

| Folder | Scope | Checks Executed | Passed | Failed | Status |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **`01-health`** | `/health`, `/health/live`, `/health/ready`, `X-Request-ID` propagation & generation, OWASP headers, `OPTIONS` CORS preflight (`204`), `HEAD` metadata (`200` with empty body) | 8 | 8 | 0 | **PASS** |
| **`02-authentication`** | `POST /users/register` (`201`), `POST /users/login` Admin & Viewer JWT issuance (`200`), wrong password (`401`), nonexistent email (`401`), `X-RateLimit-Limit` header | 6 | 6 | 0 | **PASS** |
| **`03-user-management`** | `GET /users` paginated envelope (`?limit=2&offset=0&sort_by=id&order=asc&envelope=true`), `?role=admin` filtering, `GET /users/{id}`, `PUT /users/{id}`, `PATCH /users/{id}/role` | 5 | 5 | 0 | **PASS** |
| **`04-authorization`** | Missing token (`401`), tampered JWT signature (`401`), Viewer access to `/users` (`403`), Viewer self-promotion (`403`), Viewer borehole deletion (`403`), Viewer async AI trigger (`403`) | 6 | 6 | 0 | **PASS** |
| **`05-core-business-operations`** | `/dashboard/summary`, `/boreholes` (paginated/sorted/searched), `/boreholes/{id}`, `/lab-tests` (POST/GET), `/usage-quotas`, `/telemetry`, `/maintenance-alerts`, `/history`, `/allocation-metrics`, `/community-requests` (POST/GET), `/logistics`, `/routes/calculate`, `/routes/google-maps-directions`, `/factors`, `/suggestions/generate`, `/suggestions/{id}`, `/ai/predict-yield`, `/ai/aquifer-depletion-risk`, `/ai/siting-tasks/async`, `/tasks/{id}`, `/callbacks/ai/siting-complete`, `/ai/training-data/borehole-logs`, `/ai/training-data/yield-maps`, `/ai/routes/terrain-feasibility` | 26 | 26 | 0 | **PASS** |
| **`06-input-validation`** | Malformed JSON (`400`), missing required fields (`400`), invalid calendar date `2026-02-29` (`400`), invalid pagination `limit=0` (`400`), invalid sort `order=sideways` (`400`) | 5 | 5 | 0 | **PASS** |
| **`07-error-handling`** | Unknown route (`404`), nonexistent borehole (`404`), unsupported HTTP method (`404`), deterministic token-bucket rate limit enforcement (`429 Too Many Requests` + `Retry-After`) | 4 | 4 | 0 | **PASS** |
| **`08-database-workflows`** | Full PostgreSQL Create -> Read -> Delete -> Verify `404` borehole lifecycle; Create -> Update -> Role Patch -> Delete user lifecycle | 2 | 2 | 0 | **PASS** |
| **`09-metrics`** | `GET /api/v1/metrics` (`application/json`), `GET /api/v1/metrics/prometheus` (`text/plain; version=0.0.4; charset=utf-8` OpenMetrics exposition) | 3 | 3 | 0 | **PASS** |
| **`10-regression`** | Legacy unprefixed route backward compatibility (`GET /dashboard/summary`) | 1 | 1 | 0 | **PASS** |
| **TOTAL** | **Complete 10-Folder API Certification Matrix** | **66** | **66** | **0** | **100% PASS** |
