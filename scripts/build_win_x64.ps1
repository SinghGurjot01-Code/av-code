param(
    [string]$WorkDir = ""
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $WorkDir) {
    $WorkDir = Join-Path $RepoRoot ".work"
}

$vscodeDir = Join-Path $WorkDir "vscode"
if (-not (Test-Path $vscodeDir)) {
    throw "Code - OSS checkout not found at $vscodeDir. Run fetch_upstream.ps1 and prepare.ps1 first."
}

$env:NODE_OPTIONS = "--max-old-space-size=8192"
$env:CHILD_CONCURRENCY = "1"
$env:VSCODE_QUALITY = "stable"

Push-Location $vscodeDir
try {
    Write-Host "Installing npm dependencies in Code - OSS..."
    npm ci
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "npm ci failed; retrying with npm install..."
        npm install --no-audit --no-fund
        if ($LASTEXITCODE -ne 0) { throw "npm install failed" }
    }

    Write-Host "Building AV Code (Windows x64)..."
    npm run gulp -- vscode-win32-x64-min
    if ($LASTEXITCODE -ne 0) { throw "gulp vscode-win32-x64-min failed" }

    Write-Host "Build completed cleanly."
} finally {
    Pop-Location
}
