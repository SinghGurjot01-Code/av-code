# AV Code (`0.1.0-preview.1`)

The official open-source editor for the **[AVON](https://avon.laroft.site/)** programming language by LàRoft — built as a **thin overlay** on **Code - OSS** (MIT).

- **No full fork:** Only `product.json`, branding, the `AVON Dark` theme, default settings, the tiny `av-code-core` companion extension, minimal patches, build scripts, and GitHub Actions live in this repo.
- **Open VSX + zero telemetry:** Uses [Open VSX](https://open-vsx.org/) for extensions, disables telemetry, and removes Microsoft proprietary Marketplace branding/services.
- **AVON-first out of the box:**
  - Pre-bundles `LaRoft.avon-lang` `2.0.0` (syntax, `av lsp`, runner, formatter, snippets, `AVON File Icons`).
  - **AVON Dark** theme matching `avon.laroft.site` (`#0D0E12` base + `#d4fb2f` lime accent).
  - Smart `av` auto-detection (handles Windows `av.cmd` vs `av.exe` `PATH` ordering cleanly) with a 1-click SHA-256-verified GitHub Release installer/updater prompt.
  - Custom Welcome page with **New AVON Project (`app` / `iot` / `lib`)** and **Open Folder**.
  - Status-bar target picker covering all 7 built-in AVON targets (`windows-x64`, `linux-x64`, `linux-arm64`, `macos-arm64`, `android-arm64`, `thumbv7m-none-eabi`, `wasm32`).
  - Clean PowerShell integrated terminal defaults (no `* Executing task:` banners).
  - CLI alias: `avcode`.

## Preview Scope
- **Target OS:** Windows x64 (`linux-x64` / `linux-arm64` planned after Preview stabilizes).
- **Compiler (`av`):** Decoupled (auto-detected or 1-click download from [`SinghGurjot01-Code/AVON`](https://github.com/SinghGurjot01-Code/AVON/releases/latest)).
- **Spec:** See [`AV_CODE_SPEC.md`](AV_CODE_SPEC.md).

## Building Windows x64

```powershell
# 1. Fetch pinned Code - OSS (1.151.1) and verify avon-lang-2.0.0.vsix SHA-256
.\scripts\fetch_upstream.ps1 -AvonVsixPath D:\Avon\dist\vscode\avon-lang-2.0.0.vsix

# 2. Apply AV Code overlay (product.json, branding, defaults, themes, extensions, patches)
.\scripts\prepare.ps1

# 3. Build branded Code - OSS Windows x64 binary (requires Node 24.22.3 + VS Build Tools + Python)
.\scripts\build_win_x64.ps1

# 4. Package portable ZIP, Inno Setup installer, and SHA256SUMS.txt
.\scripts\package_win_x64.ps1
```

## Licensing & Attribution
AV Code overlay files are **MIT-licensed** (LàRoft). Built on Code - OSS (MIT, Microsoft Corporation). See [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
AV Code is an independent project and is **not** affiliated with or endorsed by Microsoft Corporation.
