import { spawn } from "node:child_process";
import fs from "node:fs";
import fsp from "node:fs/promises";
import os from "node:os";
import path from "node:path";

const MAX_TABS = 8;
const LOAD_TIMEOUT_MS = 10000;
const SETTLE_MS = 650;
const JPEG_QUALITY = 86;
const DESKTOP_UA =
  "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36";

const KEY_DEFS = {
  Enter: { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13, text: "\r" },
  Backspace: { key: "Backspace", code: "Backspace", windowsVirtualKeyCode: 8 },
  Tab: { key: "Tab", code: "Tab", windowsVirtualKeyCode: 9 },
  Delete: { key: "Delete", code: "Delete", windowsVirtualKeyCode: 46 },
  Escape: { key: "Escape", code: "Escape", windowsVirtualKeyCode: 27 },
  ArrowLeft: { key: "ArrowLeft", code: "ArrowLeft", windowsVirtualKeyCode: 37 },
  ArrowUp: { key: "ArrowUp", code: "ArrowUp", windowsVirtualKeyCode: 38 },
  ArrowRight: { key: "ArrowRight", code: "ArrowRight", windowsVirtualKeyCode: 39 },
  ArrowDown: { key: "ArrowDown", code: "ArrowDown", windowsVirtualKeyCode: 40 },
  Home: { key: "Home", code: "Home", windowsVirtualKeyCode: 36 },
  End: { key: "End", code: "End", windowsVirtualKeyCode: 35 },
};

function findBrowserExecutable() {
  const candidates = [
    process.env.SPATIAL_CHROME_BIN,
    "C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe",
    "C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe",
    "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
    "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
  ].filter(Boolean);
  for (const bin of candidates) {
    try {
      if (fs.existsSync(bin)) return bin;
    } catch {
      // ignore
    }
  }
  return "";
}

class CdpClient {
  constructor(wsUrl) {
    this.wsUrl = wsUrl;
    this.ws = null;
    this._seq = 1;
    this._pending = new Map();
    this._listeners = new Map();
    this._closed = false;
  }

  connect(timeoutMs = 8000) {
    return new Promise((resolve, reject) => {
      const ws = new WebSocket(this.wsUrl);
      this.ws = ws;
      const timer = setTimeout(() => {
        try {
          ws.close();
        } catch {}
        reject(new Error("CDP WebSocket connect timeout"));
      }, timeoutMs);
      ws.addEventListener("open", () => {
        clearTimeout(timer);
        resolve(this);
      });
      ws.addEventListener("error", (ev) => {
        clearTimeout(timer);
        reject(new Error(ev?.message || "CDP WebSocket error"));
      });
      ws.addEventListener("message", (ev) => {
        let msg;
        try {
          msg = JSON.parse(String(ev.data || ""));
        } catch {
          return;
        }
        if (typeof msg.id === "number") {
          const entry = this._pending.get(msg.id);
          if (entry) {
            this._pending.delete(msg.id);
            clearTimeout(entry.timer);
            if (msg.error) entry.reject(new Error(msg.error.message || JSON.stringify(msg.error)));
            else entry.resolve(msg.result || {});
          }
          return;
        }
        if (msg.method) {
          const handlers = this._listeners.get(msg.method);
          if (handlers) {
            for (const fn of [...handlers]) {
              try {
                fn(msg.params || {}, msg.sessionId || "");
              } catch {
                // ignore listener error
              }
            }
          }
        }
      });
      ws.addEventListener("close", () => {
        this._closed = true;
        for (const entry of this._pending.values()) {
          clearTimeout(entry.timer);
          entry.reject(new Error("CDP WebSocket closed"));
        }
        this._pending.clear();
      });
    });
  }

  send(method, params = {}, sessionId = "", timeoutMs = 15000) {
    if (this._closed || !this.ws || this.ws.readyState !== WebSocket.OPEN) {
      return Promise.reject(new Error("CDP client not connected"));
    }
    const id = this._seq++;
    const payload = { id, method, params };
    if (sessionId) payload.sessionId = sessionId;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this._pending.delete(id);
        reject(new Error(`CDP timeout: ${method}`));
      }, timeoutMs);
      this._pending.set(id, { resolve, reject, timer });
      this.ws.send(JSON.stringify(payload));
    });
  }

  waitForEvent(method, sessionId = "", timeoutMs = LOAD_TIMEOUT_MS) {
    return new Promise((resolve) => {
      let done = false;
      const finish = (params) => {
        if (done) return;
        done = true;
        clearTimeout(timer);
        const set = this._listeners.get(method);
        if (set) {
          set.delete(listener);
          if (set.size === 0) this._listeners.delete(method);
        }
        resolve(params);
      };
      const listener = (params, sid) => {
        if (!sessionId || sid === sessionId) finish(params);
      };
      let set = this._listeners.get(method);
      if (!set) {
        set = new Set();
        this._listeners.set(method, set);
      }
      set.add(listener);
      const timer = setTimeout(() => finish(null), timeoutMs);
    });
  }

  close() {
    this._closed = true;
    try {
      if (this.ws) this.ws.close();
    } catch {
      // ignore
    }
  }
}

