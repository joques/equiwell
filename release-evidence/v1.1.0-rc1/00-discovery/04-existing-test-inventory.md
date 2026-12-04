# Phase 0 — Existing Test & Verification Inventory

## 1. Native Zig Unit & Integration Tests (`src/root.zig` & `tests/`)
Executed via `zig build test --summary all` using `std.testing.allocator` (with automatic leak detection):
1. `JWT generation and verification`
2. `Password PBKDF2 hashing and verification`
3. `Gini Coefficient Calculation`
4. `MCDA Groundwater Suitability Calculation`
5. `Input Validation helper functions` (coordinates, NaN/Inf, email, password length, leap-year calendar validation, percentages, urgency)
6. `Metrics initialization and request recording`
7. `Metrics JSON serialization and secret isolation`
8. `NetOs IPv4 parsing and graceful shutdown state`
9. `RateLimiter per-IP token bucket and X-Forwarded-For extraction`
10. `Pagination query parsing, slicing, and envelope formatting`
11. `Request correlation ID resolution and OWASP security headers`
12. `Prometheus / OpenMetrics text exposition format`
13. `RBAC 5-tier role authorization matrix`
14. `Database, Repositories, and Services full domain lifecycle (Zero-Leak)`

## 2. Automated Python End-to-End & Security Verification Suites (168 Assertions)

| Suite File | Assertions | Scope |
| :--- | :---: | :--- |
| `test_api_suite.py` | **39** | End-to-end functional verification across all 8 domain modules and 5 RBAC roles. |
| `tests/http_security_suite.py` | **25** | HTTP parser hardening, `Content-Length` bounds (`413`), header size bounds (`431`), duplicate header smuggling defense (`400`), case-insensitive headers, Slowloris stalled client isolation, and 25-thread worker pool burst. |
| `tests/input_validation_security_suite.py` | **57** | Coordinate bounds, IEEE-754 float validation, calendar leap-year dates, email/password rules, enum validation, malformed JSON rejection, and RBAC boundary checks. |
| `tests/concurrency_state_integrity_suite.py` | **33** | 10-thread duplicate email registration race (TOCTOU), 20-thread profile update race, 30-thread borehole creation uniqueness, 30-thread telemetry ingestion, 20 readers vs 20 writers snapshot coherence, 5-thread concurrent delete, and 100-request burst saturation. |
| `tests/observability_suite.py` | **14** | `/metrics` and `/api/v1/metrics` schema, status code counter categorization (`200`, `400`, `401`, `403`, `413`, `431`), 50-thread atomic counter consistency, and zero-secret leakage check. |
| **Total Baseline Regression Assertions** | **168** | **168 / 168 Passing (100.0%)** |
