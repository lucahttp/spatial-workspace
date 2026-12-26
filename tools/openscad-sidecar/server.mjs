import http from "node:http";
import crypto from "node:crypto";
import { execFile } from "node:child_process";
import { readFile, writeFile, unlink } from "node:fs/promises";
import os from "node:os";
import path from "node:path";

function execFileAsync(cmd, args, opts) {
  return new Promise((resolve, reject) => {
    const child = execFile(cmd, args, opts, (err, stdout, stderr) => {
      if (err) reject(err);
      else resolve({ stdout, stderr });
    });
  });
}

function isLoopbackHost(host) {
  const value = String(host || "").trim().toLowerCase().replace(/^\[|\]$/g, "");
  if (value === "localhost" || value === "::1" || value === "::ffff:127.0.0.1") return true;
  return /^127(?:\.\d{1,3}){3}$/.test(value);
}

function tokenMatches(candidate, expected) {
  if (!candidate || !expected) return false;
  const a = Buffer.from(String(candidate));
  const b = Buffer.from(String(expected));
  if (a.length !== b.length) return false;
  return crypto.timingSafeEqual(a, b);
}

const PORT = Number(process.env.OPENSCAD_PORT || 4120);
const HOST = String(process.env.OPENSCAD_HOST || "127.0.0.1").trim() || "127.0.0.1";
const LAN_TOKEN = String(
  process.env.SPATIAL_LAN_TOKEN || process.env.OPENSCAD_LAN_TOKEN || ""
).trim();
const ALLOW_UNAUTH_LAN =
  process.env.OPENSCAD_ALLOW_UNAUTH_LAN === "1" ||
  process.env.OPENSCAD_ALLOW_UNAUTH_LAN === "true";
const COMPILE_TIMEOUT_MS = 15000;

let wasmFactory = null;
let backendInfo = "pending";

async function initWasm() {
  try {
    const module = await import("@lofcz/openscad-wasm");
    const OpenSCAD = module.default || module;
    
    if (typeof OpenSCAD === "function") {
      wasmFactory = OpenSCAD;
      backendInfo = "openscad-wasm-manifold";
      console.log("[openscad-sidecar] Using WASM backend:", backendInfo);
      return true;
    } else if (OpenSCAD && typeof OpenSCAD.initialize === "function") {
      const instance = await OpenSCAD.initialize({ noInitialRun: true });
      wasmFactory = instance;
      backendInfo = "openscad-wasm-instance";
      console.log("[openscad-sidecar] Using WASM backend:", backendInfo);
      return true;
    }
    return false;
  } catch (e) {
    console.log("[openscad-sidecar] WASM backend not available, checking system OpenSCAD...", e.message);
    return false;
  }
}

async function compileWithWasm(scadText) {
  if (!wasmFactory) {
    throw new Error("WASM not initialized");
  }
  
  const start = performance.now();
  let stlData = null;
  
  try {
    if (typeof wasmFactory === "function") {
      const scad = wasmFactory({ noInitialRun: true });
      scad.FS.writeFile("/input.scad", scadText);
      scad.callMain(["--backend=manifold", "--export-format=binstl", "-o", "/output.stl", "/input.scad"]);
      stlData = scad.FS.readFile("/output.stl");
    } else if (wasmFactory.FS) {
      wasmFactory.FS.writeFile("/input.scad", scadText);
      wasmFactory.callMain(["--backend=manifold", "--export-format=binstl", "-o", "/output.stl", "/input.scad"]);
      stlData = wasmFactory.FS.readFile("/output.stl");
    }
  } catch (e) {
    throw new Error("WASM compilation failed: " + e.message);
  }
  
  if (!stlData || stlData.length === 0) {
    throw new Error("WASM produced empty output");
  }
  
  const elapsed = Math.round(performance.now() - start);
  return { stl: Buffer.from(stlData), ms: elapsed, backend: backendInfo };
}

async function compileWithCli(scadText) {
  const start = performance.now();
  const tmpDir = os.tmpdir();
  const inputPath = path.join(tmpDir, `openscad_input_${Date.now()}_${Math.random().toString(36).slice(2)}.scad`);
  const outputPath = path.join(tmpDir, `openscad_output_${Date.now()}_${Math.random().toString(36).slice(2)}.stl`);
  
  try {
    await writeFile(inputPath, scadText, "utf-8");
    
    const args = [
      "--backend=manifold",
      "--export-format=binstl",
      "-o", outputPath,
      inputPath
    ];
    
    await execFileAsync("openscad", args, {
      timeout: COMPILE_TIMEOUT_MS,
      maxBuffer: 10 * 1024 * 1024
    });
    
    const stlData = await readFile(outputPath);
    
    if (stlData.length === 0) {
      throw new Error("CLI produced empty output");
    }
    
    const elapsed = Math.round(performance.now() - start);
    return { stl: stlData, ms: elapsed, backend: "system-openscad-manifold" };
  } finally {
    try { await unlink(inputPath); } catch {}
    try { await unlink(outputPath); } catch {}
  }
}

