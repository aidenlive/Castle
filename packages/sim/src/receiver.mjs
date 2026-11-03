// Reference CRP v1 receiver. Implements every endpoint in docs/protocol/crp-v1.md
// with simulated playback, so senders can be developed and tested without a TV.
import { createServer } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import dgram from 'node:dgram';
import { networkInterfaces } from 'node:os';
import { check, sign, newSecret, newToken, newPin, newCode } from './crp.mjs';

const MAX_BODY = 64 * 1024;
const SIGN_WINDOW_MS = 120_000;
const MAX_LONG_POLLS = 4;
const COMMAND_TYPES = new Set(['load', 'play', 'pause', 'stop', 'seek', 'next', 'previous', 'jump', 'queueAdd', 'queueRemove', 'queueMove', 'setRepeat', 'setTextTrack', 'setAudioTrack', 'setVolume']);
const SSDP_ST = 'urn:castle-cast:service:receiver:1';

export const DEFAULT_CAPABILITIES = Object.freeze({
  kinds: ['video', 'audio', 'image'],
  formats: ['hls', 'dash', 'progressive'],
  containers: ['mp4', 'mov', 'mkv', 'ts', 'mp3', 'aac', 'flac', 'wav', 'jpeg', 'png', 'gif'],
  videoCodecs: ['h264', 'hevc'],
  audioCodecs: ['aac', 'ac3', 'mp3', 'flac'],
  textTrackFormats: ['webvtt', 'srt'],
  maxVideoHeight: 2160,
  queue: true,
  seek: true,
  volume: true,
  requestHeaders: true,
});

class HttpError extends Error {
  constructor(status, code, message, field) { super(message); Object.assign(this, { status, code, field }); }
}

export class Receiver {
  /**
   * @param {object} o
   * @param {string} [o.id] receiver id
   * @param {string} [o.name] display name
   * @param {object} [o.capabilities]
   * @param {string} [o.fixedPin] use this PIN instead of a random one (tests)
   * @param {(pin: string, sender: object) => void} [o.onPin] called when a PIN is shown
   * @param {(code: string, url: string) => void} [o.onCode] called when the QR code rotates
   * @param {number} [o.defaultDurationMs] simulated duration for items without durationMs
   * @param {() => number} [o.now]
   */
  constructor(o = {}) {
    this.id = o.id ?? `sim-${newToken(4)}`;
    this.name = o.name ?? 'Castle Simulator';
    this.capabilities = { ...DEFAULT_CAPABILITIES, ...o.capabilities };
    this.fixedPin = o.fixedPin;
    this.onPin = o.onPin ?? (() => {});
    this.onCode = o.onCode ?? (() => {});
    this.defaultDurationMs = o.defaultDurationMs ?? 30_000;
    this.now = o.now ?? Date.now;
    this.senders = new Map(); // senderId -> { senderName, platform, secret }
    this.pending = null; // { pairingId, pin, sender, expiresAt, attempts }
    this.code = null; // { value, expiresAt }
    this.seen = new Map(); // signature -> expiresAt
    this.commandCache = new Map(); // command id -> { at, result }
    this.waiters = new Set();
    this.timers = new Set();
    this.bootId = `b-${newToken(6)}`;
    this.status = { bootId: this.bootId, seq: 0, state: 'idle', positionMs: 0, durationMs: null, bufferedMs: null, live: false, index: null, itemId: null, queue: [], repeat: 'off', textTrackId: null, audioTrackId: null, volume: 1, controller: null, error: null, updatedAt: this.now() };
    this.lastTick = this.now();
    this.lastSeqBump = this.now();
  }

