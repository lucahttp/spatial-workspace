import { APP_PACKAGE, adbShell, pickSerial } from "./adb.mjs";
import { BridgeClient } from "./bridge-client.mjs";
import { getXrtRuntimeStats } from "./xrtruntime.mjs";

function summarize(values) {
  const nums = values.filter((v) => typeof v === "number" && Number.isFinite(v)).sort((a, b) => a - b);
  if (nums.length === 0) return { min: null, avg: null, p95: null, max: null, samples: 0 };
  const sum = nums.reduce((a, b) => a + b, 0);
  const p95Idx = Math.min(nums.length - 1, Math.floor(nums.length * 0.95));
  return {
    min: Number(nums[0].toFixed(2)),
    avg: Number((sum / nums.length).toFixed(2)),
    p95: Number(nums[p95Idx].toFixed(2)),
    max: Number(nums[nums.length - 1].toFixed(2)),
    samples: nums.length,
  };
}

const PERF_SCALARS = [
  "fps",
  "process_ms",
  "physics_ms",
  "navigation_ms",
  "objects_in_frame",
  "primitives_in_frame",
  "draw_calls_in_frame",
  "node_count",
  "orphan_node_count",
  "resource_count",
  "video_mem_mb",
  "texture_mem_mb",
  "buffer_mem_mb",
  "static_mem_mb",
  "visible_panels",
  "subviewports_total",
  "subviewports_active",
  "subviewports_always",
  "subviewports_disabled",
  "subviewport_pixels",
  "subviewport_once_pixels",
  "subviewport_always_pixels",
];

export async function samplePerf({ serial = "", bridgeUrl = "http://127.0.0.1:4130", seconds = 5 } = {}) {
  const target = await pickSerial(serial);
  const bridge = new BridgeClient(bridgeUrl);
  const durationMs = Math.max(1000, Math.min(60000, (Number(seconds) || 5) * 1000));
  const deadline = Date.now() + durationMs;
  const appFpsSamples = [];
  const compFpsSamples = [];
  const godotFpsSamples = [];
  const godotPerfSamples = Object.fromEntries(PERF_SCALARS.map((key) => [key, []]));
  let buildId = "";
  let meminfoLine = "";

  while (Date.now() < deadline) {
    const tasks = [];
    if (target) {
      tasks.push(
        getXrtRuntimeStats(target).then((s) => {
          if (typeof s.app_fps === "number") appFpsSamples.push(s.app_fps);
          if (typeof s.compositor_fps === "number") compFpsSamples.push(s.compositor_fps);
        })
      );
    }
    tasks.push(
      bridge.callTool("xr_test_telemetry", {}, 4000).then((t) => {
        if (typeof t?.fps === "number") godotFpsSamples.push(t.fps);
        if (typeof t?.build_id === "string" && t.build_id) buildId = t.build_id;
        const perf = t?.perf;
        if (perf && typeof perf === "object") {
          for (const key of PERF_SCALARS) {
            if (typeof perf[key] === "number" && Number.isFinite(perf[key])) {
              godotPerfSamples[key].push(perf[key]);
            }
          }
        }
      }).catch(() => {})
    );
    await Promise.all(tasks);
    await new Promise((r) => setTimeout(r, 900));
  }

  if (target) {
    const rawMem = await adbShell(target, `dumpsys meminfo ${APP_PACKAGE} | grep -E 'TOTAL PSS:|TOTAL:' | head -n 2`, { timeoutMs: 8000 }).catch(() => "");
    meminfoLine = rawMem.trim();
  }

  const godot = {};
  for (const key of PERF_SCALARS) {
    if (godotPerfSamples[key].length > 0) godot[key] = summarize(godotPerfSamples[key]);
  }

  return {
    ok: true,
    serial: target || null,
    duration_sec: durationMs / 1000,
    build_id: buildId || null,
    xrtruntime_app_fps: summarize(appFpsSamples),
    xrtruntime_compositor_fps: summarize(compFpsSamples),
    godot_fps: summarize(godotFpsSamples),
    godot,
    meminfo: meminfoLine,
  };
}
