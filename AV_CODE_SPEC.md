# AV Code Preview — Phase 0 Specification (`0.1.0-preview.1`)

> Official open-source editor for the **AVON** programming language by LàRoft, built as a thin overlay on **Code - OSS** (MIT).

---

## 1. Locked Decisions

| Decision | Choice |
| --- | --- |
| **Repository** | `D:\av-code` → `https://github.com/SinghGurjot01-Code/av-code` (**public**, **MIT**) |
| **Architecture** | Thin overlay repo on a pinned `microsoft/vscode` (Code - OSS) release tag — VSCodium-style build scripts, `product.json`, minimal patches, branding, and GitHub Actions (no full-repo fork) |
| **Preview OS Scope** | **Windows x64 only** (`linux-x64` / `linux-arm64` follow after Phases 1–3 stabilize) |
| **Version & Identity** | `0.1.0-preview.1` (displays pinned Code - OSS version in About) · `AppName`: `AV Code` · `dataFolderName`: `.av-code` · `win32DirName`: `AV Code` · CLI alias: `avcode` |
| **Compiler (`av`)** | **Decoupled** — auto-detect installed `av` first (handling `PATH` ordering cleanly between npm's `av.cmd` and `av.exe`), with a **1-click GitHub Release download/update prompt** |
| **Marketplace** | **Open VSX** (`https://open-vsx.org/vscode/gallery`) · Telemetry disabled · Zero Microsoft proprietary Marketplace services |
| **Bundled Extensions** | Pinned `LaRoft.avon-lang` `2.0.0` VSIX downloaded at build time (no extra third-party extensions) |
| **Theme & Icons** | Custom minimal **AVON Dark** theme (`#0D0E12` base + `#d4fb2f` lime accent, matching `avon.laroft.site`) + **`AVON File Icons`** enabled by default |
| **Packaging & Updates** | Inno Setup installer + portable ZIP + `SHA256SUMS.txt` on GitHub Releases · Manual update notification banner (no background auto-updater in Preview) |

---

## 2. Repository Layout (`D:\av-code`)

```text
av-code/
├── LICENSE                       # MIT
├── README.md
├── AV_CODE_SPEC.md               # Copy of this spec
├── upstream.json                 # Pinned Code - OSS tag/commit + bundled avon-lang VSIX URL/SHA-256
├── product.json                  # AV Code branding, Open VSX gallery, zero telemetry, .av-code paths
├── branding/
│   ├── win32/                    # av-code.ico, Inno Setup banner/wizard assets (from AVON logo)
│   └── icons/                    # SVG/PNG assets
├── themes/
│   └── avon-dark-theme.json      # #0D0E12 background + #d4fb2f accent, matching avon.laroft.site
├── defaults/
│   └── settings.json             # Default colorTheme, iconTheme=avon-icons, clean PowerShell terminal
├── extensions/
│   └── av-code-core/             # Tiny built-in companion ext (Welcome page, target picker, av installer/updater)
├── patches/                      # Minimal, cleanly scoped patches applied onto Code - OSS checkout
├── scripts/
│   ├── fetch_upstream.ps1        # Clone pinned Code - OSS tag + download & SHA-256 verify avon-lang VSIX
│   ├── prepare.ps1               # Overlay product.json, branding, defaults, extensions, patches
│   ├── build_win_x64.ps1         # Build branded Code - OSS Windows x64 artifact
│   └── package_win_x64.ps1       # Portable ZIP + Inno Setup .exe + SHA256SUMS.txt
└── .github/workflows/
    └── build-win-x64.yml         # CI build & release workflow (tag-triggered)
```

---

## 3. Preview UX Scope (`av-code-core` + `LaRoft.avon-lang`)

### Included in Preview (Phase 2)
1. **Smart `av` auto-detection & 1-click installer/updater**
   - Resolve `av` on `PATH` respecting Windows ordering (`av.cmd` / `av.exe` — run `av --version` to verify the active binary so terminal CLI and LSP never silently use mismatched versions).
   - If missing or older than the latest GitHub Release, offer a 1-click download/install prompt pulling the SHA-256-verified asset from `SinghGurjot01-Code/AVON`.
2. **Custom Welcome / Get Started page**
   - Clean AVON-branded start actions: **New AVON Project (`app` / `iot` / `lib`)** (calling `av new <name> --template <t>`) and **Open Folder**.
3. **Status-bar target picker**
   - Switch active build target between all 7 built-in AVON targets: `windows-x64`, `linux-x64`, `linux-arm64`, `macos-arm64`, `android-arm64`, `thumbv7m-none-eabi`, `wasm32`.
   - Passes `--target <selected>` to build commands.
4. **Clean integrated terminal & out-of-the-box LSP**
   - Default to clean PowerShell terminal on Windows (no `* Executing task:` banners).
   - `LaRoft.avon-lang` `2.0.0` pre-bundled, `av lsp` wired automatically, `AVON File Icons` active by default.

### Explicitly Out of Scope for Preview
- Graphical `av doctor` sidebar view.
- Interactive debugger / DAP adapter (requires compiler debug symbols first — Phase 4).
- Background auto-updater & dedicated update server.
- Linux / macOS builds (post-Preview).
- Pre-bundled third-party extensions.
- Microsoft proprietary Marketplace / Remote / Pylance extensions.

---

## 4. Phased Delivery Plan

| Phase | Goal | Exit Criteria |
| --- | --- | --- |
| **Phase 0** | Spec & repo bootstrap | `SinghGurjot01-Code/av-code` created (public, MIT) with `AV_CODE_SPEC.md`, `upstream.json`, `product.json`, branding, theme |
| **Phase 1** | Reproducible Windows x64 build | Clean GitHub Actions (or local) build of pinned Code - OSS launches as **AV Code** with LaRoft icon, AVON Dark theme, zero MS branding/telemetry, Open VSX working |
| **Phase 2** | AVON-first UX | `LaRoft.avon-lang` `2.0.0` pre-bundled, `AVON File Icons` default, smart `av` detection + 1-click installer, Welcome screen, status-bar target picker verified opening & running a `.av` project in 1 click |
| **Phase 3** | Release & packaging | `av-code-0.1.0-preview.1-win-x64-setup.exe`, portable `.zip`, `SHA256SUMS.txt` published as GitHub Release pre-release; `avcode` CLI alias verified |
| **Phase 4** | Later (post-Preview) | Linux x64/ARM64 builds, SignPath code signing, DAP debugger once `av` emits debug symbols |

---

## 5. Known Risks & Guardrails

- **Heavy builds:** Code - OSS needs ~15–30 min on GitHub runners and substantial RAM/disk — keep `av-code` completely separate from `D:\Avon`.
- **SmartScreen:** Unsigned Windows installers trigger Defender/SmartScreen until code-signed (public MIT repo preserves eligibility for SignPath).
- **Legal/trademark compliance:** Remove all Microsoft/VS Code names, icons, telemetry endpoints, and proprietary gallery URLs; include `THIRD_PARTY_NOTICES.md` preserving Code - OSS MIT attribution.
- **No silent overwrites:** Verify `SHA256SUMS.txt` on every downloaded `av` release asset and `avon-lang` VSIX.
- **Note on `avon-lang` `2.0.0`:** Confirm `LaRoft.avon-lang` `2.0.0` is also published to Open VSX (and verify SHA-256 of the downloaded `.vsix` inside `upstream.json`).