  // ---- lifecycle -------------------------------------------------------
  async listen(port = 47630, host = '0.0.0.0') {
    this.server = createServer((req, res) => this.#handle(req, res));
    this.server.keepAliveTimeout = 2000;
    await new Promise((resolve, reject) => { this.server.once('error', reject); this.server.listen(port, host, resolve); });
    this.port = this.server.address().port;
    this.tick = setInterval(() => this.#advance(), 250);
    this.#rotateCode();
    return this.port;
  }

  async close() {
    clearInterval(this.tick);
    for (const t of this.timers) clearTimeout(t);
    for (const w of this.waiters) w.resolve();
    this.ssdp?.close();
    if (this.server) await new Promise((r) => { this.server.close(r); this.server.closeAllConnections?.(); });
  }

  pairUrl(host) {
    const q = Object.entries({ r: this.id, h: host, p: String(this.port), c: this.code.value, n: this.name })
      .map(([k, v]) => `${k}=${encodeURIComponent(v)}`).join('&');
    return `castle://pair?${q}`; // RFC 3986 percent-encoding: spaces are %20 (crp-v1.md #3.2)
  }

  /** Answers SSDP M-SEARCH and sends NOTIFY alive every 300 s (crp-v1.md #2). */
  startSsdp(host) {
    const sock = dgram.createSocket({ type: 'udp4', reuseAddr: true });
    const location = `http://${host}:${this.port}/crp/v1/info`;
    const headers = (first) => [first, 'CACHE-CONTROL: max-age=1800', `LOCATION: ${location}`, `SERVER: Node/${process.versions.node} UPnP/1.1 Castle/0.1.0`, `X-CRP-NAME: ${this.name}`];
    const response = () => [...headers('HTTP/1.1 200 OK'), `ST: ${SSDP_ST}`, `USN: uuid:${this.id}::${SSDP_ST}`, '', ''].join('\r\n');
    const notify = () => [...headers('NOTIFY * HTTP/1.1'), 'HOST: 239.255.255.250:1900', `NT: ${SSDP_ST}`, 'NTS: ssdp:alive', `USN: uuid:${this.id}::${SSDP_ST}`, '', ''].join('\r\n');
    sock.on('message', (msg, rinfo) => {
      const text = msg.toString('utf8');
      if (!/^M-SEARCH \* HTTP\/1\.1/i.test(text)) return;
      const st = /^ST:\s*(.+)$/im.exec(text)?.[1]?.trim();
      if (st === SSDP_ST || st === 'ssdp:all') sock.send(response(), rinfo.port, rinfo.address);
    });
    sock.on('error', (e) => console.warn(`ssdp: ${e.message}`));
    sock.bind(1900, () => {
      try { sock.addMembership('239.255.255.250'); } catch (e) { console.warn(`ssdp: multicast join failed (${e.message}); answering unicast only`); }
      const send = () => sock.send(notify(), 1900, '239.255.255.250');
      send();
      this.notifyTimer = setInterval(send, 300_000);
    });
    this.ssdp = { close: () => { clearInterval(this.notifyTimer); sock.close(); } };
  }

  // ---- HTTP --------------------------------------------------------------
  async #handle(req, res) {
    res.setHeader('X-CRP-Version', '1');
    try {
      const body = await readBody(req);
      const url = new URL(req.url, 'http://receiver');
      const route = `${req.method} ${url.pathname}`;
      let result;
      switch (route) {
        case 'GET /crp/v1/info': result = this.info(); break;
        case 'POST /crp/v1/pair/start': result = this.#pairStart(parseJson(body)); break;
        case 'POST /crp/v1/pair/confirm': result = this.#pairConfirm(parseJson(body)); break;
        case 'DELETE /crp/v1/pair': this.senders.delete(this.#auth(req, body)); return send(res, 204);
        case 'GET /crp/v1/status': this.#auth(req, body); result = await this.#statusPoll(url, res); break;
        case 'POST /crp/v1/commands': result = this.#command(this.#auth(req, body), parseJson(body)); break;
        default: throw new HttpError(404, 'not_found', `No route for ${route}.`);
      }
      if (result !== undefined) send(res, 200, result);
    } catch (e) {
      if (e instanceof HttpError) send(res, e.status, { error: { code: e.code, message: e.message, ...(e.field ? { field: e.field } : {}) } });
      else { console.error(e); send(res, 500, { error: { code: 'internal', message: 'Receiver fault.' } }); }
    }
  }

  info() {
    return {
      protocol: 'crp',
      versions: [1],
      receiver: { id: this.id, name: this.name, platform: 'desktop', model: 'castle-sim', appVersion: '0.1.0' },
      capabilities: this.capabilities,
      pairing: { required: true, methods: ['pin', 'code'] },
      serverTime: this.now(),
      bootId: this.bootId,
    };
  }

  // ---- pairing -------------------------------------------------------------
  #pairStart(body) {
    const bad = check('PairStartRequest', body);
    if (bad) throw new HttpError(400, 'bad_request', bad.message, bad.field);
    const pin = this.fixedPin ?? newPin();
    this.pending = { pairingId: `p-${newToken(6)}`, pin, sender: body, expiresAt: this.now() + 120_000, attempts: 0 };
    this.onPin(pin, body);
    return { pairingId: this.pending.pairingId, expiresInMs: 120_000, pinLength: 4 };
  }

  #pairConfirm(body) {
    const bad = check('PairConfirmRequest', body);
    if (bad) throw new HttpError(400, 'bad_request', bad.message, bad.field);
    if (body.code !== undefined) {
      if (!this.code || this.now() > this.code.expiresAt) { this.#rotateCode(); throw new HttpError(410, 'pairing_expired', 'That code has expired. Scan the new one on the TV.'); }
      if (!safeEqual(body.code, this.code.value)) throw new HttpError(403, 'pin_mismatch', "That code doesn't match the one on the TV.");
      this.#rotateCode();
    } else {
      const p = this.pending;
      if (!p || p.pairingId !== body.pairingId) throw new HttpError(404, 'not_found', 'Unknown pairing. Start again.');
      if (this.now() > p.expiresAt) { this.pending = null; throw new HttpError(410, 'pairing_expired', 'That PIN has expired. Start again for a new one.'); }
      if (p.attempts >= 5) throw new HttpError(429, 'pairing_locked', 'Too many wrong PINs. Start again for a new one.');
      if (body.senderId !== p.sender.senderId) throw new HttpError(400, 'bad_request', 'senderId differs from pair/start.', 'senderId');
      if (!safeEqual(body.pin, p.pin)) {
        p.attempts++;
        if (p.attempts >= 5) throw new HttpError(429, 'pairing_locked', 'Too many wrong PINs. Start again for a new one.');
        throw new HttpError(403, 'pin_mismatch', "That PIN doesn't match the one on the TV.");
      }
      this.pending = null;
    }
    const secret = newSecret();
    this.senders.set(body.senderId, { senderName: body.senderName, platform: body.platform, secret });
    return { receiverId: this.id, senderId: body.senderId, secret };
  }

  #rotateCode() {
    this.code = { value: newCode(), expiresAt: this.now() + 600_000 };
    this.onCode(this.code.value);
  }

