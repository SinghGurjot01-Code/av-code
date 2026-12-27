"use strict";

const vscode = require("vscode");
const { execFile } = require("child_process");
const crypto = require("crypto");
const fs = require("fs");
const https = require("https");
const os = require("os");
const path = require("path");

const AV_CODE_VERSION = "0.1.0-preview.1";
const AVON_REPO = "SinghGurjot01-Code/AVON";
const AV_CODE_REPO = "SinghGurjot01-Code/av-code";
const INSTALL_ROOT = process.platform === "win32"
  ? path.join(process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local"), "Programs", "AVON")
  : path.join(os.homedir(), ".local", "avon");

const TARGETS = [
  { label: "windows-x64", description: "PE32+ native executable (.exe)" },
  { label: "linux-x64", description: "Static ELF64 binary" },
  { label: "linux-arm64", description: "Static ELF64 ARM64 / Raspberry Pi" },
  { label: "macos-arm64", description: "Mach-O 64 + ad-hoc CodeSignature (subset)" },
  { label: "android-arm64", description: "PIC ELF64 shared library (.so)" },
  { label: "thumbv7m-none-eabi", description: "Bare-metal ARM Cortex-M3 ELF32" },
  { label: "wasm32", description: "WebAssembly 1.0 MVP (.wasm)" }
];

let targetBarItem = null;
let compilerBarItem = null;
let buildTerminal = null;

function parseSemver(str) {
  const m = /(\d+)\.(\d+)\.(\d+)/.exec(str || "");
  if (!m) return null;
  return [parseInt(m[1], 10), parseInt(m[2], 10), parseInt(m[3], 10)];
}

function cmpSemver(a, b) {
  if (!a && !b) return 0;
  if (!a) return -1;
  if (!b) return 1;
  for (let i = 0; i < 3; i++) {
    if (a[i] !== b[i]) return a[i] - b[i];
  }
  return 0;
}

function execText(cmd, args, timeoutMs = 4000) {
  return new Promise((resolve) => {
    const isCmd = process.platform === "win32" && /\.(cmd|bat)$/i.test(cmd);
    const file = isCmd ? "cmd.exe" : cmd;
    const argv = isCmd ? ["/d", "/s", "/c", cmd, ...args] : args;
    execFile(file, argv, { timeout: timeoutMs, windowsHide: true }, (err, stdout, stderr) => {
      if (err) return resolve(null);
      resolve((stdout || stderr || "").trim());
    });
  });
}

function findCompilerCandidates() {
  const seen = new Set();
  const list = [];
  const add = (p) => {
    if (!p) return;
    const norm = path.normalize(p);
    const key = process.platform === "win32" ? norm.toLowerCase() : norm;
    if (seen.has(key)) return;
    if (fs.existsSync(norm)) {
      seen.add(key);
      list.push(norm);
    }
  };

  const cfg = vscode.workspace.getConfiguration("avon");
  const configured = (cfg.get("serverPath") || "").trim();
  if (configured) add(configured);

  const names = process.platform === "win32" ? ["av.exe", "av.cmd"] : ["av"];
  const pathEnv = process.env.PATH || "";
  for (const dir of pathEnv.split(path.delimiter)) {
    if (!dir) continue;
    for (const n of names) {
      add(path.join(dir, n));
    }
  }

  add(path.join(INSTALL_ROOT, "bin", process.platform === "win32" ? "av.exe" : "av"));
  return list;
}

async function detectBestCompiler() {
  const cands = findCompilerCandidates();
  const results = [];
  for (const p of cands) {
    const out = await execText(p, ["--version"]);
    const verStr = out ? (/avon\s+([^\s]+)/i.exec(out)?.[1] || out.split(/\r?\n/)[0]) : null;
    const sem = parseSemver(verStr);
    if (sem) {
      results.push({ path: p, version: verStr, semver: sem, raw: out });
    }
  }
  results.sort((a, b) => {
    const d = cmpSemver(b.semver, a.semver);
    if (d !== 0) return d;
    // Prefer native av.exe over av.cmd when versions match (needed for reliable stdio LSP).
    const aExe = a.path.toLowerCase().endsWith(".exe") ? 0 : 1;
    const bExe = b.path.toLowerCase().endsWith(".exe") ? 0 : 1;
    return aExe - bExe;
  });
  return { best: results[0] || null, all: results };
}

function httpsGetBuffer(url, redirects = 0) {
  return new Promise((resolve, reject) => {
    if (redirects > 5) return reject(new Error("Too many redirects"));
    const req = https.get(url, {
      headers: { "User-Agent": `AV-Code/${AV_CODE_VERSION}` },
      timeout: 15000
    }, (res) => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        res.resume();
        return resolve(httpsGetBuffer(res.headers.location, redirects + 1));
      }
      if (res.statusCode !== 200) {
        res.resume();
        return reject(new Error(`HTTP ${res.statusCode} for ${url}`));
      }
      const chunks = [];
      res.on("data", (c) => chunks.push(c));
      res.on("end", () => resolve(Buffer.concat(chunks)));
    });
    req.on("timeout", () => req.destroy(new Error("Request timed out")));
    req.on("error", reject);
  });
}

