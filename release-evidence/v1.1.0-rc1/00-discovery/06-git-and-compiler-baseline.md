# Phase 0 — Current Git, Platform, and Compiler Baseline

## 1. Verified Environment & Compiler Identity
- **Operating System:** Windows 10/11 (`x86_64-windows-gnu` native target) + Linux cross-compilation target (`x86_64-linux-gnu`).
- **Zig Compiler (`zig version`):** `0.17.0` (`C:\Users\ndeva\AppData\Local\Programs\zig-x86_64-windows-0.17.0\zig.exe`).
- **Database Engine:** PostgreSQL `18.0` (`C:\Program Files\PostgreSQL\18\bin\psql.exe`, service `postgresql-x64-18` on `127.0.0.1:5432`).
- **Python Test Runtime:** Python `3.13` (`C:\Program Files\PostgreSQL\18\pgAdmin 4\python\python.exe`).

## 2. Repository & Git Baseline Inspection
- **Workspace Path:** `c:\Users\ndeva\Downloads\equiwell-main\equiwell-main`
- **Git Status Finding:** Executing `git status`, `git branch --show-current`, `git rev-parse HEAD`, and `git log -5 --oneline` returned:
  ```text
  fatal: not a git repository (or any of the parent directories): .git
  ```
- **Explanation:** The workspace was provisioned from an extracted source archive (`equiwell-main`) without a `.git` metadata directory. In strict compliance with **Execution Rule 11** (*"Never commit, push, tag or deploy without explicit authorization"*), no unauthorized Git commits or tags were fabricated. Instead, a deterministic SHA-256 manifest of all source files is recorded in this release evidence package.

## 3. Baseline Build & Format Verification
- `zig fmt --check src build.zig tests`: **Exit Code `0`** (after remediating formatting in 18 files — tracked as `DEF-001`).
- `zig build`: **Exit Code `0`** (`zig-out/bin/Equiwell_02.exe`).
- `zig build -Doptimize=ReleaseSafe`: **Exit Code `0`**.
- `zig build -Dtarget=x86_64-linux-gnu --prefix zig-out-linux`: **Exit Code `0`**.
- `zig build test --summary all`: **Exit Code `0` (14/14 native Zig test suites passed, 0 memory leaks)**.