  // ---- signing -------------------------------------------------------------
  #auth(req, body) {
    const senderId = req.headers['x-crp-sender'];
    const ts = req.headers['x-crp-timestamp'];
    const sig = req.headers['x-crp-signature'];
    const sender = senderId && this.senders.get(senderId);
    if (!sender || !ts || !sig) throw new HttpError(401, 'unauthorized', 'Pair with this TV first.');
    if (!/^\d{1,16}$/.test(ts) || Math.abs(this.now() - Number(ts)) > SIGN_WINDOW_MS) throw new HttpError(401, 'unauthorized', 'Request time is outside the allowed window. Check the phone clock.');
    const expected = sign(sender.secret, req.method, req.url, ts, body);
    if (!safeEqual(String(sig).toLowerCase(), expected)) throw new HttpError(401, 'unauthorized', 'Signature does not match.');
    const now = this.now();
    for (const [s, exp] of this.seen) if (exp < now) this.seen.delete(s);
    if (this.seen.has(expected)) throw new HttpError(401, 'unauthorized', 'Request was already used.');
    this.seen.set(expected, now + SIGN_WINDOW_MS);
    return senderId;
  }

  // ---- status ----------------------------------------------------------------
  async #statusPoll(url, res) {
    const since = url.searchParams.has('since') ? Number(url.searchParams.get('since')) : null;
    const waitMs = Math.min(25_000, Math.max(0, Number(url.searchParams.get('waitMs') ?? 0) || 0));
    if (since === null || waitMs === 0 || this.status.seq > since) return this.snapshot();
    if (this.waiters.size >= MAX_LONG_POLLS) throw new HttpError(429, 'rate_limited', 'Too many open status requests.');
    await new Promise((resolve) => {
      let timer;
      const w = { since, resolve: () => { clearTimeout(timer); this.waiters.delete(w); resolve(); } };
      timer = setTimeout(w.resolve, waitMs);
      this.waiters.add(w);
      res.on('close', w.resolve);
    });
    return res.destroyed ? undefined : this.snapshot();
  }

  snapshot() {
    return structuredClone({ ...this.status, updatedAt: this.now() });
  }

  #changed() {
    this.status.seq++;
    this.status.updatedAt = this.now();
    this.lastSeqBump = this.now();
    for (const w of [...this.waiters]) if (this.status.seq > w.since) w.resolve();
  }

  // ---- commands --------------------------------------------------------------
  #command(senderId, body) {
    if (body && typeof body.type === 'string' && !COMMAND_TYPES.has(body.type)) throw new HttpError(400, 'unsupported_command', `Unknown command type ${body.type}.`, 'type');
    const bad = check('Command', body);
    if (bad) throw new HttpError(400, 'bad_request', bad.message, bad.field);
    const now = this.now();
    for (const [id, v] of this.commandCache) if (now - v.at > 60_000) this.commandCache.delete(id);
    const cached = this.commandCache.get(body.id);
    if (cached) return cached.result;
    this.#apply(body);
    this.status.controller = senderId;
    this.#changed();
    const result = { id: body.id, ok: true, status: this.snapshot() };
    this.commandCache.set(body.id, { at: now, result });
    return result;
  }

  #checkMedia(items, base, existing = this.status.queue) {
    const caps = this.capabilities;
    items.forEach((it, i) => {
      const at = `${base}[${i}]`;
      if (!caps.kinds.includes(it.kind)) throw new HttpError(415, 'unsupported_media', `This receiver can't show ${it.kind}.`, `${at}.kind`);
      if (!caps.formats.includes(it.format)) throw new HttpError(415, 'unsupported_media', `This receiver can't play ${it.format.toUpperCase()}.`, `${at}.format`);
      if (it.container && !caps.containers.includes(it.container)) throw new HttpError(415, 'unsupported_media', `This receiver can't play ${it.container.toUpperCase()} files.`, `${at}.container`);
      if (it.headers && !caps.requestHeaders) throw new HttpError(415, 'unsupported_media', "This receiver can't send request headers.", `${at}.headers`);
    });
    const ids = new Set(existing.map((q) => q.id));
    for (const it of items) { if (ids.has(it.id)) throw new HttpError(409, 'conflict', `Item ${it.id} is already in the queue.`, 'items'); ids.add(it.id); }
  }

  #apply(c) {
    const s = this.status;
    const requireItem = () => { if (s.index === null) throw new HttpError(409, 'conflict', 'Nothing is loaded.'); };
    switch (c.type) {
      case 'load': {
        this.#checkMedia(c.items, 'items', []);
        const start = c.startIndex ?? 0;
        if (start >= c.items.length) throw new HttpError(400, 'bad_request', 'startIndex is past the end of items.', 'startIndex');
        s.queue = structuredClone(c.items);
        s.textTrackId = null; s.audioTrackId = null;
        this.#start(start, c.startPositionMs ?? 0, c.autoplay ?? true);
        break;
      }
      case 'play':
        if (s.state === 'ended') { if (!s.queue.length) throw new HttpError(409, 'conflict', 'The queue is empty.'); this.#start(0, 0, true); }
        else { requireItem(); if (s.state === 'paused') s.state = 'playing'; this.autoplay = true; }
        break;
      case 'pause': requireItem(); if (s.state === 'playing' || s.state === 'buffering') s.state = 'paused'; this.autoplay = false; break;
      case 'stop': this.#clearTimers(); Object.assign(s, { state: 'idle', positionMs: 0, durationMs: null, bufferedMs: null, live: false, index: null, itemId: null, queue: [], error: null, textTrackId: null, audioTrackId: null }); break;
      case 'seek': {
        requireItem();
        if (s.live) throw new HttpError(409, 'conflict', "Live streams can't be seeked.");
        const target = c.positionMs ?? s.positionMs + c.deltaMs;
        s.positionMs = Math.max(0, Math.min(target, s.durationMs ?? target));
        break;
      }
      case 'next':
        if (!s.queue.length) throw new HttpError(409, 'conflict', 'The queue is empty.');
        this.#advanceIndex(true);
        break;
      case 'previous':
        if (!s.queue.length) throw new HttpError(409, 'conflict', 'The queue is empty.');
        if (s.index === null || s.positionMs > 5000 || s.index === 0) this.#start(s.index ?? 0, 0, true);
        else this.#start(s.index - 1, 0, true);
        break;
      case 'jump': {
        const i = s.queue.findIndex((q) => q.id === c.itemId);
        if (i < 0) throw new HttpError(404, 'not_found', `No queue item ${c.itemId}.`, 'itemId');
        this.#start(i, 0, true);
        break;
      }
      case 'queueAdd': {
        this.#checkMedia(c.items, 'items');
        const at = c.position === 'next' && s.index !== null ? s.index + 1 : s.queue.length;
        s.queue.splice(at, 0, ...structuredClone(c.items));
        if (s.state === 'idle' || s.state === 'ended') this.#start(at, 0, true);
        break;
      }
      case 'queueRemove': {
        for (const id of c.itemIds) if (!s.queue.some((q) => q.id === id)) throw new HttpError(404, 'not_found', `No queue item ${id}.`, 'itemIds');
        const currentId = s.itemId;
        const removingCurrent = c.itemIds.includes(currentId);
        const oldIndex = s.index;
        s.queue = s.queue.filter((q) => !c.itemIds.includes(q.id));
        if (!s.queue.length) { this.#apply({ type: 'stop' }); break; }
        if (removingCurrent) this.#start(Math.min(oldIndex, s.queue.length - 1), 0, true);
        else s.index = s.queue.findIndex((q) => q.id === currentId);
        break;
      }
      case 'queueMove': {
        const from = s.queue.findIndex((q) => q.id === c.itemId);
        if (from < 0) throw new HttpError(404, 'not_found', `No queue item ${c.itemId}.`, 'itemId');
        const [it] = s.queue.splice(from, 1);
        s.queue.splice(Math.min(c.toIndex, s.queue.length), 0, it);
        if (s.itemId) s.index = s.queue.findIndex((q) => q.id === s.itemId);
        break;
      }
      case 'setRepeat': s.repeat = c.mode; break;
      case 'setTextTrack': {
        if (c.trackId !== null) {
          requireItem();
          const tracks = s.queue[s.index].textTracks ?? [];
          if (!tracks.some((t) => t.id === c.trackId)) throw new HttpError(404, 'not_found', `No text track ${c.trackId}.`, 'trackId');
        }
        s.textTrackId = c.trackId;
        break;
      }
      case 'setAudioTrack': throw new HttpError(404, 'not_found', `No audio track ${c.trackId}.`, 'trackId');
      case 'setVolume':
        if (!this.capabilities.volume) throw new HttpError(400, 'unsupported_command', "This receiver doesn't control volume.", 'type');
        s.volume = c.level;
        break;
    }
  }

  // ---- simulated playback ----------------------------------------------------
  #clearTimers() { for (const t of this.timers) clearTimeout(t); this.timers.clear(); }
  #later(ms, fn) { const t = setTimeout(() => { this.timers.delete(t); fn(); }, ms); this.timers.add(t); }

  #start(index, positionMs, autoplay) {
    this.#clearTimers();
    const s = this.status;
    const item = s.queue[index];
    Object.assign(s, { index, itemId: item.id, positionMs, state: 'loading', error: null, live: !!item.live, bufferedMs: null, textTrackId: null });
    s.durationMs = item.live ? null : item.kind === 'image' ? item.imageDurationMs ?? 6000 : item.durationMs ?? this.defaultDurationMs;
    this.autoplay = autoplay;
    const simError = /\/__sim\/error\/([a-z_0-9]+)/.exec(item.url)?.[1];
    this.#later(120, () => {
      if (simError) {
        s.state = 'error';
        s.error = { code: ['network', 'http_403', 'http_404', 'timeout', 'unsupported_format', 'decode', 'drm'].includes(simError) ? simError : 'unknown', message: errorMessage(simError), itemId: item.id };
        return this.#changed();
      }
      s.state = 'buffering'; this.#changed();
      this.#later(120, () => { s.state = this.autoplay ? 'playing' : 'paused'; this.lastTick = this.now(); this.#changed(); });
    });
  }

  #advanceIndex(userInitiated) {
    const s = this.status;
    if (s.repeat === 'one' && !userInitiated) return this.#start(s.index, 0, true);
    const next = (s.index ?? -1) + 1;
    if (next < s.queue.length) return this.#start(next, 0, true);
    if (s.repeat === 'all') return this.#start(0, 0, true);
    this.#clearTimers();
    Object.assign(s, { state: 'ended', positionMs: s.durationMs ?? s.positionMs });
    this.#changed();
  }

  #advance() {
    const now = this.now();
    const dt = now - this.lastTick;
    this.lastTick = now;
    const s = this.status;
    if (s.state !== 'playing') return;
    s.positionMs += dt;
    s.bufferedMs = s.durationMs === null ? s.positionMs + 10_000 : Math.min(s.durationMs, s.positionMs + 20_000);
    if (s.durationMs !== null && s.positionMs >= s.durationMs) { s.positionMs = s.durationMs; return this.#advanceIndex(false); }
    if (now - this.lastSeqBump >= 1000) this.#changed();
  }
}

