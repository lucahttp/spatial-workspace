export class BridgeClient {
  constructor(baseUrl = "http://127.0.0.1:4130") {
    this.baseUrl = String(baseUrl || "http://127.0.0.1:4130").replace(/\/+$/, "");
    this._seq = 1;
  }

  async getHealth(timeoutMs = 3000) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetch(`${this.baseUrl}/health`, { signal: controller.signal });
      const data = await res.json();
      return { ok: res.ok && data?.ok !== false, status: res.status, ...data };
    } finally {
      clearTimeout(timer);
    }
  }

  async _rpc(method, params = {}, timeoutMs = 15000) {
    const id = this._seq++;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetch(`${this.baseUrl}/mcp`, {
        method: "POST",
        headers: { "Content-Type": "application/json", Accept: "application/json" },
        body: JSON.stringify({ jsonrpc: "2.0", id, method, params }),
        signal: controller.signal,
      });
      const json = await res.json();
      if (json.error) {
        const err = new Error(json.error.message || `JSON-RPC error ${json.error.code}`);
        err.code = json.error.code;
        throw err;
      }
      return json.result;
    } finally {
      clearTimeout(timer);
    }
  }

  async listTools(timeoutMs = 5000) {
    const res = await this._rpc("tools/list", {}, timeoutMs);
    return Array.isArray(res?.tools) ? res.tools : [];
  }

  async callTool(name, args = {}, timeoutMs = 20000) {
    const res = await this._rpc("tools/call", { name, arguments: args }, timeoutMs);
    if (res?.structuredContent && typeof res.structuredContent === "object") {
      return res.structuredContent;
    }
    const text = res?.content?.[0]?.text;
    if (typeof text === "string") {
      try {
        return JSON.parse(text);
      } catch {
        return { ok: !res.isError, text };
      }
    }
    return res ?? { ok: false, error: "empty_rpc_result" };
  }

  async downloadArtifact(urlPathOrFull, timeoutMs = 15000) {
    const url = /^https?:\/\//i.test(urlPathOrFull)
      ? urlPathOrFull
      : `${this.baseUrl}${urlPathOrFull.startsWith("/") ? "" : "/"}${urlPathOrFull}`;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetch(url, { signal: controller.signal });
      if (!res.ok) throw new Error(`Failed to fetch artifact ${url}: HTTP ${res.status}`);
      return Buffer.from(await res.arrayBuffer());
    } finally {
      clearTimeout(timer);
    }
  }
}
