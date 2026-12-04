# Phase 8 — CI/CD Release Gate Certification Report (`v1.1.0-rc1`)

## 1. CI/CD Pipeline Architecture
- **Pipeline Workflow File**: [`.github/workflows/ci-release-gate.yml`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/.github/workflows/ci-release-gate.yml)
- **Trigger Conditions**: Every `push` to `main`, `maintenance/**`, `release/**`, and every `pull_request` targeting `main`.

---

## 2. Release Gate Stages Enforced in CI

| Stage | Job Name | Automated Quality Gates Enforced | Blocking Criteria |
| :---: | :--- | :--- | :--- |
| **Gate 1** | `native-zig-verification` | 1. `zig fmt --check src build.zig tests`<br>2. `zig build test --summary all` (14 native unit/memory suites)<br>3. `zig build` (Debug) & `zig build -Doptimize=ReleaseSafe` | Any formatting deviation, compiler warning/error, unit test failure, or `std.testing.allocator` memory leak fails the build (`exit 1`). |
| **Gate 2** | `enterprise-integration-gate` | 1. Spins up real **PostgreSQL 18** service container (`postgres:18`)<br>2. Applies `database/schema.sql` twice to verify migration idempotency<br>3. Starts `Equiwell_02` ReleaseSafe server against PostgreSQL 18<br>4. Executes all 5 historical regression suites (**168/168 assertions**)<br>5. Executes `api_functional_certification_suite.py` (**66/66 checks**)<br>6. Executes `security_audit_certification.py` (**16/16 checks**)<br>7. Executes `run_performance_benchmark.py` (SLO latency & error-rate gate)<br>8. Archives `release-evidence/v1.1.0-rc1/` as downloadable workflow artifact | Any failed assertion across the 250+ integration/security checks or any performance SLO breach fails the pipeline. |
| **Gate 3** | `security-vulnerability-scan` | Runs **Aqua Security Trivy** (`aquasecurity/trivy-action`) filesystem & configuration scan across the repository | Any unresolved `CRITICAL` or `HIGH` vulnerability blocks release promotion (`exit-code: "1"`). |
