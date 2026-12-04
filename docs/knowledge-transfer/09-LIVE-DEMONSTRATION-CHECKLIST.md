# EquiWell — Live Supervisor Demonstration Checklist

> **Zero Python Required.** Everything below runs using only **PostgreSQL 18**, your compiled **Zig binary (`Equiwell_02.exe`)**, **PowerShell**, and **Postman Desktop**.  
> *(No passwords or secrets are printed on screen; use your pre-configured Postman environment variables.)*

---

## Step 1 — Verify PostgreSQL 18 Service Is Running
Open **PowerShell #1** and confirm the PostgreSQL 18 Windows service is `Running`:
```powershell
Get-Service postgresql-x64-18
```
Expected status: `Running`.

---

## Step 2 — Start the Real EquiWell Zig Server
In **PowerShell #1**:
```powershell
cd c:\Users\ndeva\Downloads\equiwell-main\equiwell-main
.\start-server.ps1
```
*(Do **not** put a space after the dot — type `.\start-server.ps1`.)*

---

## Step 3 — Confirm Visible Server & Database Readiness
Wait ~1 second until **PowerShell #1** prints:
```text
[PostgreSQL] Connected to durable PostgreSQL 18 database (equiwelldb).
[PostgreSQL] Loaded ... users, ... boreholes, ... lab tests, ... alerts from equiwelldb.

=======================================================
  EquiWell Enterprise Backend (Zig v0.17)
  Listening on http://127.0.0.1:8080
  API Base: /api/v1 (Canonical) + Legacy Root
  Worker Pool: 16 Threads (Bounded Capacity 256)
  Max Request Body: 10 MB | Socket Timeout: 5000ms
=======================================================
```
Keep **PowerShell #1** open throughout the demonstration.

---

## Step 4 — Open Postman Desktop & Import Collection + Environment
1. Open **Postman Desktop**.
2. If not already imported, click **Import** and select both files from `postman\`:
   - `postman\EquiWell_Enterprise_API.postman_collection.json`
   - `postman\EquiWell_Local.postman_environment.json`
3. In Postman's **top-right Environment dropdown**, select **`EquiWell Local Server (PostgreSQL 18)`**.

---

## Step 5 — Demonstrate Health, OWASP Headers & Rate-Limit Headers
- Open **`01. Health, Probes & Transport`** -> **`GET /health/ready`** -> click **Send**.
- Show your supervisor:
  - Status: **`200 OK`**
  - Body: `{"status":"READY","database":"connected","durable":true,"version":"1.0.0"}`
  - Response Headers tab: `X-Request-ID`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Strict-Transport-Security`, `Content-Security-Policy`.
- Also click **`HEAD /boreholes`** -> show **`200 OK`**, `Content-Length > 0`, and **empty body**.

---

## Step 6 — Authenticate (Argon2id + HS256 JWT Issuance)
1. Open **`02. Authentication & Multi-Role Login`**.
2. Click **`POST /users/login (Admin - USR-001)`** -> click **Send**.
   - Show **`200 OK`**, `"role": "admin"`, `"expires_in": 3600`, `X-RateLimit-Limit: 60`, and explain that Postman's test script automatically saved the JWT into `{{admin_token}}`.
3. Click **`POST /users/login (Viewer - USR-005)`** -> click **Send**.
   - Show **`200 OK`**, `"role": "viewer"` (automatically saves `{{viewer_token}}`).
4. Click **`POST /users/login (Wrong Password -> 401)`** -> click **Send** -> show **`401 Unauthorized`**.

---

## Step 7 — Demonstrate Authorized vs. Forbidden RBAC & IDOR Protection
1. **Authorized (Admin)**: Open **`03. User Management`** -> **`GET /users (Paginated Envelope & Sorted)`** -> click **Send** -> **`200 OK`** with `total`, `limit`, `offset`, `has_more`, `data`.
2. **Forbidden (RBAC)**: Open **`04. Security, RBAC & IDOR Protection`** -> **`GET /users (Viewer Token -> 403)`** -> click **Send** -> **`403 Forbidden`**.
3. **Forbidden (IDOR Account Takeover Blocked)**: Click **`PUT /users/USR-001 (IDOR: Viewer Overwriting Admin Profile -> 403)`** -> click **Send** -> **`403 Forbidden`**.
4. **Forbidden (Hidden Asset IDOR)**: Click **`GET /boreholes/BH-1004 (IDOR: Hidden Asset Concealed from Public -> 404)`** -> click **Send** -> **`404 Not Found`**, then click **`GET /boreholes/BH-1004 (Staff Access to Hidden Asset -> 200)`** -> **`200 OK`**.
5. **Rate-Limit Header Immunity**: Click **`GET /boreholes (Rate Limit 300/min & External X-RateLimit-Test-Limit Header Ignored)`** -> click **Send** -> show Response Header **`X-RateLimit-Limit: 300`** even though request sent `X-RateLimit-Test-Limit: 999999`.

---

## Step 8 — Retrieve Real PostgreSQL 18 Records & Perform a Safe Database-Backed Write
1. Open **`05. Dashboard & Boreholes Lifecycle (PostgreSQL 18)`** -> **`GET /boreholes/BH-1002`** -> click **Send** -> **`200 OK`** (`Okangwati Community Well 1`).
2. Click **`POST /boreholes (Admin Creates Borehole in PostgreSQL 18)`** -> click **Send**.
   - Show **`201 Created`** and note the returned `borehole_id` (saved automatically into `{{created_borehole_id}}`).
3. Open **PowerShell #2** (or **pgAdmin 4** Query Tool on `equiwelldb`) and run a safe `SELECT` (no credentials shown):
   ```powershell
   & "C:\Program Files\PostgreSQL\18\bin\psql.exe" -h 127.0.0.1 -p 5432 -U postgres -d equiwelldb -c "SELECT id, name, pump_type, yield_lph, status FROM boreholes ORDER BY id DESC LIMIT 3;"
   ```
   Show your supervisor the newly created `"Postman Kunene Solar Well"` row stored inside PostgreSQL 18!
4. Back in Postman, click **`PUT /boreholes/{{created_borehole_id}}`** -> **`200 OK`**, then **`PATCH /boreholes/{{created_borehole_id}}`** -> **`200 OK`**, and re-run the `SELECT` query in PowerShell #2 to show the live `hybrid` / `3400` / `maintenance_required` database update!
5. Clean up the demonstration record: open **`11. Input Validation, Error Handling, Metrics & Cleanup`** -> **`DELETE /boreholes/{{created_borehole_id}}`** -> **`200 OK`**, then **`GET /boreholes/{{created_borehole_id}}`** -> **`404 Not Found`**.

---

## Step 9 — Optional Full Automated Postman Collection Run (Impressive Finale!)
1. Hover over **`EquiWell Enterprise Groundwater API (Zig + PostgreSQL 18)`** in Postman's left sidebar.
2. Click **`...`** -> **Run collection** -> click **Run EquiWell Enterprise Groundwater API**.
3. Watch Postman execute all **83 requests** and **134 assertions** live with **100% green PASS** in ~8 seconds!

---

## Step 10 — Show Live Observability Metrics
- Open **`11. Input Validation...`** -> **`GET /metrics`** (JSON counters incremented by your live demo requests) and **`GET /metrics/prometheus`** (OpenMetrics `0.0.4` plain-text exposition).

---

## Step 11 — Stop the Server Cleanly (Graceful Shutdown)
Return to **PowerShell #1** and press **`Ctrl+C`**.
The server catches the OS signal, stops accepting new connections, drains active workers, closes PostgreSQL `libpq`, and exits cleanly.
