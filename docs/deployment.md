# EquiWell Production Deployment Guide

## 1. Requirements

### Operating System & Hardware
- **Target OS:** Cross-platform native support for **Linux (`x86_64-linux-gnu` / Docker / Kubernetes)** and **Windows Server 2019 / 2022 / Windows 10 / 11 (`x86_64-windows-gnu`)**.
- **Database:** **PostgreSQL 16 / 17 / 18** (`libpq.dll` on Windows, `libpq.so.5` on Linux) with automatic in-memory fallback (`DATABASE_URL=inmemory://`).
- **Memory:** Minimum 512 MB RAM (1 GB recommended for high-throughput concurrency).
- **CPU:** Minimum 2 cores (4+ cores recommended for optimal worker pool thread scaling).

### Build Prerequisites
- **Compiler:** Zig `0.17.0` (`zig-x86_64-windows-0.17.0` or `zig-x86_64-linux-0.17.0`).
- **PostgreSQL Client Library:** PostgreSQL 18 (`C:\Program Files\PostgreSQL\18` on Windows or `libpq5` on Debian/Ubuntu).
- **Python (Optional, for Verification):** Python 3.8+ (standard library only).

---

## 2. Configuration & Environment Variables

All operational settings can be configured via standard OS environment variables with secure defaults:

| Environment Variable | Default Value | Description | Sensitivity |
| :--- | :--- | :--- | :---: |
| `HOST` | `127.0.0.1` (`0.0.0.0` in Docker) | IPv4 network interface address to bind (`0.0.0.0`, `127.0.0.1`, or dotted-quad IP) | Normal |
| `PORT` | `8080` | TCP port number for HTTP listener | Normal |
| `JWT_SECRET` | *(dynamic key)* | HMAC-SHA256 cryptographic signing secret | **CRITICAL** |
| `ENVIRONMENT` | `development` | Environment mode (`development`, `staging`, `production`) | Normal |
| `DATABASE_URL` | `postgres://postgres@127.0.0.1:5432/equiwelldb` | Durable PostgreSQL connection string (or `inmemory://`) | **HIGH** |
| `DB_HOST` | `127.0.0.1` | PostgreSQL server hostname / IP | Normal |
| `DB_PORT` | `5432` | PostgreSQL server TCP port | Normal |
| `DB_NAME` | `equiwelldb` | Target PostgreSQL database name | Normal |
| `DB_USER` | `postgres` | PostgreSQL authentication user | Normal |
| `DB_PASSWORD` | `<SET_IN_ENV_OR_VAULT>` | PostgreSQL authentication password (required in production) | **CRITICAL** |
| `RATE_LIMIT_PER_MIN` | `300` | Per-IP rate limit (requests/min) for general API endpoints | Normal |
| `RATE_LIMIT_AUTH_PER_MIN` | `60` | Per-IP rate limit (requests/min) for `/users/login` & `/users/register` | Normal |
| `RATE_LIMIT_AI_PER_MIN` | `120` | Per-IP rate limit (requests/min) for `/ai/*` & `/suggestions/generate` | Normal |
| `GOOGLE_MAPS_API_KEY`| `""` | Google Maps Directions API integration key | **HIGH** |
| `AI_WORKER_URL` | `http://127.0.0.1:5000` | Background AI siting compute worker endpoint | Normal |

### Hardened Operational Limits & Security Controls
- **Maximum Request Body:** 10 MB (`10,485,760` bytes) evaluated before heap allocation.
- **Maximum Request Headers:** 8 KB (`8,192` bytes) buffer capacity.
- **Socket Timeouts:** 5,000 ms (`SO_RCVTIMEO` and `SO_SNDTIMEO`) for Slowloris mitigation.
- **Worker Thread Pool:** 16 worker threads processing a 256-socket bounded ring buffer with cross-platform OS semaphores (`CreateSemaphoreW` on Windows, `sem_t` on POSIX).
- **Per-IP Token-Bucket Rate Limiting:** Automatic `429 Too Many Requests` enforcement with `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `X-RateLimit-Reset`, and `Retry-After` headers (supports `X-Forwarded-For` and `X-Real-IP`).
- **OWASP Security Headers & Request Correlation:** Every response includes `X-Request-ID`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Strict-Transport-Security`, `Referrer-Policy: no-referrer`, `Content-Security-Policy`, and `Cache-Control: no-store`.

---

## 3. Build & Docker Deployment Procedure

### Native Windows Build
```powershell
zig build -Doptimize=ReleaseSafe
```
Output binary: `zig-out/bin/Equiwell_02.exe`

### Linux Cross-Compilation (from Windows or Linux)
```powershell
zig build -Dtarget=x86_64-linux-gnu --prefix zig-out-linux
```
Output binary: `zig-out-linux/bin/Equiwell_02`

