import { spawn } from "node:child_process";
import fsp from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { BridgeClient } from "./bridge-client.mjs";
import { captureScreenshot } from "./capture.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..", "..", "..");
const GODOT_BIN = process.env.GODOT_BIN || "D:\\tools\\godot\\Godot_v4.7.2-stable_win64_console.exe";

async function waitForGodotConnected(bridge, timeoutMs = 25000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const h = await bridge.getHealth(2000);
      if (h.ok && (h.godot_connected === true || h.godot?.connected === true)) {
        return true;
      }
    } catch {
      // ignore until ready
    }
    await new Promise((r) => setTimeout(r, 500));
  }
  return false;
}

export async function runScenario(scenarioPath, { target = "pico", bridgeUrl = "http://127.0.0.1:4130", serial = "", outDir = "" } = {}) {
  const scenario = JSON.parse(await fsp.readFile(scenarioPath, "utf8"));
  const bridge = new BridgeClient(bridgeUrl);
  let spawnedBridge = null;
  let spawnedGodot = null;
  const results = [];
  const artifactsDir = outDir || path.join(REPO_ROOT, "tools", "pico-agentic-tools", "out");
  await fsp.mkdir(artifactsDir, { recursive: true });
  const godotLogLines = [];
  const pushGodotLog = (chunk) => {
    for (const line of String(chunk || "").split(/\r?\n/)) {
      const t = line.trimEnd();
      if (t) {
        godotLogLines.push(t);
        if (godotLogLines.length > 25) godotLogLines.shift();
      }
    }
  };

  try {
    let bridgeAlive = false;
    try {
      const h = await bridge.getHealth(1500);
      bridgeAlive = Boolean(h.ok);
    } catch {
      bridgeAlive = false;
    }
    if (!bridgeAlive) {
      // The host bridge is also required for PICO: the device reaches it over
      // `adb reverse tcp:4130 tcp:4130` (ws://127.0.0.1:4130/ws/godot).
      const serverScript = path.join(REPO_ROOT, "tools", "spatial-mcp-bridge", "server.mjs");
      spawnedBridge = spawn(process.execPath, [serverScript], { cwd: REPO_ROOT, stdio: ["ignore", "pipe", "pipe"] });
      const deadline = Date.now() + 6000;
      while (Date.now() < deadline) {
        try {
          const h = await bridge.getHealth(1000);
          if (h.ok) break;
        } catch {
          // retry shortly
        }
        await new Promise((r) => setTimeout(r, 250));
      }
    }
    if (target === "pico") {
      const { ensureReversePorts, pickSerial } = await import("./adb.mjs");
      const targetSerial = await pickSerial(serial || "");
      if (targetSerial) await ensureReversePorts(targetSerial).catch(() => {});
    }

    if (target === "desktop") {
      const health = await bridge.getHealth(2000).catch(() => ({}));
      const alreadyConnected = Boolean(health.godot_connected || health.godot?.connected);
      if (!alreadyConnected) {
        const projectDir = path.join(REPO_ROOT, "godot-spatial-workspace");
        spawnedGodot = spawn(GODOT_BIN, ["--path", projectDir, "--xr-mode", "off"], {
          cwd: REPO_ROOT,
          stdio: ["ignore", "pipe", "pipe"],
          env: { ...process.env, SPATIAL_ENABLE_XR_TEST_HARNESS: "1" },
        });
        spawnedGodot.stdout.on("data", pushGodotLog);
        spawnedGodot.stderr.on("data", pushGodotLog);
      }
      const connected = await waitForGodotConnected(bridge, 30000);
      if (!connected) {
        return { ok: false, error: "desktop_godot_did_not_connect", results };
      }
    } else {
      const connected = await waitForGodotConnected(bridge, 20000);
      if (!connected) {
        return { ok: false, error: "pico_godot_not_connected", hint: "Ensure the debug APK is running with the visor worn, bridge started, and adb reverse tcp:4130 tcp:4130 active.", results };
      }
    }

    for (const step of scenario.steps || []) {
      const start = Date.now();
      let res = { ok: false, error: "unknown_step" };
      if (step.tool === "xr_test_capture" || step.action === "capture") {
        const fileName = step.out || `${scenario.name || "scenario"}-${results.length + 1}.png`;
        res = await captureScreenshot({
          serial,
          bridgeUrl,
          outPath: path.join(artifactsDir, fileName),
          width: step.args?.width || 960,
          height: step.args?.height || 540,
          mode: "app",
          pos: step.args?.pos || null,
          lookAt: step.args?.look_at || null,
        });
      } else if (step.tool) {
        res = await bridge.callTool(step.tool, step.args || {}, step.timeout_ms || 20000);
      } else if (step.wait_ms) {
        await new Promise((r) => setTimeout(r, Number(step.wait_ms)));
        res = { ok: true, waited_ms: Number(step.wait_ms) };
      }

      const pass = step.expect_ok === false ? res?.ok === false : res?.ok !== false;
      let expectation_pass = true;
      let expectation_errors = [];
      if (pass && step.expect && typeof step.expect === "object" && res && typeof res === "object") {
        const getPath = (obj, p) => String(p).split(".").reduce((acc, k) => (acc == null ? undefined : acc[k]), obj);
        for (const [field, expected] of Object.entries(step.expect)) {
          const actual = getPath(res, field);
          if (expected !== null && typeof expected === "object" && !Array.isArray(expected)) {
            if ("min" in expected && !(typeof actual === "number" && actual >= expected.min)) {
              expectation_pass = false;
              expectation_errors.push(`${field} >= ${expected.min} (got ${JSON.stringify(actual)})`);
            }
            if ("max" in expected && !(typeof actual === "number" && actual <= expected.max)) {
              expectation_pass = false;
              expectation_errors.push(`${field} <= ${expected.max} (got ${JSON.stringify(actual)})`);
            }
            if ("oneOf" in expected && !(Array.isArray(expected.oneOf) && expected.oneOf.includes(actual))) {
              expectation_pass = false;
              expectation_errors.push(`${field} in ${JSON.stringify(expected.oneOf)} (got ${JSON.stringify(actual)})`);
            }
          } else if (actual !== expected) {
            expectation_pass = false;
            expectation_errors.push(`${field} == ${JSON.stringify(expected)} (got ${JSON.stringify(actual)})`);
          }
        }
      }
      const expectedOk = pass && expectation_pass;
      results.push({
        step: step.name || step.tool || "wait",
        pass: expectedOk,
        ms: Date.now() - start,
        result: expectation_errors.length ? { ...res, expectation_errors: expectation_errors } : res,
      });
      if (!expectedOk && step.stop_on_fail !== false) break;
    }

    const passed = results.filter((r) => r.pass).length;
    const summary = {
      ok: passed === results.length,
      scenario: scenario.name || path.basename(scenarioPath),
      target,
      passed,
      total: results.length,
      results,
    };
    if (!summary.ok && godotLogLines.length > 0) summary.godot_log_tail = godotLogLines;
    return summary;
  } finally {
    if (spawnedGodot) spawnedGodot.kill();
    if (spawnedBridge) spawnedBridge.kill();
  }
}
