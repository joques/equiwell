# Phase 3 — Database Enterprise Certification Report (`v1.1.0-rc1`)

## 1. Database Engine & Environment Baseline
- **Database Engine**: PostgreSQL `18.3` (`x86_64-windows`, 64-bit)
- **Client Driver**: Native C `libpq.dll` via Zig `@cImport` (`src/database/pg_client.zig`)
- **Production Database**: `equiwelldb` (Preserved untouched; zero destructive tests run against `equiwelldb`)
- **Isolated Disposable Test Databases**: `equiwelldb_cert_test` and `equiwelldb_restore_verify` (provisioned, tested, and cleaned up automatically)
- **Automated Certification Script**: [`tests/database_enterprise_certification.py`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/tests/database_enterprise_certification.py)
- **Backup Artifact**: [`equiwelldb_backup.sql`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/v1.1.0-rc1/03-database-certification/equiwelldb_backup.sql)
- **Results Artifact**: [`database-certification-results.json`](file:///c:/Users/ndeva/Downloads/equiwell-main/equiwell-main/release-evidence/v1.1.0-rc1/03-database-certification/database-certification-results.json)

---

## 2. Certification Test Matrix (21/21 Passed — 100%)

| Category | Test Case | Result | Verified Evidence |
| :--- | :--- | :---: | :--- |
| **`00-engine`** | PostgreSQL 18 Engine Reachable & Verified | **PASS** | `PostgreSQL 18.3 on x86_64-windows` |
| **`00-engine`** | Provision Isolated Disposable Test Databases (`equiwelldb_cert_test`, `equiwelldb_restore_verify`) | **PASS** | Both disposable DBs created cleanly |
| **`E-migrations`** | Fresh Database Migration (`database/schema.sql`) | **PASS** | 10 tables, 6 FKs, 13 indexes, seed fixtures created |
| **`E-migrations`** | Idempotent Re-Migration on Populated Database (`ON CONFLICT DO NOTHING`) | **PASS** | 0 errors on repeated execution |
| **`A-schema`** | All 10 Domain Tables Present in Schema | **PASS** | `Count = 10` |
| **`A-schema`** | All 10 Tables Have Explicit `PRIMARY KEY` Constraints | **PASS** | `PKs = 10` |
| **`A-schema`** | All 6 Referential `FOREIGN KEY` Constraints Present | **PASS** | `FKs = 6` |
| **`A-schema`** | All 13 Performance Secondary Indexes Present (`idx_*`) | **PASS** | `Indexes = 13` |
| **`A-schema`** | `CHECK` Constraint Rejects Invalid User Role (`'super_hacker'`) | **PASS** | Rejected by `users_role_check` |
| **`A-schema`** | `CHECK` Constraint Rejects Invalid Pump Type (`'nuclear'`) | **PASS** | Rejected by `boreholes_pump_type_check` |
| **`A-schema`** | `CHECK` Constraint Rejects Solar Battery > 100% (`150`) | **PASS** | Rejected by `telemetry_records_solar_battery_level_check` |
| **`B-transactions`** | Explicit `BEGIN` / `COMMIT` Persists Record | **PASS** | `TX-COMMIT-1` persisted (`count = 1`) |
| **`B-transactions`** | Explicit `BEGIN` / `ROLLBACK` Discards Uncommitted Record | **PASS** | `TX-ROLLBACK-1` rolled back (`count = 0`) |
| **`B-transactions`** | Nested `SAVEPOINT` / `ROLLBACK TO SAVEPOINT` Preserves Outer & Discards Inner | **PASS** | `TX-OUTER-1 = 1`, `TX-INNER-1 = 0` |
| **`C-concurrency`** | 16 Concurrent PostgreSQL Workers Insert 16/16 Records Without Deadlock | **PASS** | `16/16` concurrent inserts succeeded |
| **`D-integrity`** | Production Database (`equiwelldb`) Has Zero Orphan Foreign-Key Records | **PASS** | `Orphans = 0` across `lab_tests`, `telemetry_records`, `maintenance_alerts` |
| **`D-integrity`** | `ON DELETE CASCADE` Automatically Purges Dependent Lab Tests, Quotas & History | **PASS** | Deleting `BH-1002` in test DB cascaded cleanly (`0` remaining child rows) |
| **`D-integrity`** | Foreign Key `RESTRICT` Prevents Deleting Health Inspector Referenced by Certified Lab Tests | **PASS** | Deleting `USR-002` blocked by `lab_tests_inspector_id_fkey`, preserving audit trail |
| **`F-backup-restore`** | `pg_dump` Generates Complete Backup Artifact of `equiwelldb` | **PASS** | `equiwelldb_backup.sql` generated (`>15 KB`) |
| **`F-backup-restore`** | Restore Backup Artifact into Isolated `equiwelldb_restore_verify` DB | **PASS** | Restored with `ON_ERROR_STOP=1` (`rc = 0`) |
| **`F-backup-restore`** | 10/10 Tables Match Record Counts Exactly Between Production and Restored DB | **PASS** | 100% parity across all 10 tables |
