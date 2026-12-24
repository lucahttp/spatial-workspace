import { decodePngRgba } from "./capture.mjs";

/**
 * Computes pixel-level visual diff metrics (MAE, RMSE, PSNR, changed %)
 * between two 8-bit RGB/RGBA PNG buffers.
 */
export function diffPngBuffers(bufA, bufB, pixelThreshold = 8) {
  const a = decodePngRgba(bufA);
  const b = decodePngRgba(bufB);
  if (a.width !== b.width || a.height !== b.height) {
    return {
      ok: false,
      error: "dimension_mismatch",
      a: { width: a.width, height: a.height },
      b: { width: b.width, height: b.height },
    };
  }
  const pixels = a.width * a.height;
  let absSum = 0;
  let sqSum = 0;
  let changed = 0;
  for (let i = 0; i < pixels; i++) {
    const o = i * 4;
    const dr = Math.abs(a.rgba[o] - b.rgba[o]);
    const dg = Math.abs(a.rgba[o + 1] - b.rgba[o + 1]);
    const db = Math.abs(a.rgba[o + 2] - b.rgba[o + 2]);
    const maxD = Math.max(dr, dg, db);
    if (maxD > pixelThreshold) changed++;
    absSum += (dr + dg + db) / 3;
    sqSum += (dr * dr + dg * dg + db * db) / 3;
  }
  const mae = absSum / Math.max(1, pixels);
  const mse = sqSum / Math.max(1, pixels);
  const rmse = Math.sqrt(mse);
  const psnr = mse <= 1e-9 ? Infinity : 20 * Math.log10(255 / rmse);
  return {
    ok: true,
    width: a.width,
    height: a.height,
    mae: Number(mae.toFixed(4)),
    rmse: Number(rmse.toFixed(4)),
    psnr_db: Number.isFinite(psnr) ? Number(psnr.toFixed(2)) : 999,
    changed_pixels: changed,
    changed_pct: Number(((changed / Math.max(1, pixels)) * 100).toFixed(3)),
  };
}
