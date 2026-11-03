// Minimal CRP v1 client: the reference for sender implementations.
import { sign } from './crp.mjs';

export class CrpError extends Error {
  constructor(status, body) {
    super(body?.error?.message ?? `HTTP ${status}`);
    this.status = status;
    this.code = body?.error?.code;
    this.field = body?.error?.field;
    this.body = body;
  }
}

export class CrpClient {
  constructor({ host, port = 47630, senderId, senderName = 'Castle conformance', platform = 'other', secret = null, timeoutMs = 30_000 }) {
    Object.assign(this, { host, port, senderId, senderName, platform, secret, timeoutMs });
    this.base = `http://${host}:${port}`;
    this.offsetMs = 0;
  }

  /** Raw request. `signed` adds X-CRP-* headers; `override` lets tests corrupt them. */
  async request(method, path, { body, signed = false, override = {}, rawBody } = {}) {
    const payload = rawBody ?? (body === undefined ? undefined : Buffer.from(JSON.stringify(body)));
    const headers = {};
    if (payload) headers['Content-Type'] = 'application/json; charset=utf-8';
    if (signed) {
      const ts = String(override.timestamp ?? Date.now() + this.offsetMs);
      headers['X-CRP-Sender'] = override.senderId ?? this.senderId;
      headers['X-CRP-Timestamp'] = ts;
      headers['X-CRP-Signature'] = override.signature ?? sign(override.secret ?? this.secret, method, path, ts, payload);
    }
    const res = await fetch(this.base + path, { method, headers, body: payload, signal: AbortSignal.timeout(this.timeoutMs) });
    const text = await res.text();
    let json = null;
    if (text) { try { json = JSON.parse(text); } catch { json = { unparsable: text }; } }
    return { status: res.status, headers: res.headers, json, signedHeaders: headers };
  }

  async #ok(method, path, opts) {
    const r = await this.request(method, path, opts);
    if (r.status >= 300) throw new CrpError(r.status, r.json);
    return r.json;
  }

  async info() {
    const before = Date.now();
    const info = await this.#ok('GET', '/crp/v1/info');
    const after = Date.now();
    this.offsetMs = info.serverTime - Math.round((before + after) / 2);
    return info;
  }

  identity() { return { senderId: this.senderId, senderName: this.senderName, platform: this.platform }; }
  pairStart() { return this.#ok('POST', '/crp/v1/pair/start', { body: this.identity() }); }
  async pairConfirm(fields) {
    const r = await this.#ok('POST', '/crp/v1/pair/confirm', { body: { ...this.identity(), ...fields } });
    this.secret = r.secret;
    return r;
  }
  unpair() { return this.request('DELETE', '/crp/v1/pair', { signed: true }); }
  status({ since, waitMs } = {}) {
    const q = since === undefined ? '' : `?since=${since}&waitMs=${waitMs ?? 0}`;
    return this.#ok('GET', `/crp/v1/status${q}`, { signed: true });
  }
  command(cmd) { return this.#ok('POST', '/crp/v1/commands', { body: cmd, signed: true }); }
}
