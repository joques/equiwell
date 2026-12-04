# Phase 0 — Security Controls & Identified Testing Gaps

## 1. Existing Security Controls Inventory

| Control Domain | Implementation Location | Mechanism |
| :--- | :--- | :--- |
| **Password Cryptography** | `src/auth/password.zig` | Salted PBKDF2-HMAC-SHA256 key derivation (`10,000` rounds, 16-byte cryptographic salt). |
| **Stateless Authentication** | `src/auth/jwt.zig` | RFC-7519 JWT with HMAC-SHA256 signature verification, Base64URL encoding, and expiration (`exp`) enforcement. |
| **5-Tier RBAC** | `src/auth/rbac.zig`, `src/server/middleware.zig` | Strict role enforcement (`admin`, `health_inspector`, `maintenance_crew`, `community_leader`, `viewer`) returning `401 Unauthorized` or `403 Forbidden`. |
| **Per-IP Rate Limiting** | `src/server/middleware.zig` | Zero-heap 256-bucket token limiter with tiered quotas (`.exempt`, `.auth`, `.ai`, `.general`), `X-Forwarded-For` / `X-Real-IP` extraction, and `429 Too Many Requests` + `Retry-After`. |
| **HTTP Smuggling & DoS Defense** | `src/server/server.zig`, `src/server/net_os.zig` | 8 KB header limit (`431`), 10 MB body limit (`413`) checked prior to heap allocation, strict ASCII numeric `Content-Length` validation, duplicate conflicting `Content-Length` rejection (`400`), and 5,000 ms socket `SO_RCVTIMEO` / `SO_SNDTIMEO` timeouts. |
| **SQL Injection Prevention** | `src/database/postgres.zig` | Parameterized `PQexecParams` (`$1..$9`) across all repository SQL mutations. |
| **OWASP Response Headers** | `src/server/cors.zig`, `src/server/response.zig` | `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Strict-Transport-Security`, `Content-Security-Policy`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store`, and sanitized `X-Request-ID`. |

## 2. Identified Pre-Release Testing Gaps (Addressed in Phases 2–8)
1. **Exportable Postman/Newman API Collection & Comprehensive Negative Matrix (Phase 2):** Need an exported Postman v2.1 collection (`01-health` through `10-regression`) and an automated certification runner testing unsupported HTTP methods, expired/tampered tokens, rate-limit `429` headers, and pagination/sorting edge cases.
2. **Direct PostgreSQL 18 Enterprise Database Certification (Phase 3):** Need direct SQL verification of schema constraints, ACID transactions (`BEGIN`/`COMMIT`/`ROLLBACK`/`SAVEPOINT`), foreign-key cascade behavior, migration idempotency, and `pg_dump` backup + restore verification against an isolated disposable PostgreSQL 18 database (`equiwelldb_cert_test`).
3. **Performance & Load Testing Scripts (Phase 5):** Need `tests/performance/{smoke,load,stress,spike,endurance}.js` k6 scripts and multi-threaded latency distribution (p50/p95/p99) benchmarks.
4. **Failure Recovery & Reliability Verification (Phase 7):** Need automated verification of database unavailability fallback, invalid environment configuration resilience, and readiness probe (`503`) drain behavior.
5. **Automated CI Release Gate Pipeline (Phase 8):** Need `.github/workflows/ci-release-gate.yml` enforcing formatting, compilation, unit tests, database tests, security tests, and API certification gates.