// ---- helpers -------------------------------------------------------------------
function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > MAX_BODY) { reject(new HttpError(413, 'payload_too_large', 'Request body is over 64 KiB.')); req.resume(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function parseJson(buf) {
  try { return JSON.parse(buf.toString('utf8')); } catch { throw new HttpError(400, 'bad_request', 'Body is not valid JSON.'); }
}

function send(res, status, body) {
  if (res.headersSent || res.destroyed) return;
  if (body === undefined) { res.writeHead(status); return res.end(); }
  const data = Buffer.from(JSON.stringify(body));
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': data.length });
  res.end(data);
}

function safeEqual(a, b) {
  const x = Buffer.from(String(a)), y = Buffer.from(String(b));
  return x.length === y.length && timingSafeEqual(x, y);
}

function errorMessage(code) {
  return {
    network: "The TV couldn't reach the video.",
    http_403: 'The server refused this video. It may need a sign-in that Castle can\'t pass on.',
    http_404: 'The video is no longer at that address.',
    timeout: 'The video took too long to start.',
    unsupported_format: "This TV can't play this format.",
    decode: "This TV couldn't decode the video.",
    drm: 'This video is protected and can only play in its own app.',
  }[code] ?? 'Playback failed.';
}

export function lanAddress() {
  for (const list of Object.values(networkInterfaces())) for (const a of list ?? []) if (a.family === 'IPv4' && !a.internal) return a.address;
  return '127.0.0.1';
}
