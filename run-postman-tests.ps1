<#
.SYNOPSIS
    Runs the complete EquiWell Postman Collection via Newman (Postman's official CLI runner)
    against a live instance of the Zig + PostgreSQL 18 server.
#>
param(
    [switch]$UseRunningServer
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

# Load local .env file if present (gitignored)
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

$collection = Join-Path $PSScriptRoot "postman\EquiWell_Enterprise_API.postman_collection.json"
$environment = Join-Path $PSScriptRoot "postman\EquiWell_Local.postman_environment.json"
$binPath = Join-Path $PSScriptRoot "zig-out\bin\Equiwell_02.exe"

$serverProc = $null
try {
    if (-not $UseRunningServer) {
        if (-not (Test-Path $binPath)) {
            $zigExe = "C:\Users\ndeva\AppData\Local\Programs\zig-x86_64-windows-0.17.0\zig.exe"
            & $zigExe build -Doptimize=ReleaseSafe
            if ($LASTEXITCODE -ne 0) { throw "Zig build failed" }
        }
        Write-Host "[Postman/Newman] Starting live EquiWell Zig + PostgreSQL 18 server..." -ForegroundColor Cyan
        $serverProc = Start-Process -FilePath $binPath -PassThru -NoNewWindow
        Start-Sleep -Seconds 2
    }

    Write-Host "[Postman/Newman] Executing Postman Collection: $collection" -ForegroundColor Green
    $npmDir = Join-Path $env:APPDATA "npm"
    if (-not (Test-Path $npmDir)) { New-Item -ItemType Directory -Path $npmDir -Force | Out-Null }

    $newmanArgs = @("--yes", "newman", "run", $collection, "-e", $environment, "--color", "on")
    if ($env:EQUIWELL_SEED_PASSWORD) {
        $newmanArgs += @("--env-var", "seed_password=$($env:EQUIWELL_SEED_PASSWORD)")
    }
    & npx @newmanArgs
    exit $LASTEXITCODE
} finally {
    if ($null -ne $serverProc) {
        Stop-Process -Id $serverProc.Id -Force -ErrorAction SilentlyContinue
    }
}
