import { execFile } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

export const DEFAULT_REVERSE_PORTS = [4096, 4130, 4120, 8178, 8765];
export const APP_PACKAGE = "com.spatialworkspace.pico";

export function resolveAdbPath() {
  const candidates = [
    process.env.ADB_PATH,
    process.env.ANDROID_HOME ? path.join(process.env.ANDROID_HOME, "platform-tools", "adb.exe") : null,
    process.env.ANDROID_SDK_ROOT ? path.join(process.env.ANDROID_SDK_ROOT, "platform-tools", "adb.exe") : null,
    "C:\\Users\\lucas\\AppData\\Local\\Android\\Sdk\\platform-tools\\adb.exe",
    "adb",
  ].filter(Boolean);

  for (const cand of candidates) {
    if (cand === "adb") return cand;
    try {
      if (fs.existsSync(cand)) return cand;
    } catch {
      // ignore
    }
  }
  return "adb";
}

export async function runAdb(args, { serial = "", timeoutMs = 15000, encoding = "utf8", maxBuffer = 32 * 1024 * 1024 } = {}) {
  const adb = resolveAdbPath();
  const finalArgs = serial ? ["-s", serial, ...args] : [...args];
  const { stdout, stderr } = await execFileAsync(adb, finalArgs, { timeout: timeoutMs, encoding, maxBuffer });
  return { stdout, stderr };
}

export async function adbShell(serial, cmd, opts = {}) {
  const { stdout } = await runAdb(["shell", cmd], { serial, ...opts });
  return String(stdout ?? "");
}

export async function listDevices() {
  try {
    const { stdout } = await runAdb(["devices", "-l"], { timeoutMs: 10000 });
    return parseDevicesOutput(String(stdout ?? ""));
  } catch (err) {
    return { devices: [], error: String(err?.message || err) };
  }
}

export function parseDevicesOutput(text) {
  const devices = [];
  for (const rawLine of String(text || "").split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("List of devices") || line.startsWith("*")) continue;
    const parts = line.split(/\s+/);
    if (parts.length < 2) continue;
    const [serial, state, ...rest] = parts;
    const meta = {};
    for (const token of rest) {
      const idx = token.indexOf(":");
      if (idx > 0) meta[token.slice(0, idx)] = token.slice(idx + 1);
    }
    devices.push({ serial, state, model: meta.model || "", device: meta.device || "", product: meta.product || "" });
  }
  return { devices };
}

export async function pickSerial(preferredSerial = "") {
  if (preferredSerial) return preferredSerial;
  const { devices } = await listDevices();
  const online = devices.filter((d) => d.state === "device");
  if (online.length === 0) return "";
  const pico = online.find((d) => /pico|phoenix|a92/i.test(`${d.model} ${d.product} ${d.serial}`));
  return (pico || online[0]).serial;
}

export async function ensureReversePorts(serial, ports = DEFAULT_REVERSE_PORTS) {
  if (!serial) return { ok: false, error: "no_device", applied: [] };
  const applied = [];
  const errors = [];
  for (const port of ports) {
    try {
      await runAdb(["reverse", `tcp:${port}`, `tcp:${port}`], { serial, timeoutMs: 5000 });
      applied.push(port);
    } catch (err) {
      errors.push({ port, error: String(err?.message || err) });
    }
  }
  return { ok: errors.length === 0, serial, applied, errors };
}
