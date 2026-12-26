import { execFile } from "node:child_process";
import fsp from "node:fs/promises";
import path from "node:path";
import { promisify } from "node:util";
import zlib from "node:zlib";
import { pickSerial, resolveAdbPath } from "./adb.mjs";
import { BridgeClient } from "./bridge-client.mjs";

const execFileAsync = promisify(execFile);

/**
 * Decodes an 8-bit RGB/RGBA non-interlaced PNG buffer into raw RGBA pixels.
 * Pure Node (zero external dependencies) for visual diff & black-frame checks.
 */
export function decodePngRgba(buffer) {
  if (!Buffer.isBuffer(buffer) || buffer.length < 33) {
    throw new Error("Invalid PNG buffer");
  }
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  if (!buffer.subarray(0, 8).equals(sig)) {
    throw new Error("Buffer is not a valid PNG (bad signature)");
  }
  let offset = 8;
  let width = 0;
  let height = 0;
  let bitDepth = 0;
  let colorType = 0;
  const idatChunks = [];
  while (offset + 8 <= buffer.length) {
    const len = buffer.readUInt32BE(offset);
    const type = buffer.subarray(offset + 4, offset + 8).toString("ascii");
    const dataStart = offset + 8;
    const dataEnd = dataStart + len;
    if (dataEnd + 4 > buffer.length) break;
    const data = buffer.subarray(dataStart, dataEnd);
    if (type === "IHDR") {
      width = data.readUInt32BE(0);
      height = data.readUInt32BE(4);
      bitDepth = data[8];
      colorType = data[9];
    } else if (type === "IDAT") {
      idatChunks.push(data);
    } else if (type === "IEND") {
      break;
    }
    offset = dataEnd + 4;
  }
  if (!width || !height || bitDepth !== 8 || (colorType !== 6 && colorType !== 2)) {
    throw new Error(`Unsupported PNG format (w=${width} h=${height} depth=${bitDepth} type=${colorType})`);
  }
  const bpp = colorType === 6 ? 4 : 3;
  const stride = width * bpp;
  const inflated = zlib.inflateSync(Buffer.concat(idatChunks));
  const raw = Buffer.alloc(height * stride);
  const paeth = (a, b, c) => {
    const p = a + b - c;
    const pa = Math.abs(p - a);
    const pb = Math.abs(p - b);
    const pc = Math.abs(p - c);
    if (pa <= pb && pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
  };
  let inPos = 0;
  for (let y = 0; y < height; y++) {
    const filter = inflated[inPos++];
    const rowStart = y * stride;
    for (let x = 0; x < stride; x++) {
      const val = inflated[inPos++];
      const a = x >= bpp ? raw[rowStart + x - bpp] : 0;
      const b = y > 0 ? raw[rowStart - stride + x] : 0;
      const c = y > 0 && x >= bpp ? raw[rowStart - stride + x - bpp] : 0;
      let out = val;
      if (filter === 1) out = (val + a) & 255;
      else if (filter === 2) out = (val + b) & 255;
      else if (filter === 3) out = (val + ((a + b) >> 1)) & 255;
      else if (filter === 4) out = (val + paeth(a, b, c)) & 255;
      raw[rowStart + x] = out;
    }
  }
  if (colorType === 6) return { width, height, rgba: raw };
  const rgba = Buffer.alloc(width * height * 4);
  for (let i = 0, j = 0; i < raw.length; i += 3, j += 4) {
    rgba[j] = raw[i];
    rgba[j + 1] = raw[i + 1];
    rgba[j + 2] = raw[i + 2];
    rgba[j + 3] = 255;
  }
  return { width, height, rgba };
}

export function isLikelyBlackFrame(pngBuffer, luminanceThreshold = 2.0) {
  try {
    const { width, height, rgba } = decodePngRgba(pngBuffer);
    const step = Math.max(1, Math.floor((width * height) / 4096));
    let sum = 0;
    let count = 0;
    for (let i = 0; i < width * height; i += step) {
      const o = i * 4;
      sum += 0.2126 * rgba[o] + 0.7152 * rgba[o + 1] + 0.0722 * rgba[o + 2];
      count++;
    }
    const mean = count ? sum / count : 0;
    return { black: mean < luminanceThreshold, mean_luminance: Number(mean.toFixed(2)) };
  } catch (err) {
    return { black: false, mean_luminance: null, error: String(err?.message || err) };
  }
}

export async function captureScreenshot({
  serial = "",
  bridgeUrl = "http://127.0.0.1:4130",
  outPath = "",
  width = 960,
  height = 540,
  mode = "auto",
  cropLeftEye = true,
  pos = null,
  lookAt = null,
} = {}) {
  let pngBuffer = null;
  let source = "";
  let meta = {};

  if (mode === "auto" || mode === "app") {
    try {
      const bridge = new BridgeClient(bridgeUrl);
      const args = { width, height };
      if (pos) args.pos = pos;
      if (lookAt) args.look_at = lookAt;
      const cap = await bridge.callTool("xr_test_capture", args, 25000);
      if (cap?.ok && cap.artifact_path) {
        pngBuffer = await bridge.downloadArtifact(cap.artifact_path);
        source = "godot_subviewport";
        meta = { artifact_url: cap.artifact_url, width: cap.width, height: cap.height };
      } else if (cap?.ok && cap.png_base64) {
        pngBuffer = Buffer.from(cap.png_base64, "base64");
        source = "godot_subviewport";
        meta = { width: cap.width, height: cap.height };
      } else if (mode === "app") {
        return { ok: false, error: cap?.error || "app_capture_failed", detail: cap };
      }
    } catch (err) {
      if (mode === "app") return { ok: false, error: String(err?.message || err) };
    }
  }

  if (!pngBuffer && (mode === "auto" || mode === "adb")) {
    const target = await pickSerial(serial);
    if (!target) return { ok: false, error: "no_device_and_bridge_unavailable" };
    const adb = resolveAdbPath();
    const { stdout } = await execFileAsync(adb, ["-s", target, "exec-out", "screencap", "-p"], {
      encoding: "buffer",
      maxBuffer: 64 * 1024 * 1024,
      timeout: 15000,
    });
    pngBuffer = Buffer.from(stdout);
    source = "adb_screencap";
    if (cropLeftEye && outPath) {
      try {
        const tmpIn = `${outPath}.stereo.png`;
        await fsp.mkdir(path.dirname(outPath), { recursive: true });
        await fsp.writeFile(tmpIn, pngBuffer);
        await execFileAsync("ffmpeg", ["-y", "-i", tmpIn, "-vf", "crop=iw/2:ih:0:0", outPath], { timeout: 15000 });
        pngBuffer = await fsp.readFile(outPath);
        await fsp.unlink(tmpIn).catch(() => {});
        source = "adb_screencap_left_eye";
      } catch {
        // ffmpeg optional; keep full stereo PNG
      }
    }
  }

  if (!pngBuffer || pngBuffer.length === 0) {
    return { ok: false, error: "empty_capture" };
  }
  const blackCheck = isLikelyBlackFrame(pngBuffer);
  if (outPath) {
    await fsp.mkdir(path.dirname(path.resolve(outPath)), { recursive: true });
    await fsp.writeFile(outPath, pngBuffer);
  }
  return {
    ok: true,
    source,
    bytes: pngBuffer.length,
    out_path: outPath ? path.resolve(outPath) : "",
    ...blackCheck,
    ...meta,
  };
}
