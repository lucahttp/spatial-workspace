import { adbShell, pickSerial } from "./adb.mjs";

const CRASH_PATTERNS = [
  { kind: "fatal_exception", re: /FATAL EXCEPTION/i },
  { kind: "anr", re: /ANR in\s+com\.spatialworkspace/i },
  { kind: "godot_script_error", re: /SCRIPT ERROR|Parse Error:/i },
  { kind: "godot_error", re: /E\/godot|ERROR:.*res:\/\//i },
  { kind: "native_crash", re: /SIGSEGV|SIGABRT|Fatal signal/i },
];

export function scanCrashLines(text) {
  const hits = [];
  for (const rawLine of String(text || "").split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line) continue;
    for (const pat of CRASH_PATTERNS) {
      if (pat.re.test(line)) {
        hits.push({ kind: pat.kind, line: line.slice(0, 400) });
        break;
      }
    }
  }
  return {
    crash_count: hits.length,
    fatal_count: hits.filter((h) => h.kind === "fatal_exception" || h.kind === "native_crash" || h.kind === "anr").length,
    script_error_count: hits.filter((h) => h.kind === "godot_script_error").length,
    hits: hits.slice(0, 80),
  };
}

export async function tailLogs(serial, { lines = 120, filter = "" } = {}) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device", lines: [] };
  const n = Math.max(10, Math.min(2000, Number(lines) || 120));
  const raw = await adbShell(target, `logcat -d -t ${n}`, { timeoutMs: 10000 });
  let list = raw.split(/\r?\n/).map((l) => l.trimEnd()).filter(Boolean);
  if (filter) {
    const re = new RegExp(filter, "i");
    list = list.filter((l) => re.test(l));
  }
  return { ok: true, serial: target, count: list.length, lines: list };
}

export async function scanCrashes(serial) {
  const target = await pickSerial(serial);
  if (!target) return { ok: false, error: "no_device" };
  const raw = await adbShell(target, "logcat -d -t 1500", { timeoutMs: 12000 });
  const parsed = scanCrashLines(raw);
  return { ok: parsed.fatal_count === 0 && parsed.script_error_count === 0, serial: target, ...parsed };
}