async function fetchLatestRelease(repo) {
  try {
    const buf = await httpsGetBuffer(`https://api.github.com/repos/${repo}/releases/latest`);
    return JSON.parse(buf.toString("utf8"));
  } catch (_) {
    return null;
  }
}

function sha256Hex(buf) {
  return crypto.createHash("sha256").update(buf).digest("hex").toUpperCase();
}

function parseChecksumForAsset(sumsText, assetName) {
  for (const line of sumsText.split(/\r?\n/)) {
    const m = /^([0-9a-fA-F]{64})\s+\*?(.+)$/.exec(line.trim());
    if (m && m[2].trim().endsWith(assetName)) {
      return m[1].toUpperCase();
    }
  }
  return null;
}

async function installOrUpdateCompiler() {
  if (process.platform !== "win32") {
    vscode.env.openExternal(vscode.Uri.parse(`https://github.com/${AVON_REPO}/releases/latest`));
    return;
  }

  await vscode.window.withProgress({
    location: vscode.ProgressLocation.Notification,
    title: "Installing AVON compiler from GitHub Releases...",
    cancellable: false
  }, async (progress) => {
    try {
      progress.report({ message: "Checking latest release..." });
      const rel = await fetchLatestRelease(AVON_REPO);
      if (!rel || !Array.isArray(rel.assets)) {
        throw new Error("Could not reach GitHub Releases for SinghGurjot01-Code/AVON.");
      }

      const zipAsset = rel.assets.find((a) => /windows-x86_64\.zip$/i.test(a.name));
      const sumsAsset = rel.assets.find((a) => a.name === "SHA256SUMS.txt");
      if (!zipAsset || !sumsAsset) {
        throw new Error(`Release ${rel.tag_name} is missing the Windows portable ZIP or SHA256SUMS.txt.`);
      }

      progress.report({ message: `Downloading ${zipAsset.name}...` });
      const [zipBuf, sumsBuf] = await Promise.all([
        httpsGetBuffer(zipAsset.browser_download_url),
        httpsGetBuffer(sumsAsset.browser_download_url)
      ]);

      progress.report({ message: "Verifying SHA-256 checksum..." });
      const expected = parseChecksumForAsset(sumsBuf.toString("utf8"), zipAsset.name);
      const actual = sha256Hex(zipBuf);
      if (!expected || expected !== actual) {
        throw new Error(`SHA-256 mismatch for ${zipAsset.name}. Expected ${expected || "missing"}, got ${actual}.`);
      }

      const tmpZip = path.join(os.tmpdir(), zipAsset.name);
      const tmpDir = path.join(os.tmpdir(), `avon-extract-${Date.now()}`);
      fs.writeFileSync(tmpZip, zipBuf);
      fs.mkdirSync(tmpDir, { recursive: true });

      progress.report({ message: "Extracting to LocalAppData\\Programs\\AVON..." });
      const extractOut = await execText("powershell.exe", [
        "-NoProfile",
        "-NonInteractive",
        "-Command",
        `Expand-Archive -LiteralPath '${tmpZip.replace(/'/g, "''")}' -DestinationPath '${tmpDir.replace(/'/g, "''")}' -Force`
      ], 30000);
      if (extractOut === null) {
        throw new Error("Failed to extract portable ZIP with Expand-Archive.");
      }

      // Locate bin/av.exe inside extracted archive (handles optional top-level folder).
      let payloadRoot = tmpDir;
      if (!fs.existsSync(path.join(payloadRoot, "bin", "av.exe"))) {
        const sub = fs.readdirSync(tmpDir).find((n) => fs.existsSync(path.join(tmpDir, n, "bin", "av.exe")));
        if (sub) payloadRoot = path.join(tmpDir, sub);
      }
      if (!fs.existsSync(path.join(payloadRoot, "bin", "av.exe"))) {
        throw new Error("Extracted archive did not contain bin/av.exe.");
      }

      fs.mkdirSync(INSTALL_ROOT, { recursive: true });
      fs.cpSync(payloadRoot, INSTALL_ROOT, { recursive: true, force: true });

      const avExe = path.join(INSTALL_ROOT, "bin", "av.exe");
      await vscode.workspace.getConfiguration("avon").update("serverPath", avExe, vscode.ConfigurationTarget.Global);

      try { fs.rmSync(tmpDir, { recursive: true, force: true }); } catch (_) {}
      try { fs.rmSync(tmpZip, { force: true }); } catch (_) {}

      await updateCompilerStatusBar();
      const choice = await vscode.window.showInformationMessage(
        `Installed AVON ${rel.tag_name} (SHA-256 verified) to ${avExe}. Restart the language server to apply.`,
        "Restart LSP"
      );
      if (choice === "Restart LSP") {
        vscode.commands.executeCommand("avon.restartServer");
      }
    } catch (err) {
      vscode.window.showErrorMessage(`AVON install failed: ${err.message}`);
    }
  });
}

