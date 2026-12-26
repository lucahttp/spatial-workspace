#!/usr/bin/env node
/**
 * picovr — PICO 4 Ultra Agentic Testing CLI
 * Zero external dependencies (Node 22 ESM).
 */
import { listDevices, ensureReversePorts, pickSerial } from "./lib/adb.mjs";
import { getDeviceHealth, getDeviceInfo, wakeDevice } from "./lib/device.mjs";
import { buildAndInstall, getAppStatus, launchApp, restartApp, stopApp } from "./lib/app.mjs";
import { BridgeClient } from "./lib/bridge-client.mjs";
import { captureScreenshot } from "./lib/capture.mjs";
import { scanCrashes, tailLogs } from "./lib/logs.mjs";
import { samplePerf } from "./lib/perf.mjs";
import { runScenario } from "./lib/runner.mjs";

function parseArgs(argv) {
  const flags = { json: false, serial: "", target: "pico", bridge: "http://127.0.0.1:4130" };
  const pos = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--json") flags.json = true;
    else if (a === "--serial") flags.serial = argv[++i] || "";
    else if (a === "--target") flags.target = argv[++i] || "pico";
    else if (a === "--bridge") flags.bridge = argv[++i] || flags.bridge;
    else if (a === "--out") flags.out = argv[++i] || "";
    else if (a === "--width") flags.width = Number(argv[++i] || 960);
    else if (a === "--height") flags.height = Number(argv[++i] || 540);
    else if (a === "--mode") flags.mode = argv[++i] || "auto";
    else if (a === "--lines") flags.lines = Number(argv[++i] || 120);
    else if (a === "--filter") flags.filter = argv[++i] || "";
    else if (a === "--seconds") flags.seconds = Number(argv[++i] || 5);
    else if (a === "--build-only") flags.buildOnly = true;
    else if (a === "--help" || a === "-h") flags.help = true;
    else pos.push(a);
  }
  return { flags, pos };
}

function printOutput(obj, json) {
  if (json) {
    process.stdout.write(`${JSON.stringify(obj, null, 2)}\n`);
  } else {
    process.stdout.write(`${JSON.stringify(obj, null, 2)}\n`);
  }
}

export const HELP_TEXT = `picovr — PICO 4 Ultra Agentic Testing CLI

Usage:
  node cli.mjs device list|info|health|wake|reverse [--json] [--serial ID]
  node cli.mjs app status|launch|stop|restart|build [--build-only] [--json]
  node cli.mjs capture screenshot [--out path.png] [--width 960] [--height 540] [--mode auto|app|adb]
  node cli.mjs log tail [--lines 120] [--filter REGEX]
  node cli.mjs log crashes [--json]
  node cli.mjs perf sample [--seconds 5] [--json]
  node cli.mjs xr scene|telemetry|clear
  node cli.mjs xr move-window <target> <dx> <dy> <dz>
  node cli.mjs xr close-window <target>
  node cli.mjs xr click-hand <left|right> <action>
  node cli.mjs xr hands
  node cli.mjs xr mesh [status|start|freeze|clear|set_mode|set_lod|save_snapshot|load_snapshot|clear_snapshot|room_capture] [json]
  node cli.mjs scenario run <path.json> [--target pico|desktop] [--json]
`;