function setCorsHeaders(res) {
  res.setHeader("Access-Control-Allow-Origin", "*");
  res.setHeader("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
  res.setHeader("Access-Control-Allow-Headers", "Content-Type, Accept, Authorization, X-OpenSCAD-Token");
  res.setHeader("Access-Control-Max-Age", "86400");
}

function sendJson(res, statusCode, data) {
  const json = JSON.stringify(data);
  res.setHeader("Content-Type", "application/json");
  res.setHeader("Content-Length", Buffer.byteLength(json));
  res.statusCode = statusCode;
  res.end(json);
}

function sendStl(res, result) {
  res.setHeader("Content-Type", "application/sla");
  res.setHeader("Content-Length", result.stl.length);
  res.setHeader("X-Compile-Ms", String(result.ms));
  res.setHeader("X-Backend", result.backend);
  res.statusCode = 200;
  res.end(result.stl);
}

async function handleRequest(req, res) {
  setCorsHeaders(res);
  
  const method = req.method || "GET";
  const url = req.url || "/";
  
  if (method === "OPTIONS") {
    res.statusCode = 204;
    res.end();
    return;
  }
  
  if (method === "GET" && url === "/health") {
    sendJson(res, 200, {
      ok: true,
      backend: backendInfo,
      port: PORT,
      host: HOST,
      auth_required: Boolean(LAN_TOKEN)
    });
    return;
  }
  
  if (method === "POST" && url === "/compile") {
    if (LAN_TOKEN) {
      const authHeader = String(req.headers.authorization || "");
      const match = /^Bearer\s+(.+)$/i.exec(authHeader.trim());
      const bearer = match ? match[1].trim() : "";
      const alt = String(req.headers["x-openscad-token"] || "").trim();
      if (!tokenMatches(bearer, LAN_TOKEN) && !tokenMatches(alt, LAN_TOKEN)) {
        sendJson(res, 401, { error: "Unauthorized: Bearer token required" });
        return;
      }
    }
    const chunks = [];
    let totalSize = 0;
    const maxSize = 512 * 1024;
    
    req.on("data", (chunk) => {
      totalSize += chunk.length;
      if (totalSize > maxSize) {
        req.destroy();
        sendJson(res, 413, { error: "Payload too large (max 512 KB)" });
        return;
      }
      chunks.push(chunk);
    });
    
    req.on("error", (e) => {
      if (!res.writableEnded) {
        sendJson(res, 500, { error: "Request error: " + e.message });
      }
    });
    
    req.on("end", async () => {
      if (res.writableEnded) return;
      
      try {
        const body = Buffer.concat(chunks).toString("utf-8");
        let scadText = body;
        
        if (body.trimStart().startsWith("{")) {
          try {
            const parsed = JSON.parse(body);
            scadText = String(parsed.scad || parsed.code || "");
          } catch {
            scadText = body;
          }
        }
        
        if (!scadText || scadText.trim().length === 0) {
          sendJson(res, 400, { error: "Empty SCAD input" });
          return;
        }
        
        let result = null;
        
        if (wasmFactory) {
          try {
            result = await compileWithWasm(scadText);
          } catch (e) {
            console.log("[openscad-sidecar] WASM compile failed, trying CLI:", e.message);
          }
        }
        
        if (!result) {
          try {
            result = await compileWithCli(scadText);
          } catch (e) {
            sendJson(res, 500, { 
              error: "Compilation failed", 
              detail: e.message 
            });
            return;
          }
        }
        
        sendStl(res, result);
      } catch (e) {
        sendJson(res, 500, { error: "Server error: " + e.message });
      }
    });
    
    return;
  }
  
  sendJson(res, 404, { error: "Not found", path: url });
}

async function main() {
  if (!isLoopbackHost(HOST) && !LAN_TOKEN && !ALLOW_UNAUTH_LAN) {
    console.error(
      `[openscad-sidecar] Refusing to bind non-loopback host "${HOST}" without authentication. ` +
        "Set SPATIAL_LAN_TOKEN or OPENSCAD_ALLOW_UNAUTH_LAN=1."
    );
    process.exit(1);
  }
  const wasmOk = await initWasm();
  
  if (!wasmOk) {
    try {
      await execFileAsync("openscad", ["--version"], { timeout: 5000 });
      backendInfo = "system-openscad";
      console.log("[openscad-sidecar] Using system OpenSCAD CLI");
    } catch (e) {
      console.warn("[openscad-sidecar] Warning: Neither openscad-wasm nor system openscad found");
      console.warn("[openscad-sidecar] Install one: npm install or apt install openscad");
      backendInfo = "none-available";
    }
  }
  
  const server = http.createServer(handleRequest);
  
  server.listen(PORT, HOST, () => {
    console.log(`[openscad-sidecar] Listening on http://${HOST === "0.0.0.0" ? "127.0.0.1" : HOST}:${PORT}`);
    console.log(`[openscad-sidecar] Backend: ${backendInfo}`);
    console.log(`[openscad-sidecar] Auth: ${LAN_TOKEN ? "Bearer token required (SPATIAL_LAN_TOKEN)" : "disabled (loopback only)"}`);
    console.log(`[openscad-sidecar] Health: http://${HOST === "0.0.0.0" ? "127.0.0.1" : HOST}:${PORT}/health`);
    console.log(`[openscad-sidecar] Compile: POST http://${HOST === "0.0.0.0" ? "127.0.0.1" : HOST}:${PORT}/compile`);
  });
  
  server.on("error", (e) => {
    if (e.code === "EADDRINUSE") {
      console.error(`[openscad-sidecar] Port ${PORT} already in use. Set OPENSCAD_PORT env to change.`);
    }
    throw e;
  });
}

main().catch((e) => {
  console.error("[openscad-sidecar] Fatal:", e);
  process.exit(1);
});