function getTerminal(cwd) {
  if (!buildTerminal) {
    buildTerminal = vscode.window.createTerminal({ name: "AV Code", cwd });
  }
  return buildTerminal;
}

function quotePs(s) {
  return /[\s"'$`&|;<>()^]/.test(s) ? `'${s.replace(/'/g, "''")}'` : s;
}

async function createNewProject(templateArg) {
  const templates = [
    { label: "app", description: "Native executable application" },
    { label: "iot", description: "Embedded / Raspberry Pi starter profile" },
    { label: "lib", description: "Reusable AVON library module" }
  ];
  const tpl = templateArg || (await vscode.window.showQuickPick(templates, { placeHolder: "Select an AVON project template" }))?.label;
  if (!tpl) return;

  const name = await vscode.window.showInputBox({
    prompt: `Project name (template: ${tpl})`,
    value: "my_avon_app",
    validateInput: (v) => (/^[a-zA-Z0-9_-]+$/.test(v) ? null : "Use letters, numbers, '-' or '_' only.")
  });
  if (!name) return;

  const picked = await vscode.window.showOpenDialog({
    canSelectFiles: false,
    canSelectFolders: true,
    canSelectMany: false,
    openLabel: "Create Project Here"
  });
  if (!picked || !picked.length) return;

  const { best } = await detectBestCompiler();
  if (!best) {
    const pick = await vscode.window.showWarningMessage("AVON compiler (av) is not installed yet.", "Install AVON");
    if (pick === "Install AVON") await installOrUpdateCompiler();
    return;
  }

  const parentDir = picked[0].fsPath;
  const projectDir = path.join(parentDir, name);
  const out = await execText(best.path, ["new", name, "--template", tpl], 15000);
  if (out === null && !fs.existsSync(projectDir)) {
    const term = getTerminal(parentDir);
    term.show(true);
    term.sendText(`Set-Location ${quotePs(parentDir)}; av new ${quotePs(name)} --template ${tpl}`, true);
    return;
  }
  await vscode.commands.executeCommand("vscode.openFolder", vscode.Uri.file(projectDir), false);
}

function getSelectedTarget() {
  return vscode.workspace.getConfiguration("avCode").get("target", "windows-x64");
}

function updateTargetStatusBar() {
  if (!targetBarItem) return;
  const t = getSelectedTarget();
  targetBarItem.text = `$(chip) ${t}`;
  targetBarItem.tooltip = `AVON target: ${t} (click to switch)`;
  targetBarItem.show();
}

async function updateCompilerStatusBar() {
  if (!compilerBarItem) return;
  const { best, all } = await detectBestCompiler();
  if (!best) {
    compilerBarItem.text = "$(warning) AVON: Not installed";
    compilerBarItem.tooltip = "Click to install the latest AVON compiler from GitHub Releases";
  } else {
    const mismatch = all.length > 1 && cmpSemver(all[0].semver, all[all.length - 1].semver) !== 0;
    compilerBarItem.text = mismatch ? `$(check) av ${best.version} (!)` : `$(check) av ${best.version}`;
    compilerBarItem.tooltip = all.map((c) => `${c.version} — ${c.path}`).join("\n");
  }
  compilerBarItem.show();
}

function welcomeHtml(compilerInfo) {
  const statusText = compilerInfo
    ? `Detected <code>av ${compilerInfo.version}</code> (${compilerInfo.path.replace(/&/g, "&amp;").replace(/</g, "&lt;")})`
    : `Compiler not detected yet — click <strong>Install AVON</strong> below.`;
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><style>
body{margin:0;background:#0d0e12;color:#eceef2;font:15px/1.55 "Segoe UI",system-ui,sans-serif;padding:48px 32px}
.wrap{max-width:720px;margin:0 auto}
.brand{display:flex;align-items:center;gap:12px;margin-bottom:8px}
.brand svg{width:34px;height:28px;fill:#d4fb2f}
h1{font-size:34px;font-weight:700;margin:0}
.sub{color:#9ba1ae;margin:0 0 28px}
.status{background:#12141b;border:1px solid #252936;border-radius:12px;padding:12px 16px;margin-bottom:24px;font-size:13px;color:#cfd3dc}
.status code{color:#d4fb2f}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:14px;margin-bottom:24px}
button{cursor:pointer;border-radius:12px;padding:14px 16px;font:inherit;text-align:left;border:1px solid #252936;background:#12141b;color:#eceef2}
button:hover{border-color:#d4fb2f}
button.pri{background:#d4fb2f;color:#0d0e12;border-color:#d4fb2f;font-weight:600}
button small{display:block;font-weight:400;opacity:.8;margin-top:4px;font-size:12px}
.foot{color:#7d8392;font-size:12px;margin-top:24px}
a{color:#d4fb2f}
</style></head><body><div class="wrap">
<div class="brand"><svg viewBox="0 0 32 24"><path d="M13 0h6l13 24h-8l-2-5-9 5H0zm3 8-5 10 9-5z"/></svg><h1>AV Code</h1></div>
<p class="sub">Official AVON Editor · Preview ${AV_CODE_VERSION}</p>
<div class="status">${statusText}</div>
<div class="grid">
  <button class="pri" data-cmd="newApp">New AVON App<small>av new --template app</small></button>
  <button data-cmd="newIot">New IoT / Pi Project<small>av new --template iot</small></button>
  <button data-cmd="newLib">New AVON Library<small>av new --template lib</small></button>
  <button data-cmd="openFolder">Open Folder<small>Open an existing project</small></button>
  <button data-cmd="install">Install / Update av<small>SHA-256 verified GitHub Release</small></button>
  <button data-cmd="target">Select Build Target<small>7 built-in native targets</small></button>
</div>
<p class="foot">Docs: <a href="https://avon.laroft.site/docs">avon.laroft.site/docs</a> · Telemetry disabled · Extensions via Open VSX</p>
</div><script>
const api=acquireVsCodeApi();
document.querySelectorAll('button[data-cmd]').forEach(b=>b.onclick=()=>api.postMessage({cmd:b.dataset.cmd}));
</script></body></html>`;
}

async function openWelcomePanel() {
  const { best } = await detectBestCompiler();
  const panel = vscode.window.createWebviewPanel("avCode.welcome", "Welcome to AV Code", vscode.ViewColumn.One, {
    enableScripts: true
  });
  panel.webview.html = welcomeHtml(best);
  panel.webview.onDidReceiveMessage(async (msg) => {
    if (msg.cmd === "newApp") await createNewProject("app");
    else if (msg.cmd === "newIot") await createNewProject("iot");
    else if (msg.cmd === "newLib") await createNewProject("lib");
    else if (msg.cmd === "openFolder") await vscode.commands.executeCommand("vscode.openFolder");
    else if (msg.cmd === "install") await installOrUpdateCompiler();
    else if (msg.cmd === "target") await vscode.commands.executeCommand("avCode.selectTarget");
  });
}

async function checkForUpdatesOnStartup() {
  if (!vscode.workspace.getConfiguration("avCode").get("checkUpdatesOnStartup", true)) return;

  const { best } = await detectBestCompiler();
  const avonRel = await fetchLatestRelease(AVON_REPO);
  if (avonRel && avonRel.tag_name) {
    const latest = parseSemver(avonRel.tag_name);
    if (!best) {
      const pick = await vscode.window.showInformationMessage(
        `No AVON compiler detected. Install AVON ${avonRel.tag_name} from GitHub Releases (SHA-256 verified)?`,
        "Install Now",
        "Later"
      );
      if (pick === "Install Now") await installOrUpdateCompiler();
    } else if (latest && cmpSemver(latest, best.semver) > 0) {
      const pick = await vscode.window.showInformationMessage(
        `AVON ${avonRel.tag_name} is available (currently using ${best.version}).`,
        "Update Compiler",
        "Later"
      );
      if (pick === "Update Compiler") await installOrUpdateCompiler();
    }
  }

  const editorRel = await fetchLatestRelease(AV_CODE_REPO);
  if (editorRel && editorRel.tag_name) {
    const latestEd = parseSemver(editorRel.tag_name);
    const curEd = parseSemver(AV_CODE_VERSION);
    if (latestEd && curEd && cmpSemver(latestEd, curEd) > 0) {
      const pick = await vscode.window.showInformationMessage(
        `AV Code ${editorRel.tag_name} is available (current: ${AV_CODE_VERSION}).`,
        "Open Release"
      );
      if (pick === "Open Release") {
        vscode.env.openExternal(vscode.Uri.parse(editorRel.html_url || `https://github.com/${AV_CODE_REPO}/releases/latest`));
      }
    }
  }
}

async function applyFirstRunDefaults(context) {
  if (context.globalState.get("avCode.defaultsSeeded")) return;
  try {
    const wb = vscode.workspace.getConfiguration("workbench");
    await wb.update("colorTheme", "AVON Dark", vscode.ConfigurationTarget.Global);
    await wb.update("iconTheme", "avon-icons", vscode.ConfigurationTarget.Global);
    await wb.update("secondarySideBar.defaultVisibility", "hidden", vscode.ConfigurationTarget.Global);
    await vscode.workspace.getConfiguration("chat").update("disableAIFeatures", true, vscode.ConfigurationTarget.Global);
    await vscode.workspace.getConfiguration("chat").update("commandCenter.enabled", false, vscode.ConfigurationTarget.Global);
    await vscode.workspace.getConfiguration("telemetry").update("telemetryLevel", "off", vscode.ConfigurationTarget.Global);
    await vscode.workspace.getConfiguration("avon").update("promptForIcons", false, vscode.ConfigurationTarget.Global);
    if (process.platform === "win32") {
      await vscode.workspace.getConfiguration("terminal.integrated.defaultProfile").update("windows", "PowerShell", vscode.ConfigurationTarget.Global);
    }
    await context.globalState.update("avCode.defaultsSeeded", true);
  } catch (_) {
    // Non-fatal if a setting key isn't registered in this Code - OSS version
  }
}

function activate(context) {
  applyFirstRunDefaults(context);
  targetBarItem = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 20);
  targetBarItem.command = "avCode.selectTarget";
  compilerBarItem = vscode.window.createStatusBarItem(vscode.StatusBarAlignment.Left, 21);
  compilerBarItem.command = "avCode.checkCompiler";
  context.subscriptions.push(targetBarItem, compilerBarItem);

  updateTargetStatusBar();
  updateCompilerStatusBar();

  context.subscriptions.push(
    vscode.window.onDidCloseTerminal((t) => {
      if (t === buildTerminal) buildTerminal = null;
    }),
    vscode.workspace.onDidChangeConfiguration((e) => {
      if (e.affectsConfiguration("avCode.target")) updateTargetStatusBar();
      if (e.affectsConfiguration("avon.serverPath")) updateCompilerStatusBar();
    }),
    vscode.commands.registerCommand("avCode.openWelcome", () => openWelcomePanel()),
    vscode.commands.registerCommand("avCode.newProject", () => createNewProject()),
    vscode.commands.registerCommand("avCode.installOrUpdateCompiler", () => installOrUpdateCompiler()),
    vscode.commands.registerCommand("avCode.selectTarget", async () => {
      const pick = await vscode.window.showQuickPick(TARGETS, {
        placeHolder: "Select AVON compilation target"
      });
      if (!pick) return;
      await vscode.workspace.getConfiguration("avCode").update("target", pick.label, vscode.ConfigurationTarget.Global);
      updateTargetStatusBar();
    }),
    vscode.commands.registerCommand("avCode.buildForTarget", async () => {
      const editor = vscode.window.activeTextEditor;
      if (!editor || !editor.document.fileName.toLowerCase().endsWith(".av")) {
        vscode.window.showWarningMessage("Open an .av file to build.");
        return;
      }
      if (editor.document.isDirty) await editor.document.save();
      const file = editor.document.fileName;
      const cwd = path.dirname(file);
      const target = getSelectedTarget();
      const term = getTerminal(cwd);
      term.show(true);
      term.sendText(`av build ${quotePs(path.basename(file))} --target ${target} --release`, true);
    }),
    vscode.commands.registerCommand("avCode.checkCompiler", async () => {
      const { best, all } = await detectBestCompiler();
      if (!best) {
        const pick = await vscode.window.showWarningMessage("No AVON compiler found on PATH.", "Install AVON");
        if (pick === "Install AVON") await installOrUpdateCompiler();
        return;
      }
      const msg = all.length > 1
        ? `Using av ${best.version} (${best.path}). Other copies found: ${all.length - 1}.`
        : `Using av ${best.version} (${best.path}).`;
      const pick = await vscode.window.showInformationMessage(msg, "Update / Reinstall", "Show All");
      if (pick === "Update / Reinstall") {
        await installOrUpdateCompiler();
      } else if (pick === "Show All") {
        const ch = vscode.window.createOutputChannel("AV Code Compiler");
        ch.clear();
        all.forEach((c, i) => ch.appendLine(`${i === 0 ? "[ACTIVE] " : "         "}av ${c.version} -> ${c.path}`));
        ch.show(true);
      }
    })
  );

  const hasFolders = vscode.workspace.workspaceFolders && vscode.workspace.workspaceFolders.length > 0;
  if (!hasFolders && vscode.workspace.getConfiguration("avCode").get("showWelcomeOnStartup", true)) {
    openWelcomePanel();
  }

  checkForUpdatesOnStartup();
}

function deactivate() {}

module.exports = { activate, deactivate };
