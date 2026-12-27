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
    throw "Code - OSS checkout not found at $vscodeDir. Run .\scripts\fetch_upstream.ps1 first."
}

$upstream = Get-Content (Join-Path $RepoRoot "upstream.json") -Raw | ConvertFrom-Json

# 1. Overlay product.json (strip proprietary MS gallery/telemetry fields cleanly)
$prodSrc = Join-Path $RepoRoot "product.json"
$prodDst = Join-Path $vscodeDir "product.json"
Copy-Item $prodSrc $prodDst -Force
Write-Host "Applied product.json"

# 2. Overlay LICENSE and THIRD_PARTY_NOTICES
Copy-Item (Join-Path $RepoRoot "LICENSE") (Join-Path $vscodeDir "LICENSE.txt") -Force
Copy-Item (Join-Path $RepoRoot "THIRD_PARTY_NOTICES.md") (Join-Path $vscodeDir "THIRD_PARTY_NOTICES.md") -Force

# 3. Overlay Windows branding icons and Inno Setup wizard BMPs
$winRes = Join-Path $vscodeDir "resources\win32"
Copy-Item (Join-Path $RepoRoot "branding\win32\*") $winRes -Force
Write-Host "Applied branding/win32 assets"

# 4. Copy built-in companion extension (av-code-core + AVON Dark theme)
$extRoot = Join-Path $vscodeDir "extensions"
$coreDst = Join-Path $extRoot "av-code-core"
if (Test-Path $coreDst) { Remove-Item $coreDst -Recurse -Force }
Copy-Item (Join-Path $RepoRoot "extensions\av-code-core") $coreDst -Recurse -Force
Write-Host "Installed built-in extension: av-code-core"

# 5. Extract pinned bundled VSIX extensions (LaRoft.avon-lang) into built-in extensions/
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($ext in $upstream.bundledExtensions) {
    $vsix = Join-Path $WorkDir "bundled-vsix\$($ext.vsixFileName)"
    if (-not (Test-Path $vsix)) {
        throw "Bundled VSIX missing at $vsix. Run .\scripts\fetch_upstream.ps1 first."
    }
    $slug = $ext.id.ToLower().Replace(".", "-")
    $tmp = Join-Path $WorkDir "tmp-ext-$slug"
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
    [System.IO.Compression.ZipFile]::ExtractToDirectory($vsix, $tmp)

    $dst = Join-Path $extRoot $slug
    if (Test-Path $dst) { Remove-Item $dst -Recurse -Force }
    Copy-Item (Join-Path $tmp "extension") $dst -Recurse -Force
    Remove-Item $tmp -Recurse -Force
    Write-Host "Installed built-in extension: $($ext.id) $($ext.version) -> extensions/$slug"
}

# 6. Copy default settings into resources for packaging script
$defDst = Join-Path $vscodeDir "resources\av-code-defaults"
New-Item -ItemType Directory -Force -Path $defDst | Out-Null
Copy-Item (Join-Path $RepoRoot "defaults\settings.json") (Join-Path $defDst "settings.json") -Force
Write-Host "Staged defaults/settings.json"

# 7. Apply optional patches under patches/*.patch
$patchFiles = Get-ChildItem (Join-Path $RepoRoot "patches") -Filter "*.patch" -ErrorAction SilentlyContinue | Sort-Object Name
foreach ($pf in $patchFiles) {
    Write-Host "Applying patch: $($pf.Name)"
    git -C $vscodeDir apply --whitespace=nowarn $pf.FullName
    if ($LASTEXITCODE -ne 0) { throw "Failed to apply patch $($pf.Name)" }
}

Write-Host "AV Code overlay preparation complete."