export function createWebRenderer() {
  let browserProc = null;
  let browserWsUrl = "";
  let cdp = null;
  let userDataDir = "";
  let launchPromise = null;
  const tabQueues = new Map(); // surfaceId -> Promise
  const tabs = new Map(); // surfaceId -> { targetId, sessionId, width, height, url, title, lastUsed }

  function enqueueForTab(surfaceId, fn) {
    const key = String(surfaceId || "default").trim() || "default";
    const prev = tabQueues.get(key) || Promise.resolve();
    const next = prev.then(fn, fn);
    const tail = next.catch(() => {}).finally(() => {
      if (tabQueues.get(key) === tail) tabQueues.delete(key);
    });
    tabQueues.set(key, tail);
    return next;
  }

  function waitForDomOrLoad(client, sessionId, timeoutMs = LOAD_TIMEOUT_MS) {
    return Promise.race([
      client.waitForEvent("Page.domContentEventFired", sessionId, timeoutMs),
      client.waitForEvent("Page.loadEventFired", sessionId, timeoutMs),
    ]);
  }

  async function ensureBrowser() {
    if (cdp && browserProc && !cdp._closed) return cdp;
    if (launchPromise) return launchPromise;
    launchPromise = (async () => {
      const exe = findBrowserExecutable();
      if (!exe) throw new Error("No Chromium/Chrome/Edge executable found on host");
      userDataDir = await fsp.mkdtemp(path.join(os.tmpdir(), "spatial-web-"));
      const proc = spawn(
        exe,
        [
          "--headless=new",
          "--remote-debugging-port=0",
          "--disable-gpu",
          "--no-first-run",
          "--no-default-browser-check",
          "--disable-background-networking",
          "--disable-sync",
          "--disable-extensions",
          "--hide-scrollbars",
          "--mute-audio",
          `--user-data-dir=${userDataDir}`,
          "about:blank",
        ],
        { stdio: ["ignore", "ignore", "pipe"] }
      );
      browserProc = proc;
      browserWsUrl = await new Promise((resolve, reject) => {
        let buf = "";
        const timer = setTimeout(() => reject(new Error("Timed out waiting for Chromium DevTools endpoint")), 12000);
        const onExit = (code) => {
          clearTimeout(timer);
          reject(new Error(`Chromium exited early with code ${code}`));
        };
        proc.once("exit", onExit);
        proc.stderr.on("data", (chunk) => {
          buf += String(chunk || "");
          const match = buf.match(/DevTools listening on (ws:\/\/[^\s]+)/i);
          if (match) {
            clearTimeout(timer);
            proc.removeListener("exit", onExit);
            resolve(match[1]);
          }
        });
      });
      const client = new CdpClient(browserWsUrl);
      await client.connect();
      cdp = client;
      return client;
    })();
    try {
      return await launchPromise;
    } catch (err) {
      launchPromise = null;
      await close();
      throw err;
    }
  }

  async function evictIfNeeded(client) {
    while (tabs.size >= MAX_TABS) {
      let oldestId = "";
      let oldestAt = Infinity;
      for (const [id, tab] of tabs.entries()) {
        if (tab.lastUsed < oldestAt) {
          oldestAt = tab.lastUsed;
          oldestId = id;
        }
      }
      if (!oldestId) break;
      await closeTab(oldestId, client);
    }
  }

  async function getOrCreateTab(surfaceId, width, height) {
    const client = await ensureBrowser();
    const w = Math.max(320, Math.min(1920, Math.round(Number(width) || 1024)));
    const h = Math.max(200, Math.min(1280, Math.round(Number(height) || 680)));
    const existing = tabs.get(surfaceId);
    if (existing) {
      existing.lastUsed = Date.now();
      if (existing.width !== w || existing.height !== h) {
        existing.width = w;
        existing.height = h;
        await client.send(
          "Emulation.setDeviceMetricsOverride",
          { width: w, height: h, deviceScaleFactor: 1, mobile: false },
          existing.sessionId
        );
      }
      return { client, tab: existing };
    }
    await evictIfNeeded(client);
    const created = await client.send("Target.createTarget", { url: "about:blank" });
    const targetId = created.targetId;
    const attached = await client.send("Target.attachToTarget", { targetId, flatten: true });
    const sessionId = attached.sessionId;
    await client.send("Page.enable", {}, sessionId);
    await client.send("Emulation.setUserAgentOverride", { userAgent: DESKTOP_UA, platform: "Win32" }, sessionId);
    await client.send(
      "Emulation.setDeviceMetricsOverride",
      { width: w, height: h, deviceScaleFactor: 1, mobile: false },
      sessionId
    );
    const tab = { targetId, sessionId, width: w, height: h, url: "about:blank", title: "", lastUsed: Date.now() };
    tabs.set(surfaceId, tab);
    return { client, tab };
  }

  async function captureTab(client, tab, surfaceId, navError = "") {
    const info = await client
      .send("Runtime.evaluate", { expression: "({ url: location.href, title: document.title })", returnByValue: true }, tab.sessionId, 4000)
      .catch(() => null);
    if (info?.result?.value) {
      tab.url = String(info.result.value.url || tab.url || "");
      tab.title = String(info.result.value.title || tab.title || "");
    }
    const shot = await client.send(
      "Page.captureScreenshot",
      { format: "jpeg", quality: JPEG_QUALITY, fromSurface: true },
      tab.sessionId,
      10000
    );
    const res = {
      ok: true,
      id: surfaceId,
      url: tab.url,
      title: tab.title,
      mime: "image/jpeg",
      frame_base64: shot.data || "",
      width: tab.width,
      height: tab.height,
    };
    if (navError) res.error = navError;
    return res;
  }

  function open(args) {
    const surfaceId = String(args?.id || "default").trim() || "default";
    return enqueueForTab(surfaceId, () => _openImpl(args));
  }

  async function _openImpl({ id, url = "", html = "", width = 1024, height = 680 }) {
    const surfaceId = String(id || "default").trim() || "default";
    const { client, tab } = await getOrCreateTab(surfaceId, width, height);
    let navError = "";
    if (html && String(html).trim()) {
      const frameTree = await client.send("Page.getFrameTree", {}, tab.sessionId);
      const frameId = frameTree?.frameTree?.frame?.id;
      const loadWait = waitForDomOrLoad(client, tab.sessionId, 4000);
      await client.send("Page.setDocumentContent", { frameId, html: String(html) }, tab.sessionId);
      await loadWait;
      await new Promise((r) => setTimeout(r, 220));
    } else if (url && String(url).trim()) {
      const cleanUrl = String(url).trim();
      const loadWait = waitForDomOrLoad(client, tab.sessionId, LOAD_TIMEOUT_MS);
      const nav = await client.send("Page.navigate", { url: cleanUrl }, tab.sessionId, LOAD_TIMEOUT_MS + 3000);
      if (nav?.errorText) {
        navError = String(nav.errorText);
        tab.url = cleanUrl;
        tab.title = navError;
      }
      await loadWait;
      await new Promise((r) => setTimeout(r, SETTLE_MS));
    }
    return await captureTab(client, tab, surfaceId, navError);
  }

  function input(args) {
    const surfaceId = String(args?.id || "default").trim() || "default";
    return enqueueForTab(surfaceId, () => _inputImpl(args));
  }

  async function _inputImpl({ id, type = "reload", x = 0.5, y = 0.5, deltaY = 0, expression = "", text = "", key = "" }) {
    const surfaceId = String(id || "default").trim() || "default";
    const tab = tabs.get(surfaceId);
    if (!tab) return { ok: false, error: "tab_not_found", id: surfaceId };
    const client = await ensureBrowser();
    tab.lastUsed = Date.now();
    const px = Math.max(0, Math.min(tab.width - 1, Math.round(Number(x) <= 1 && Number(x) >= 0 ? Number(x) * tab.width : Number(x))));
    const py = Math.max(0, Math.min(tab.height - 1, Math.round(Number(y) <= 1 && Number(y) >= 0 ? Number(y) * tab.height : Number(y))));
    const action = String(type || "reload").toLowerCase();
    if (action === "click") {
      await client.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: px, y: py }, tab.sessionId);
      await client.send("Input.dispatchMouseEvent", { type: "mousePressed", x: px, y: py, button: "left", clickCount: 1 }, tab.sessionId);
      await client.send("Input.dispatchMouseEvent", { type: "mouseReleased", x: px, y: py, button: "left", clickCount: 1 }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 650));
    } else if (action === "hover") {
      await client.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: px, y: py }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 120));
    } else if (action === "text" && typeof text === "string" && text.length > 0) {
      await client.send("Input.insertText", { text: String(text) }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 120));
    } else if (action === "key" && typeof key === "string" && key.trim()) {
      const def = KEY_DEFS[key.trim()] || { key: key.trim(), code: key.trim(), windowsVirtualKeyCode: 0 };
      const downParams = { type: "keyDown", key: def.key, code: def.code, windowsVirtualKeyCode: def.windowsVirtualKeyCode };
      if (def.text) downParams.text = def.text;
      await client.send("Input.dispatchKeyEvent", downParams, tab.sessionId);
      await client.send("Input.dispatchKeyEvent", { type: "keyUp", key: def.key, code: def.code, windowsVirtualKeyCode: def.windowsVirtualKeyCode }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 180));
    } else if (action === "wheel") {
      await client.send("Input.dispatchMouseEvent", { type: "mouseWheel", x: px, y: py, deltaX: 0, deltaY: Number(deltaY) || 320 }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 260));
    } else if (action === "scroll_down") {
      await client.send("Runtime.evaluate", { expression: "window.scrollBy(0, Math.round(window.innerHeight * 0.72));" }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 220));
    } else if (action === "scroll_up") {
      await client.send("Runtime.evaluate", { expression: "window.scrollBy(0, -Math.round(window.innerHeight * 0.72));" }, tab.sessionId);
      await new Promise((r) => setTimeout(r, 220));
    } else if (action === "back") {
      const hist = await client.send("Page.getNavigationHistory", {}, tab.sessionId);
      if (hist.currentIndex > 0) {
        const entry = hist.entries[hist.currentIndex - 1];
        const loadWait = waitForDomOrLoad(client, tab.sessionId, 5000);
        await client.send("Page.navigateToHistoryEntry", { entryId: entry.id }, tab.sessionId);
        await loadWait;
        await new Promise((r) => setTimeout(r, 260));
      }
    } else if (action === "forward") {
      const hist = await client.send("Page.getNavigationHistory", {}, tab.sessionId);
      if (hist.currentIndex + 1 < hist.entries.length) {
        const entry = hist.entries[hist.currentIndex + 1];
        const loadWait = waitForDomOrLoad(client, tab.sessionId, 5000);
        await client.send("Page.navigateToHistoryEntry", { entryId: entry.id }, tab.sessionId);
        await loadWait;
        await new Promise((r) => setTimeout(r, 260));
      }
    } else if (action === "reload") {
      const loadWait = waitForDomOrLoad(client, tab.sessionId, LOAD_TIMEOUT_MS);
      await client.send("Page.reload", { ignoreCache: false }, tab.sessionId);
      await loadWait;
      await new Promise((r) => setTimeout(r, SETTLE_MS));
    } else if (action === "eval" && typeof expression === "string" && expression.trim()) {
      await client.send("Runtime.evaluate", { expression: String(expression), awaitPromise: false }, tab.sessionId, 4000);
      await new Promise((r) => setTimeout(r, 280));
    }
    return await captureTab(client, tab, surfaceId);
  }

  async function closeTab(surfaceId, existingClient = null) {
    const tab = tabs.get(surfaceId);
    if (!tab) return { ok: true, closed: false };
    tabs.delete(surfaceId);
    try {
      const client = existingClient || cdp;
      if (client && !client._closed) {
        await client.send("Target.closeTarget", { targetId: tab.targetId }, "", 3000);
      }
    } catch {
      // ignore
    }
    return { ok: true, closed: true };
  }

  async function close() {
    const client = cdp;
    cdp = null;
    launchPromise = null;
    tabQueues.clear();
    tabs.clear();
    if (client) {
      try {
        client.close();
      } catch {}
    }
    if (browserProc) {
      const p = browserProc;
      browserProc = null;
      try {
        p.kill();
      } catch {}
    }
    if (userDataDir) {
      const dir = userDataDir;
      userDataDir = "";
      try {
        await fsp.rm(dir, { recursive: true, force: true });
      } catch {}
    }
  }

  return { open, input, closeTab, close, hasBrowser: () => Boolean(findBrowserExecutable()) };
}
