import assert from "node:assert/strict";
import http from "node:http";
import test from "node:test";
import zlib from "node:zlib";
import { parseDevicesOutput } from "./lib/adb.mjs";
import { BridgeClient } from "./lib/bridge-client.mjs";
import { decodePngRgba, isLikelyBlackFrame } from "./lib/capture.mjs";
import { parseProxState } from "./lib/device.mjs";
import { scanCrashLines } from "./lib/logs.mjs";
import { diffPngBuffers } from "./lib/visual-diff.mjs";
import { parseXrtRuntimeInfo } from "./lib/xrtruntime.mjs";
import { HELP_TEXT } from "./cli.mjs";

function makeTinyPng(width, height, [r, g, b, a]) {
  const crcTable = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    crcTable[n] = c >>> 0;
  }
  const crc32 = (buf) => {
    let c = 0xffffffff;
    for (const byte of buf) c = crcTable[(c ^ byte) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };
  const chunk = (type, data) => {
    const t = Buffer.from(type, "ascii");
    const len = Buffer.alloc(4);
    len.writeUInt32BE(data.length, 0);
    const crc = Buffer.alloc(4);
    crc.writeUInt32BE(crc32(Buffer.concat([t, data])), 0);
    return Buffer.concat([len, t, data, crc]);
  };
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const raw = Buffer.alloc(height * (1 + width * 4));
  for (let y = 0; y < height; y++) {
    const row = y * (1 + width * 4);
    raw[row] = 0;
    for (let x = 0; x < width; x++) {
      const o = row + 1 + x * 4;
      raw[o] = r;
      raw[o + 1] = g;
      raw[o + 2] = b;
      raw[o + 3] = a;
    }
  }
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  return Buffer.concat([sig, chunk("IHDR", ihdr), chunk("IDAT", zlib.deflateSync(raw)), chunk("IEND", Buffer.alloc(0))]);
}

test("parseDevicesOutput parses PICO 4 Ultra entry", () => {
  const res = parseDevicesOutput("List of devices attached\nPA92Y0QGL7030038G\tdevice product:phoenix model:PICO_4_Ultra device:A9210\n");
  assert.equal(res.devices.length, 1);
  assert.equal(res.devices[0].serial, "PA92Y0QGL7030038G");
  assert.equal(res.devices[0].model, "PICO_4_Ultra");
});

test("parseXrtRuntimeInfo parses PICO OS 5.15.7 xrtruntime output", () => {
  const parsed = parseXrtRuntimeInfo("session_state: FOCUSED\ncompositor_fps: 90.0\napp_fps: 72.5\neyebuffer: 2160x2160\nsinglepass: true\nffr: medium\nseethroughEnable: true\n");
  assert.equal(parsed.raw_present, true);
  assert.equal(parsed.session_state, "FOCUSED");
  assert.equal(parsed.compositor_fps, 90);
  assert.equal(parsed.app_fps, 72.5);
  assert.equal(parsed.eyebuffer, "2160x2160");
  assert.equal(parsed.singlepass, true);
  assert.equal(parsed.seethrough_enabled, true);
});

test("parseProxState detects worn vs off-head", () => {
  const sample = "stk_stk3x1x_prox Proximity Sensor Wakeup: last 2 events\n\t 1 (ts=10475.507, wall=21:40:09.809) 0.00, 0.00, 0.00,\n\t 2 (ts=10724.507, wall=21:44:18.880) 5.00, 0.00, 0.00,\n";
  const off = parseProxState(sample);
  assert.equal(off.value, 5);
  assert.equal(off.state, "off_head");
  const worn = parseProxState("stk_stk3x1x_prox Proximity Sensor Wakeup: last 1 events\n\t 1 (ts=10475.507, wall=21:40:09.809) 0.00, 0.00, 0.00,\n");
  assert.equal(worn.value, 0);
  assert.equal(worn.state, "worn");
});

test("scanCrashLines classifies fatal and script errors", () => {
  const res = scanCrashLines("I/godot: OK\nE/godot: SCRIPT ERROR: bad call\nE/AndroidRuntime: FATAL EXCEPTION: main\n");
  assert.equal(res.fatal_count, 1);
  assert.equal(res.script_error_count, 1);
  assert.equal(res.crash_count, 2);
});

test("PNG decode, black-frame detection and visual diff work offline", () => {
  const black = makeTinyPng(4, 4, [0, 0, 0, 255]);
  const accent = makeTinyPng(4, 4, [255, 48, 72, 255]);
  assert.equal(decodePngRgba(accent).width, 4);
  assert.equal(isLikelyBlackFrame(black).black, true);
  assert.equal(isLikelyBlackFrame(accent).black, false);
  const diffSame = diffPngBuffers(accent, accent);
  assert.equal(diffSame.mae, 0);
  assert.equal(diffSame.changed_pct, 0);
  const diffOther = diffPngBuffers(black, accent);
  assert.equal(diffOther.ok, true);
  assert.equal(diffOther.changed_pct, 100);
});

test("BridgeClient calls mock /health and /mcp tools/call", async () => {
  const server = http.createServer((req, res) => {
    if (req.url === "/health") {
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({ ok: true, godot_connected: true }));
      return;
    }
    let body = "";
    req.on("data", (d) => { body += d; });
    req.on("end", () => {
      const rpc = JSON.parse(body);
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(JSON.stringify({
        jsonrpc: "2.0",
        id: rpc.id,
        result: { structuredContent: { ok: true, tool: rpc.params.name, fps: 72 } },
      }));
    });
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  try {
    const port = server.address().port;
    const client = new BridgeClient(`http://127.0.0.1:${port}`);
    const h = await client.getHealth();
    assert.equal(h.ok, true);
    const t = await client.callTool("xr_test_telemetry", {});
    assert.equal(t.fps, 72);
  } finally {
    await new Promise((r) => server.close(r));
  }
});

test("CLI help exposes all command groups", () => {
  assert.match(HELP_TEXT, /device list/);
  assert.match(HELP_TEXT, /capture screenshot/);
  assert.match(HELP_TEXT, /scenario run/);
});
