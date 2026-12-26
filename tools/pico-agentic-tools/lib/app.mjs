import { spawn } from "node:child_process";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { APP_PACKAGE, adbShell, ensureReversePorts, pickSerial } from "./adb.mjs";
import { BridgeClient } from "./bridge-client.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..", "..", "..");

export async function getAppStatus(serial, bridgeUrl = "http://127.0.0.1:4130") {
  const target = await pickSerial(serial);
  const bridge = new BridgeClient(bridgeUrl);
  const bridgeHealth = await bridge.getHealth().catch((err) => ({ ok: false, error: String(err?.message || err) }));
  if (!target) {
    return { ok: false, adb_connected: false, running: false, pid: null, bridge: bridgeHealth };
  }
  try {
    const pidOut = (await adbShell(target, `pidof ${APP_PACKAGE} || true`, { timeoutMs: 5000 })).trim();
    const pid = pidOut ? Number(pidOut.split(/\s+/)[0]) : null;
    const focusOut = (await adbShell(target, "dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -n 3", { timeoutMs: 5000 })).trim();
    return {
      ok: true,
      adb_connected: true,
      serial: target,
      package: APP_PACKAGE,
      running: Boolean(pid),
      pid,
      focus: focusOut,
      bridge: bridgeHealth,
    };
  } catch (err) {
    return { ok: false, serial: target, error: String(err?.message || err), bridge: bridgeHealth };
  }
}

export async function launchApp(serial) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device" };
  await ensureReversePorts(target);
  const out = await adbShell(target, `monkey -p ${APP_PACKAGE} -c android.intent.category.LAUNCHER 1`, { timeoutMs: 10000 });
  return { ok: true, serial: target, output: out.trim() };
}

export async function stopApp(serial) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device" };
  await adbShell(target, `am force-stop ${APP_PACKAGE}`, { timeoutMs: 8000 });
  return { ok: true, serial: target, stopped: true };
}

export async function restartApp(serial) {
  const stop = await stopApp(serial);
  if (!stop.ok) return stop;
  await new Promise((r) => setTimeout(r, 800));
  return launchApp(serial);
}

export async function buildAndInstall({ buildOnly = false, serial = "" } = {}) {
  const scriptPath = path.join(REPO_ROOT, "godot-spatial-workspace", "build_and_install_pico.ps1");
  const args = ["-ExecutionPolicy", "Bypass", "-File", scriptPath];
  if (buildOnly) args.push("-BuildOnly");
  if (serial) args.push("-Serial", serial);
  return new Promise((resolve) => {
    const child = spawn("powershell", args, { cwd: REPO_ROOT, stdio: ["ignore", "pipe", "pipe"] });
    let stdout = "";
    let stderr = "";
    child.stdout.on("data", (d) => { stdout += d.toString(); });
    child.stderr.on("data", (d) => { stderr += d.toString(); });
    child.on("close", (code) => {
      resolve({ ok: code === 0, exit_code: code, stdout: stdout.slice(-4000), stderr: stderr.slice(-2000) });
    });
  });
}
