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

# Code - OSS 1.151.1 invokes signtool.exe during win32 packaging (stripAuthenticodeSignature).
# On windows-latest runners it lives under Windows Kits\10\bin\<ver>\x64 and isn't on PATH by default.
if (-not (Get-Command signtool.exe -ErrorAction SilentlyContinue)) {
    $kitRoot = Join-Path ${env:ProgramFiles(x86)} "Windows Kits\10\bin"
    if (Test-Path $kitRoot) {
        $signtool = Get-ChildItem -Path $kitRoot -Filter "signtool.exe" -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match "\\x64\\signtool\.exe$" } |
            Sort-Object FullName -Descending |
            Select-Object -First 1
        if ($signtool) {
            $env:PATH = "$($signtool.DirectoryName);$env:PATH"
            Write-Host "Added signtool.exe directory to PATH: $($signtool.DirectoryName)"
        }
    }
}

Push-Location $vscodeDir
try {
    Write-Host "Installing dependencies in Code - OSS via pnpm..."
    pnpm install --frozen-lockfile
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "pnpm install --frozen-lockfile failed; retrying without frozen lockfile..."
        pnpm install --no-frozen-lockfile
        if ($LASTEXITCODE -ne 0) { throw "pnpm install failed" }
    }

    Write-Host "Building AV Code (Windows x64)..."
    pnpm run gulp vscode-win32-x64-min
    if ($LASTEXITCODE -ne 0) { throw "gulp vscode-win32-x64-min failed" }

    Write-Host "Build completed cleanly."
} finally {
    Pop-Location
}
