<#
.SYNOPSIS
    Starts the real EquiWell Zig + PostgreSQL 18 HTTP API Server for Postman testing.
.DESCRIPTION
    Loads optional local .env overrides (gitignored), ensures PostgreSQL 18 libpq.dll
    is on PATH, optionally compiles the latest Zig binary, and launches Equiwell_02.exe
    listening on http://127.0.0.1:8080.
#>
param(
    [switch]$Rebuild,
    [string]$HostAddr = "127.0.0.1",
    [int]$Port = 8080
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# Load local .env file if present (gitignored; never commit real credentials)
$envFile = Join-Path $PSScriptRoot ".env"
if (Test-Path $envFile) {
    Get-Content $envFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and $line.Contains("=")) {
            $idx = $line.IndexOf("=")
            $k = $line.Substring(0, $idx).Trim()
            $v = $line.Substring($idx + 1).Trim()
            if ($k -and -not [Environment]::GetEnvironmentVariable($k)) {
                [Environment]::SetEnvironmentVariable($k, $v, "Process")
            }
        }
    }
}

$pgBin = "C:\Program Files\PostgreSQL\18\bin"
if (Test-Path $pgBin) {
    $env:PATH = "$pgBin;$env:PATH"
}

$zigExe = "C:\Users\ndeva\AppData\Local\Programs\zig-x86_64-windows-0.17.0\zig.exe"
$binPath = Join-Path $PSScriptRoot "zig-out\bin\Equiwell_02.exe"

if ($Rebuild -or -not (Test-Path $binPath)) {
    Write-Host "[EquiWell] Building ReleaseSafe Zig server binary..." -ForegroundColor Cyan
    & $zigExe build -Doptimize=ReleaseSafe
    if ($LASTEXITCODE -ne 0) { throw "Zig build failed with exit code $LASTEXITCODE" }
}

$env:HOST = $HostAddr
$env:PORT = "$Port"

Write-Host "[EquiWell] Launching live server at http://${HostAddr}:${Port} (Ready for Postman)" -ForegroundColor Green
Write-Host "[EquiWell] Press Ctrl+C for graceful shutdown." -ForegroundColor Yellow
& $binPath