async function main() {
  const { flags, pos } = parseArgs(process.argv.slice(2));
  if (flags.help || pos.length === 0) {
    process.stdout.write(HELP_TEXT);
    return;
  }

  const [group, cmd, ...rest] = pos;
  const bridge = new BridgeClient(flags.bridge);
  let result;

  if (group === "device") {
    if (cmd === "list") result = await listDevices();
    else if (cmd === "info") result = await getDeviceInfo(flags.serial);
    else if (cmd === "health") result = await getDeviceHealth(flags.serial, flags.bridge);
    else if (cmd === "wake") result = await wakeDevice(flags.serial);
    else if (cmd === "reverse") {
      const serial = await pickSerial(flags.serial);
      result = await ensureReversePorts(serial);
    } else result = { ok: false, error: `Unknown device command: ${cmd}` };
  } else if (group === "app") {
    if (cmd === "status") result = await getAppStatus(flags.serial, flags.bridge);
    else if (cmd === "launch") result = await launchApp(flags.serial);
    else if (cmd === "stop") result = await stopApp(flags.serial);
    else if (cmd === "restart") result = await restartApp(flags.serial);
    else if (cmd === "build") result = await buildAndInstall({ buildOnly: Boolean(flags.buildOnly), serial: flags.serial });
    else result = { ok: false, error: `Unknown app command: ${cmd}` };
  } else if (group === "capture" && cmd === "screenshot") {
    result = await captureScreenshot({
      serial: flags.serial,
      bridgeUrl: flags.bridge,
      outPath: flags.out || "tools/pico-agentic-tools/out/capture.png",
      width: flags.width || 960,
      height: flags.height || 540,
      mode: flags.mode || "auto",
    });
  } else if (group === "log") {
    if (cmd === "tail") result = await tailLogs(flags.serial, { lines: flags.lines || 120, filter: flags.filter || "" });
    else if (cmd === "crashes") result = await scanCrashes(flags.serial);
    else result = { ok: false, error: `Unknown log command: ${cmd}` };
  } else if (group === "perf" && cmd === "sample") {
    result = await samplePerf({ serial: flags.serial, bridgeUrl: flags.bridge, seconds: flags.seconds || 5 });
  } else if (group === "xr") {
    if (cmd === "scene") result = await bridge.callTool("xr_test_scene_dump", {});
    else if (cmd === "telemetry") result = await bridge.callTool("xr_test_telemetry", {});
    else if (cmd === "clear") result = await bridge.callTool("xr_test_clear_overrides", {});
    else if (cmd === "move-window") {
      const [target, dx, dy, dz] = rest;
      result = await bridge.callTool("xr_test_move_window", {
        target,
        delta: [Number(dx || 0.15), Number(dy || 0.05), Number(dz || 0.0)],
      });
    } else if (cmd === "click-hand") {
      const [hand, action] = rest;
      result = await bridge.callTool("xr_test_click_hand_menu", { hand: hand || "right", action: action || "apps" });
    } else if (cmd === "close-window") {
      const [target, hand] = rest;
      result = await bridge.callTool("xr_test_close_window", { target: target || "", hand: Number(hand ?? 1) });
    } else if (cmd === "hands") {
      result = await bridge.callTool("xr_test_hand_diagnostics", {});
    } else if (cmd === "mesh") {
      const [action, rawJson] = rest;
      let args = { action: action || "status" };
      if (rawJson) {
        try {
          const parsed = JSON.parse(rawJson);
          if (parsed && typeof parsed === "object") args = { ...parsed, ...args };
          else args.value = parsed;
        } catch {
          args.value = rawJson;
        }
      }
      if (["mode", "set_mode", "lod", "set_lod"].includes(args.action) && args.mode === undefined && args.lod === undefined && args.value !== undefined) {
        if (args.action === "mode" || args.action === "set_mode") args.mode = args.value;
        else args.lod = args.value;
        delete args.value;
      }
      result = await bridge.callTool("xr_test_mesh", args, 30000);
    } else if (cmd === "hand") {
      const raw = rest[0] ? JSON.parse(rest[0]) : {};
      result = await bridge.callTool("xr_test_set_hand_pose", raw);
    } else result = { ok: false, error: `Unknown xr command: ${cmd}` };
  } else if (group === "scenario" && cmd === "run") {
    if (!rest[0]) result = { ok: false, error: "Missing scenario JSON path" };
    else result = await runScenario(rest[0], { target: flags.target, bridgeUrl: flags.bridge, serial: flags.serial });
  } else {
    result = { ok: false, error: `Unknown command: ${pos.join(" ")}` };
  }

  printOutput(result, flags.json);
  if (result && result.ok === false) process.exitCode = 1;
}

if (import.meta.url === `file:///${process.argv[1]?.replace(/\\/g, "/")}` || process.argv[1]?.endsWith("cli.mjs")) {
  main().catch((err) => {
    printOutput({ ok: false, error: String(err?.message || err) }, true);
    process.exitCode = 1;
  });
}