### Docker & Docker Compose Stack (PostgreSQL 18 + EquiWell API)
```powershell
docker compose up --build -d
```
This automatically provisions `postgres:18-alpine`, initializes [`database/schema.sql`](../database/schema.sql), and launches the Linux container on `0.0.0.0:8080`.

---

## 4. Run & Execution

### Setting Environment Variables (PowerShell)
```powershell
$env:HOST = "0.0.0.0"
$env:PORT = "8080"
$env:ENVIRONMENT = "production"
$env:JWT_SECRET = "production-cryptographic-random-secret-key-min-32-chars-long!"
$env:GOOGLE_MAPS_API_KEY = "AIzaSyProductionKeyExample"
```

### Starting the Server
```powershell
.\zig-out\bin\Equiwell_02.exe
```

Expected startup console banner:
```text
=======================================================
  EquiWell Enterprise Backend (Zig v0.17)
  Listening on http://0.0.0.0:8080
  API Base: /api/v1 (Canonical) + Legacy Root
  Worker Pool: 16 Threads (Bounded Capacity 256)
  Max Request Body: 10 MB | Socket Timeout: 5000ms
  Architecture: Modular Layered Clean Enterprise
=======================================================
```

---

## 5. Health Checks, Observability & Pagination

### Health & Observability Endpoints
| Probe Path | HTTP Method | Expected Status | Purpose |
| :--- | :---: | :---: | :--- |
| `/api/v1/health` | `GET` | `200 OK` | General service health check |
| `/api/v1/health/live` | `GET` | `200 OK` | Kubernetes process liveness probe |
| `/api/v1/health/ready` | `GET` | `200 OK` (`503` during shutdown drain) | Dependency and repository readiness probe |
| `/api/v1/metrics` | `GET` | `200 OK` | JSON operational metrics (or OpenMetrics with `Accept: text/plain`) |
| `/api/v1/metrics/prometheus` | `GET` | `200 OK` | Prometheus / OpenMetrics `0.0.4` text exposition endpoint |

### Collection Pagination, Filtering & Sorting
All collection endpoints (`/boreholes`, `/users`, `/maintenance-alerts`, `/community-requests`) support:
- `?limit=10&offset=0` (or `?limit=10&page=2`)
- `?sort_by=yield_lph&order=desc`
- `?search=Opuwo` (case-insensitive substring search)
- `?envelope=true` (wraps results in `{"total":N,"limit":L,"offset":O,"has_more":bool,"data":[...]}`)

---

## 6. Graceful Shutdown & Connection Draining

- **Interactive Console / Container Orchestrator:** Press `Ctrl + C` or send `SIGINT` / `SIGTERM` (`docker stop`).
- **Drain Lifecycle:**
  1. `GET /health/ready` immediately transitions to `503 Service Unavailable` so load balancers stop routing new traffic.
  2. The master listener socket is closed, waking the accept loop.
  3. `WorkerPool.drainAndDeinit` waits up to 5 seconds for all queued and in-flight HTTP requests to complete before joining worker threads and closing the PostgreSQL connection cleanly.

---

## 7. Verification & Smoke Testing

To verify the running release candidate:

```powershell
# Run the 39-endpoint integration test suite
python test_api_suite.py

# Run the HTTP & network security hardening suite
python tests/http_security_suite.py

# Run the input validation and data integrity suite
python tests/input_validation_security_suite.py

# Run the concurrency and state integrity suite
python tests/concurrency_state_integrity_suite.py
```

Expected output: **152 / 152 Passed (100% Success Rate)**.

---

## 8. Troubleshooting

### 1. `SocketBindFailed` / Port Already in Use
- **Cause:** Another process is bound to port `8080`.
- **Remedy:** Check active listeners using `Get-NetTCPConnection -LocalPort 8080` and terminate the conflicting process or change `$env:PORT`.

### 2. `WinsockInitFailed`
- **Cause:** Failure initializing Windows Socket Subsystem.
- **Remedy:** Verify Windows networking stack and TCP/IP service (`wuauserv`, `netman`).

### 3. Missing `JWT_SECRET` in Production
- **Cause:** Environment variable not exported.
- **Remedy:** Export a secure random string (minimum 32 characters) in `$env:JWT_SECRET`.

---

## 9. Security Best Practices

1. **Protect Production Secrets:** Never commit production `JWT_SECRET` or API keys to version control.
2. **Reverse Proxy & TLS:** Deploy behind an enterprise reverse proxy (e.g., IIS, Caddy, NGINX, or Cloudflare Tunnel) terminating TLS 1.3 on HTTPS port 443.
3. **Firewall & Port Exposure:** Expose only ports 443/80 to public clients. Keep internal orchestration ports restricted to the internal VPC/subnet.
4. **Credential Rotation:** Rotate `JWT_SECRET` keys periodically in accordance with corporate security policy.
