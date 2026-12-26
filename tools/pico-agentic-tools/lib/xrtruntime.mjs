import { adbShell } from "./adb.mjs";

/**
 * Parses `dumpsys xrtruntime info_only` and `dumpsys xrtruntime mem` output
 * (works unrooted as uid 2000 on PICO OS 5.15.7 where `dumpsys gfxinfo` always
 * reports 0 frames for OpenXR apps).
 */
export function parseXrtRuntimeInfo(raw) {
  const text = String(raw || "");
  const out = {
    raw_present: text.trim().length > 0 && !/can't find service/i.test(text),
    session_state: "",
    app_fps: null,
    compositor_fps: null,
    eyebuffer: "",
    singlepass: null,
    ffr: null,
    seethrough_enabled: null,
    frame_deadlines: [],
  };
  if (!out.raw_present) return out;

  const grab = (re) => {
    const m = re.exec(text);
    return m ? m[1].trim() : "";
  };

  out.session_state = grab(/session[_\s]?state\s*[:=]\s*([A-Za-z0-9_]+)/i);
  const appFps = grab(/(?:^|\n)\s*(?:app|client)?[_\s]?fps\s*[:=]\s*([0-9]+(?:\.[0-9]+)?)/im);
  if (appFps) out.app_fps = Number(appFps);
  const compFps = grab(/compositor[_\s]?fps\s*[:=]\s*([0-9]+(?:\.[0-9]+)?)/i);
  if (compFps) out.compositor_fps = Number(compFps);
  out.eyebuffer = grab(/eyebuffer\s*[:=]\s*([0-9]+\s*[xX]\s*[0-9]+)/i).replace(/\s+/g, "");
  const sp = grab(/single[_\s]?pass\s*[:=]\s*(true|false|0|1)/i);
  if (sp) out.singlepass = sp === "true" || sp === "1";
  const ffr = grab(/\bffr\b\s*[:=]\s*([A-Za-z0-9_]+)/i);
  if (ffr) out.ffr = ffr;
  const st = grab(/see\s*through(?:Enable)?\s*[:=]\s*(true|false|0|1)/i);
  if (st) out.seethrough_enabled = st === "true" || st === "1";

  const jsonMatch = /\{[\s\S]*?"(?:deadline|frame)"[\s\S]*?\}/i.exec(text);
  if (jsonMatch) {
    try {
      const parsed = JSON.parse(jsonMatch[0]);
      if (parsed && typeof parsed === "object") out.frame_deadlines.push(parsed);
    } catch {
      // ignore partial JSON
    }
  }
  return out;
}

export async function getXrtRuntimeStats(serial) {
  if (!serial) return { ok: false, error: "no_device" };
  try {
    const [infoRaw, memRaw] = await Promise.all([
      adbShell(serial, "dumpsys xrtruntime info_only", { timeoutMs: 8000 }).catch(() => ""),
      adbShell(serial, "dumpsys xrtruntime mem", { timeoutMs: 8000 }).catch(() => ""),
    ]);
    return {
      ok: true,
      ...parseXrtRuntimeInfo(infoRaw),
      mem_lines: memRaw.split(/\r?\n/).map((l) => l.trim()).filter(Boolean).slice(0, 20),
    };
  } catch (err) {
    return { ok: false, error: String(err?.message || err) };
  }
}
