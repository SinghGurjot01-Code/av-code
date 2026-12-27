param(
    [string]$WorkDir = "",
    [string]$OutDir = "",
    [switch]$SkipInstaller
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $WorkDir) { $WorkDir = Join-Path $RepoRoot ".work" }
if (-not $OutDir) { $OutDir = Join-Path $RepoRoot "dist" }

$upstream = Get-Content (Join-Path $RepoRoot "upstream.json") -Raw | ConvertFrom-Json
$ver = $upstream.avCodeVersion
$vscodeDir = Join-Path $WorkDir "vscode"
$builtDir = Join-Path $WorkDir "VSCode-win32-x64"
if (-not (Test-Path $builtDir)) {
    throw "Built Windows x64 directory not found at $builtDir. Run build_win_x64.ps1 first."
}

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Ensure bundled defaults ship inside resources/app/av-code-defaults
$appDefaults = Join-Path $builtDir "resources\app\av-code-defaults"
New-Item -ItemType Directory -Force -Path $appDefaults | Out-Null
Copy-Item (Join-Path $RepoRoot "defaults\settings.json") (Join-Path $appDefaults "settings.json") -Force
Copy-Item (Join-Path $RepoRoot "THIRD_PARTY_NOTICES.md") (Join-Path $builtDir "THIRD_PARTY_NOTICES.md") -Force

# 1. Portable ZIP (with data/ directory note — portable mode uses .av-code beside exe or user profile)
$zipName = "av-code-$ver-win-x64-portable.zip"
$zipPath = Join-Path $OutDir $zipName
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Write-Host "Creating portable ZIP: $zipName"
Compress-Archive -Path (Join-Path $builtDir "*") -DestinationPath $zipPath -CompressionLevel Optimal

# 2. Optional Inno Setup installer via Code - OSS gulp target
if (-not $SkipInstaller) {
    Push-Location $vscodeDir
    try {
        Write-Host "Building Inno Setup installer..."
        pnpm run gulp vscode-win32-x64-inno-updater
        if ($LASTEXITCODE -ne 0) { throw "gulp vscode-win32-x64-inno-updater failed" }
        pnpm run gulp vscode-win32-x64-user-setup
        if ($LASTEXITCODE -ne 0) {
            throw "Inno Setup build failed."
        }
    } finally {
        Pop-Location
    }

    $setupCand = Get-ChildItem (Join-Path $vscodeDir ".build\win32-x64\user-setup") -Filter "*.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($setupCand) {
        $setupName = "av-code-$ver-win-x64-setup.exe"
        Copy-Item $setupCand.FullName (Join-Path $OutDir $setupName) -Force
        Write-Host "Copied installer: $setupName"
    }
}

# 3. SHA256SUMS.txt
$sumsPath = Join-Path $OutDir "SHA256SUMS.txt"
$lines = @()
Get-ChildItem $OutDir -File | Where-Object { $_.Name -ne "SHA256SUMS.txt" } | Sort-Object Name | ForEach-Object {
    $h = (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToUpper()
    $lines += "$h  $($_.Name)"
}
Set-Content -Path $sumsPath -Value ($lines -join "`n") -Encoding ASCII
Write-Host "Wrote SHA256SUMS.txt:"
Get-Content $sumsPath
