# EquiWell Backend — Postman Testing Guide

This project uses **zero Python test files**. All live API testing is executed directly against the real **Zig (`Equiwell_02.exe`) + PostgreSQL 18 (`equiwelldb`)** server using **Postman Desktop** or **Newman (Postman CLI)**, paired with native Zig unit & security tests (`zig build test`).

---

## 1. Start the Real Zig + PostgreSQL 18 Server

Open PowerShell in the project root and run:

```powershell
.\start-server.ps1
```

Or rebuild from source before starting:

```powershell
.\start-server.ps1 -Rebuild
```

You will see:
```text
[PostgreSQL] Connected to durable PostgreSQL 18 database (equiwelldb).
=======================================================
  EquiWell Enterprise Backend (Zig v0.17)
  Listening on http://127.0.0.1:8080
  API Base: /api/v1 (Canonical) + Legacy Root
=======================================================
```

---

## 2. Test Visually in Postman Desktop

1. Open **Postman**.
2. Click **Import** and select both files from the `postman/` folder:
   - `postman/EquiWell_Enterprise_API.postman_collection.json`
   - `postman/EquiWell_Local.postman_environment.json`
3. In the top-right Environment dropdown, select **`EquiWell Local Server (PostgreSQL 18)`**.
4. To run the **entire 83-request test suite** automatically:
   - Click the three dots (`...`) next to **EquiWell Enterprise Groundwater API** -> **Run collection** -> **Run EquiWell Enterprise Groundwater API**.
   - Every login request automatically saves its JWT (`admin_token`, `inspector_token`, `maintenance_token`, `leader_token`, `viewer_token`) and resource IDs (`created_user_id`, `created_borehole_id`, `created_suggestion_id`, `async_task_id`) into the Postman environment and verifies every assertion live.
5. To test any single endpoint manually:
   - First run **02. Authentication -> POST /users/login (Admin)** (or whichever role you want to test).
   - Then click **Send** on any endpoint in Folders 01–11!

---

## 3. Run the Same Postman Collection from the Terminal (Newman CLI)

To execute the exact same Postman collection automatically from PowerShell (starting the server, running all 83 Postman requests & assertions, and stopping cleanly):

```powershell
.\run-postman-tests.ps1
```

Or against an already-running server (`start-server.ps1`):

```powershell
.\run-postman-tests.ps1 -UseRunningServer
```

---

## 4. Run Native Zig Unit & Memory-Safety Tests

```powershell
zig build test --summary all
```
