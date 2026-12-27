param(
    [string]$WorkDir = "",
    [string]$AvonVsixPath = "",
    [switch]$SkipCodeOss,
    [switch]$SkipVsixHashCheck
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $WorkDir) {
    $WorkDir = Join-Path $RepoRoot ".work"
}

$upstream = Get-Content (Join-Path $RepoRoot "upstream.json") -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null

if (-not $SkipCodeOss) {
    $vscodeDir = Join-Path $WorkDir "vscode"
    if (-not (Test-Path (Join-Path $vscodeDir ".git"))) {
        Write-Host "Cloning Code - OSS $($upstream.codeOss.tag)..."
        git clone --depth 1 --branch $upstream.codeOss.tag $upstream.codeOss.repo $vscodeDir
        if ($LASTEXITCODE -ne 0) { throw "git clone failed for Code - OSS $($upstream.codeOss.tag)" }
    } else {
        Write-Host "Code - OSS checkout already exists at $vscodeDir"
    }

    $actualCommit = (git -C $vscodeDir rev-parse HEAD).Trim()
    if ($actualCommit -ne $upstream.codeOss.commit) {
        throw "Code - OSS commit mismatch! Expected $($upstream.codeOss.commit), got $actualCommit"
    }
    Write-Host "Verified Code - OSS commit: $actualCommit"
}

$extDir = Join-Path $WorkDir "bundled-vsix"
New-Item -ItemType Directory -Force -Path $extDir | Out-Null

foreach ($ext in $upstream.bundledExtensions) {
    $destVsix = Join-Path $extDir $ext.vsixFileName
    $candidates = @()
    if ($AvonVsixPath) { $candidates += $AvonVsixPath }
    $candidates += (Join-Path "D:\Avon\dist\vscode" $ext.vsixFileName)

    if (-not (Test-Path $destVsix)) {
        $copied = $false
        foreach ($cand in $candidates) {
            if ($cand -and (Test-Path $cand)) {
                Copy-Item $cand $destVsix -Force
                Write-Host "Copied $($ext.vsixFileName) from $cand"
                $copied = $true
                break
            }
        }
        if (-not $copied -and $ext.openVsxPublished) {
            $url = "https://open-vsx.org/api/$($ext.id.Replace('.', '/'))/$($ext.version)/file/$($ext.id)-$($ext.version).vsix"
            Write-Host "Downloading $($ext.vsixFileName) from Open VSX..."
            Invoke-WebRequest -Uri $url -OutFile $destVsix -UseBasicParsing
            $copied = $true
        }
        if (-not $copied) {
            throw "Could not locate $($ext.vsixFileName). Pass -AvonVsixPath <path> or publish $($ext.id) $($ext.version) to Open VSX."
        }
    }

    $hash = (Get-FileHash -Algorithm SHA256 $destVsix).Hash.ToUpper()
    if (-not $SkipVsixHashCheck -and $hash -ne $ext.sha256.ToUpper()) {
        Remove-Item $destVsix -Force -ErrorAction SilentlyContinue
        throw "SHA-256 mismatch for $($ext.vsixFileName)! Expected $($ext.sha256), got $hash"
    }
    Write-Host "Verified $($ext.vsixFileName) SHA-256: $hash"
}
