#!/usr/bin/env node
/**
 * picovr-mcp — Stdio JSON-RPC 2.0 MCP server wrapping PICO 4 Ultra testing tools.
 * Zero external dependencies (Node 22 ESM).
 */
import readline from "node:readline";
import { getDeviceHealth } from "./lib/device.mjs";
import { getAppStatus, launchApp } from "./lib/app.mjs";
import { captureScreenshot } from "./lib/capture.mjs";
import { scanCrashes } from "./lib/logs.mjs";
import { samplePerf } from "./lib/perf.mjs";
import { BridgeClient } from "./lib/bridge-client.mjs";
import { runScenario } from "./lib/runner.mjs";

const BRIDGE_URL = process.env.SPATIAL_BRIDGE_URL || "http://127.0.0.1:4130";

const TOOLS = [
  { name: "pico_device_health", description: "Check PICO 4 Ultra ADB, IR prox, reverse ports, xrtruntime and MCP bridge health.", inputSchema: { type: "object", properties: { serial: { type: "string" } } } },
  { name: "pico_app_status", description: "Get com.spatialworkspace.pico PID, foreground window and bridge connection state.", inputSchema: { type: "object", properties: { serial: { type: "string" } } } },
  { name: "pico_app_launch", description: "Ensure adb reverse ports and launch com.spatialworkspace.pico.", inputSchema: { type: "object", properties: { serial: { type: "string" } } } },
  { name: "pico_capture_screenshot", description: "Capture crisp mono PNG from Godot's in-app SubViewport (fallback: adb screencap + left-eye crop).", inputSchema: { type: "object", properties: { out_path: { type: "string" }, width: { type: "integer" }, height: { type: "integer" }, mode: { type: "string" } } } },
  { name: "pico_log_crashes", description: "Scan PICO logcat for FATAL EXCEPTION, ANR, native crashes and Godot SCRIPT ERRORs.", inputSchema: { type: "object", properties: { serial: { type: "string" } } } },
  { name: "pico_perf_sample", description: "Sample xrtruntime app/compositor FPS, Godot FPS and meminfo over duration.", inputSchema: { type: "object", properties: { seconds: { type: "number" }, serial: { type: "string" } } } },
  { name: "pico_xr_scene_dump", description: "Dump spatial windows, GrabBars, hand menus, Orb and project state.", inputSchema: { type: "object", properties: {} } },
  { name: "pico_xr_telemetry", description: "Read live per-hand aim/tracking/pointer/owner telemetry.", inputSchema: { type: "object", properties: {} } },
  { name: "pico_xr_set_hand_pose", description: "Inject synthetic bare-hand/controller pose for testing.", inputSchema: { type: "object", properties: { hand: { type: "integer" }, aim_origin: { type: "array" }, aim_direction: { type: "array" }, pinch: { type: "boolean" }, grip: { type: "boolean" } } } },
  { name: "pico_xr_move_window", description: "Run deterministic bare-hand pinch-drag test on a window GrabBar.", inputSchema: { type: "object", properties: { target: { type: "string" }, delta: { type: "array" } }, required: ["target"] } },
  { name: "pico_xr_click_hand_menu", description: "Open left/right hand menu and poke an action button.", inputSchema: { type: "object", properties: { hand: { type: "string" }, action: { type: "string" } }, required: ["action"] } },
  { name: "pico_scenario_run", description: "Execute a JSON XR test scenario against pico or desktop target.", inputSchema: { type: "object", properties: { path: { type: "string" }, target: { type: "string" } }, required: ["path"] } },
];

async function callTool(name, args = {}) {
  const bridge = new BridgeClient(BRIDGE_URL);
  switch (name) {
    case "pico_device_health": return getDeviceHealth(args.serial, BRIDGE_URL);
    case "pico_app_status": return getAppStatus(args.serial, BRIDGE_URL);
    case "pico_app_launch": return launchApp(args.serial);
    case "pico_capture_screenshot": return captureScreenshot({ bridgeUrl: BRIDGE_URL, outPath: args.out_path || "tools/pico-agentic-tools/out/mcp-capture.png", width: args.width || 960, height: args.height || 540, mode: args.mode || "auto" });
    case "pico_log_crashes": return scanCrashes(args.serial);
    case "pico_perf_sample": return samplePerf({ serial: args.serial, bridgeUrl: BRIDGE_URL, seconds: args.seconds || 5 });
    case "pico_xr_scene_dump": return bridge.callTool("xr_test_scene_dump", {});
    case "pico_xr_telemetry": return bridge.callTool("xr_test_telemetry", {});
    case "pico_xr_set_hand_pose": return bridge.callTool("xr_test_set_hand_pose", args);
    case "pico_xr_move_window": return bridge.callTool("xr_test_move_window", args);
    case "pico_xr_click_hand_menu": return bridge.callTool("xr_test_click_hand_menu", args);
    case "pico_scenario_run": return runScenario(args.path, { target: args.target || "pico", bridgeUrl: BRIDGE_URL });
    default: return { ok: false, error: `Unknown tool: ${name}` };
  }
}

function send(msg) {
  process.stdout.write(`${JSON.stringify(msg)}\n`);
}

const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on("line", async (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  let req;
  try {
    req = JSON.parse(trimmed);
  } catch {
    return;
  }
  const { id, method, params } = req;
  if (method === "initialize") {
    send({ jsonrpc: "2.0", id, result: { protocolVersion: "2025-03-26", capabilities: { tools: {} }, serverInfo: { name: "pico-agentic-tools", version: "1.0.0" } } });
  } else if (method === "tools/list") {
    send({ jsonrpc: "2.0", id, result: { tools: TOOLS } });
  } else if (method === "tools/call") {
    try {
      const out = await callTool(params?.name, params?.arguments || {});
      send({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify(out, null, 2) }], isError: out?.ok === false } });
    } catch (err) {
      send({ jsonrpc: "2.0", id, result: { content: [{ type: "text", text: JSON.stringify({ ok: false, error: String(err?.message || err) }) }], isError: true } });
    }
  } else if (id !== undefined) {
    send({ jsonrpc: "2.0", id, result: {} });
  }
});
