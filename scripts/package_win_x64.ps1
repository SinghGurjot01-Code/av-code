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

# 0. Strip Copilot, AI agent SDKs, Microsoft auth, devcontainer CLI, unused built-in
#    extensions, non-English locales, and test bloat before building the installer.
Write-Host "Stripping AI, Copilot, Microsoft auth, and unused built-in bloat..."
$removeRelPaths = @(
    "bin\copilot-shim",
    "resources\app\out\vs\workbench\contrib\chat\browser\widget\media\chatPet",
    "resources\app\node_modules\@microsoft\copilot-sdk",
    "resources\app\node_modules\@microsoft\copilot-sdk-win32-x64",
    "resources\app\node_modules\@anthropic-ai",
    "resources\app\node_modules\@devcontainers",
    "resources\app\node_modules.asar.unpacked\@microsoft\copilot-sdk",
    "resources\app\node_modules.asar.unpacked\@microsoft\copilot-sdk-win32-x64",
    "resources\app\node_modules.asar.unpacked\@anthropic-ai",
    "resources\app\node_modules.asar.unpacked\@devcontainers"
)
# Allowlist of built-in extensions to keep (everything else in resources\app\extensions is dropped;
# users can install any language anytime in 1 click from Open VSX).
$keepExtensions = @(
    "av-code-core",
    "laroft-avon-lang",
    "bat",
    "configuration-editing",
    "cpp",
    "css",
    "css-language-features",
    "debug-auto-launch",
    "debug-server-ready",
    "diff",
    "dotenv",
    "emmet",
    "extension-editing",
    "git",
    "git-base",
    "go",
    "html",
    "html-language-features",
    "ini",
    "javascript",
    "json",
    "json-language-features",
    "log",
    "make",
    "markdown-basics",
    "markdown-language-features",
    "merge-conflict",
    "powershell",
    "python",
    "references-view",
    "rust",
    "scss",
    "search-result",
    "shellscript",
    "simple-browser",
    "sql",
    "terminal-suggest",
    "theme-defaults",
    "theme-modern-icons",
    "theme-seti",
    "typescript-basics",
    "typescript-language-features",
    "xml",
    "yaml"
)
$freedBytes = 0
foreach ($rel in $removeRelPaths) {
    $target = Join-Path $builtDir $rel
    if (Test-Path $target) {
        $sz = (Get-ChildItem $target -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($sz) { $freedBytes += $sz }
        Remove-Item $target -Recurse -Force
        Write-Host ("  Removed {0} ({1:N1} MB)" -f $rel, ($sz / 1MB))
    }
}
# Drop every built-in extension not in $keepExtensions
$extOutDir = Join-Path $builtDir "resources\app\extensions"
$removedExtCount = 0
$removedExtBytes = 0
if (Test-Path $extOutDir) {
    Get-ChildItem $extOutDir -Directory | Where-Object { $keepExtensions -notcontains $_.Name } | ForEach-Object {
        $sz = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        if ($sz) { $removedExtBytes += $sz; $freedBytes += $sz }
        Remove-Item $_.FullName -Recurse -Force
        $removedExtCount++
        Write-Host ("  Removed extension {0} ({1:N1} MB)" -f $_.Name, ($sz / 1MB))
    }
    Write-Host ("  Removed {0} unused built-in extensions ({1:N1} MB)" -f $removedExtCount, ($removedExtBytes / 1MB))
}
# Catch any versioned/platform-suffixed copilot-sdk or claude-agent-sdk directories
foreach ($nmRoot in @("resources\app\node_modules\@microsoft", "resources\app\node_modules.asar.unpacked\@microsoft")) {
    $dir = Join-Path $builtDir $nmRoot
    if (Test-Path $dir) {
        Get-ChildItem $dir -Directory -Filter "copilot*" -ErrorAction SilentlyContinue | ForEach-Object {
            $sz = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            if ($sz) { $freedBytes += $sz }
            Remove-Item $_.FullName -Recurse -Force
            Write-Host ("  Removed {0}\{1} ({2:N1} MB)" -f $nmRoot, $_.Name, ($sz / 1MB))
        }
    }
}
# Strip unused non-English Chromium locales (keep en-US only)
$localesDir = Join-Path $builtDir "locales"
if (Test-Path $localesDir) {
    Get-ChildItem $localesDir -Filter "*.pak" | Where-Object { $_.Name -ne "en-US.pak" } | ForEach-Object {
        $freedBytes += $_.Length
        Remove-Item $_.FullName -Force
    }
}
# Strip source maps if any slipped into resources/app
Get-ChildItem (Join-Path $builtDir "resources\app") -Recurse -Filter "*.map" -File -ErrorAction SilentlyContinue | ForEach-Object {
    $freedBytes += $_.Length
    Remove-Item $_.FullName -Force
}
Write-Host ("Total stripped bloat: {0:N1} MB" -f ($freedBytes / 1MB))

# Audit top remaining unpacked directories so we can verify zero AI leftovers
$auditDir = Join-Path $builtDir "resources\app\node_modules.asar.unpacked"
if (Test-Path $auditDir) {
    Write-Host "Top remaining node_modules.asar.unpacked entries:"
    Get-ChildItem $auditDir -Directory | ForEach-Object {
        $sz = (Get-ChildItem $_.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        [PSCustomObject]@{ Name = $_.Name; MB = [Math]::Round(($sz / 1MB), 1) }
    } | Sort-Object MB -Descending | Select-Object -First 12 | ForEach-Object {
        Write-Host ("  {0}: {1} MB" -f $_.Name, $_.MB)
    }
}

# Also remove copilotVersions field from built product.json if Code - OSS injected it
$builtProd = Join-Path $builtDir "resources\app\product.json"
if (Test-Path $builtProd) {
    $pj = Get-Content $builtProd -Raw | ConvertFrom-Json
    if ($pj.PSObject.Properties["copilotVersions"]) {
        $pj.PSObject.Properties.Remove("copilotVersions")
        $pj | ConvertTo-Json -Depth 20 | Set-Content $builtProd -Encoding UTF8
        Write-Host "  Stripped copilotVersions from packaged product.json"
    }
}

# Ensure bundled defaults ship inside resources/app/av-code-defaults
$appDefaults = Join-Path $builtDir "resources\app\av-code-defaults"
New-Item -ItemType Directory -Force -Path $appDefaults | Out-Null
Copy-Item (Join-Path $RepoRoot "defaults\settings.json") (Join-Path $appDefaults "settings.json") -Force
Copy-Item (Join-Path $RepoRoot "THIRD_PARTY_NOTICES.md") (Join-Path $builtDir "THIRD_PARTY_NOTICES.md") -Force

# 1. Upgrade Inno Setup compression from lzma -> lzma2/max (32-bit ISCC safe, smaller installer)
$issFile = Join-Path $vscodeDir "build\win32\code.iss"
if (Test-Path $issFile) {
    $iss = Get-Content $issFile -Raw
    if ($iss -match "Compression=lzma(\r?\n)") {
        $iss = $iss -replace "Compression=lzma(\r?\n)", "Compression=lzma2/max`$1"
        Set-Content -Path $issFile -Value $iss -NoNewline
        Write-Host "Upgraded Inno Setup compression to lzma2/max (SolidCompression=yes)"
    }
}

# 2. Build Inno Setup installer via Code - OSS gulp target (no portable ZIP)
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
Write-Host "Final packaged file sizes:"
Get-ChildItem $OutDir -File | Sort-Object Name | ForEach-Object {
    Write-Host ("  {0}: {1:N1} MB ({2:N0} bytes)" -f $_.Name, ($_.Length / 1MB), $_.Length)
}
