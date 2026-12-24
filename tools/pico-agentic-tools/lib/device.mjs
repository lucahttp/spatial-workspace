import { adbShell, ensureReversePorts, pickSerial } from "./adb.mjs";
import { getXrtRuntimeStats } from "./xrtruntime.mjs";
import { BridgeClient } from "./bridge-client.mjs";

export function parseProxState(sensorServiceText) {
  const text = String(sensorServiceText || "");
  const headerRe = /stk_stk3x1x_prox[^\r\n]*last\s+\d+\s+events[^\r\n]*\r?\n((?:[ \t]+\d+\s+\(ts=[^\r\n]+\r?\n?)+)/i;
  const blockMatch = headerRe.exec(text);
  let valStr = "";
  if (blockMatch) {
    const sampleRe = /\)\s*([0-9]+(?:\.[0-9]+)?)\s*,/g;
    let m;
    while ((m = sampleRe.exec(blockMatch[1])) !== null) {
      valStr = m[1];
    }
  } else {
    const fallback = /stk_stk3x1x_prox[\s\S]{0,600}?\)\s*([0-9]+(?:\.[0-9]+)?)\s*,/i.exec(text);
    if (fallback) valStr = fallback[1];
  }
  if (valStr === "") {
    return { sensor: "stk_stk3x1x_prox", value: null, worn: null, state: "unknown" };
  }
  const value = Number(valStr);
  const worn = Number.isFinite(value) ? value < 2.0 : null;
  return { sensor: "stk_stk3x1x_prox", value, worn, state: worn === true ? "worn" : worn === false ? "off_head" : "unknown" };
}

export async function getDeviceInfo(serial) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device" };
  const cmd = [
    "echo MODEL=$(getprop ro.product.model)",
    "echo PICO_OS=$(getprop ro.build.display.id)",
    "echo ANDROID=$(getprop ro.build.version.release)",
    "echo SDK=$(getprop ro.build.version.sdk)",
    "echo DEBUGGABLE=$(getprop ro.debuggable)",
    "dumpsys battery | grep -E 'level:|temperature:|AC powered:|USB powered:' | head -n 6",
  ].join("; ");
  try {
    const out = await adbShell(target, cmd, { timeoutMs: 8000 });
    const info = { ok: true, serial: target };
    for (const line of out.split(/\r?\n/)) {
      const t = line.trim();
      if (t.startsWith("MODEL=")) info.model = t.slice(6);
      else if (t.startsWith("PICO_OS=")) info.pico_os = t.slice(8);
      else if (t.startsWith("ANDROID=")) info.android_version = t.slice(8);
      else if (t.startsWith("SDK=")) info.sdk = Number(t.slice(4));
      else if (t.startsWith("DEBUGGABLE=")) info.debuggable = t.slice(11) === "1";
      else if (t.startsWith("level:")) info.battery_pct = Number(t.split(":")[1].trim());
      else if (t.startsWith("temperature:")) info.battery_temp_c = Number(t.split(":")[1].trim()) / 10;
      else if (t.startsWith("USB powered:")) info.usb_powered = t.split(":")[1].trim() === "true";
    }
    return info;
  } catch (err) {
    return { ok: false, serial: target, error: String(err?.message || err) };
  }
}

export async function getProxState(serial) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device" };
  try {
    const out = await adbShell(target, "dumpsys sensorservice | grep -A 34 -i 'stk_stk3x1x_prox.*last' | head -n 40", { timeoutMs: 8000 });
    return { ok: true, serial: target, ...parseProxState(out) };
  } catch (err) {
    return { ok: false, serial: target, error: String(err?.message || err) };
  }
}

export async function wakeDevice(serial) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device" };
  try {
    await adbShell(target, "svc power stayon true && input keyevent 224", { timeoutMs: 8000 });
    const prox = await getProxState(target);
    return { ok: true, serial: target, stayon: true, prox };
  } catch (err) {
    return { ok: false, serial: target, error: String(err?.message || err) };
  }
}

export async function getDeviceHealth(serial, bridgeUrl = "http://127.0.0.1:4130") {
  const target = await pickSerial(serial);
  const bridge = new BridgeClient(bridgeUrl);
  const bridgeHealth = await bridge.getHealth().catch((err) => ({ ok: false, error: String(err?.message || err) }));
  if (!target) {
    return {
      ok: false,
      adb_connected: false,
      serial: "",
      bridge: bridgeHealth,
      hint: "No ADB headset connected; use --target desktop to test via Desktop Godot Vulkan.",
    };
  }
  const [info, prox, rev, xrt] = await Promise.all([
    getDeviceInfo(target),
    getProxState(target),
    ensureReversePorts(target),
    getXrtRuntimeStats(target),
  ]);
  return {
    ok: Boolean(info.ok),
    adb_connected: true,
    serial: target,
    info,
    prox,
    reverse: rev,
    xrtruntime: xrt,
    bridge: bridgeHealth,
  };
}
