// CRP v1 conformance runner. Drives any receiver through pairing, signing,
// every command and every error case, validating each response against the schema.
import { randomBytes } from 'node:crypto';
import { CrpClient } from './client.mjs';
import { check, sign } from './crp.mjs';

// Public test streams (Apple's HLS examples). Override with --media for an offline network.
export const DEFAULT_MEDIA = {
  hls: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8',
  hls2: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8',
};

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/**
 * @param {object} o
 * @param {string} o.host
 * @param {number} [o.port]
 * @param {(pairing: object) => Promise<string>} o.askPin returns the PIN shown on the receiver
 * @param {{hls: string, hls2: string}} [o.media]
 * @param {(line: string) => void} [o.log]
 * @param {number} [o.settleMs] how long to wait for a state to be reached
 */
export async function runConformance({ host, port = 47630, askPin, media = DEFAULT_MEDIA, log = console.log, settleMs = 15_000 }) {
  const senderId = `conf-${randomBytes(4).toString('hex')}`;
  const c = new CrpClient({ host, port, senderId, senderName: 'Conformance', platform: 'other' });
  const results = [];
  let info;

  async function step(name, fn) {
    const started = Date.now();
    try {
      await fn();
      results.push({ name, ok: true });
      log(`  ok    ${name} (${Date.now() - started} ms)`);
    } catch (e) {
      results.push({ name, ok: false, error: e.message });
      log(`  FAIL  ${name}: ${e.message}`);
    }
  }
  const expect = (cond, msg) => { if (!cond) throw new Error(msg); };
  const valid = (type, v) => { const bad = check(type, v); if (bad) throw new Error(`${type} invalid: ${bad.message}`); return v; };
  const expectError = (r, status, code) => {
    expect(r.status === status, `expected HTTP ${status}, got ${r.status} ${JSON.stringify(r.json)}`);
    valid('ErrorBody', r.json);
    expect(r.json.error.code === code, `expected code ${code}, got ${r.json.error.code}`);
    expect(r.headers.get('x-crp-version') === '1', 'missing X-CRP-Version: 1');
  };
  let cmdN = 0;
  const cmd = (type, fields = {}) => c.command({ id: `${senderId}-${++cmdN}`, type, ...fields });
  async function waitFor(pred, what) {
    let s = await c.status();
    const deadline = Date.now() + settleMs;
    while (!pred(s)) {
      if (Date.now() > deadline) throw new Error(`timed out waiting for ${what}; last state ${s.state}${s.error ? ` (${s.error.code})` : ''}`);
      s = await c.status({ since: s.seq, waitMs: 2000 });
    }
    return valid('Status', s);
  }
  const item = (id, url, extra = {}) => ({ id, url, kind: 'video', format: 'hls', title: `Conformance ${id}`, ...extra });

  log(`CRP v1 conformance against ${host}:${port}`);

  // -- 2. info
  await step('info is schema-valid and speaks v1', async () => {
    info = valid('Info', await c.info());
    const r = await c.request('GET', '/crp/v1/info');
    expect(r.headers.get('x-crp-version') === '1', 'missing X-CRP-Version: 1');
  });
  if (!info) return summarize(results, log);
  await step('unknown path is 404 not_found', async () => expectError(await c.request('GET', '/crp/v1/nope'), 404, 'not_found'));

  // -- 3. pairing
  let pairing;
  await step('pair/start returns a pairing id', async () => { pairing = valid('PairStartResponse', await c.pairStart()); });
  await step('pair/start rejects a body without senderName', async () =>
    expectError(await c.request('POST', '/crp/v1/pair/start', { body: { senderId, platform: 'other' } }), 400, 'bad_request'));
  await step('pair/confirm rejects a wrong PIN', async () => {
    const pin = await askPin(pairing, { wrongFirst: true });
    const wrong = String((Number(pin) + 1) % 10000).padStart(4, '0');
    expectError(await c.request('POST', '/crp/v1/pair/confirm', { body: { ...c.identity(), pairingId: pairing.pairingId, pin: wrong } }), 403, 'pin_mismatch');
    c.pendingPin = pin;
  });
  await step('pair/confirm with the right PIN returns a secret', async () => {
    const r = valid('PairConfirmResponse', await c.pairConfirm({ pairingId: pairing.pairingId, pin: c.pendingPin }));
    expect(r.senderId === senderId, 'senderId not echoed');
    expect(r.receiverId === info.receiver.id, 'receiverId differs from info');
  });
  if (!c.secret) return summarize(results, log);

  // -- 4. signing
  await step('unsigned status is 401', async () => expectError(await c.request('GET', '/crp/v1/status'), 401, 'unauthorized'));
  await step('wrong signature is 401', async () => expectError(await c.request('GET', '/crp/v1/status', { signed: true, override: { signature: '0'.repeat(64) } }), 401, 'unauthorized'));
  await step('wrong secret is 401', async () => expectError(await c.request('GET', '/crp/v1/status', { signed: true, override: { secret: randomBytes(32).toString('base64url') } }), 401, 'unauthorized'));
  await step('unknown sender is 401', async () => expectError(await c.request('GET', '/crp/v1/status', { signed: true, override: { senderId: 'conf-nobody' } }), 401, 'unauthorized'));
  await step('timestamp 10 minutes old is 401', async () => expectError(await c.request('GET', '/crp/v1/status', { signed: true, override: { timestamp: Date.now() + c.offsetMs - 600_000 } }), 401, 'unauthorized'));
  await step('replayed request is 401', async () => {
    const ts = String(Date.now() + c.offsetMs);
    const signature = sign(c.secret, 'GET', '/crp/v1/status', ts);
    const first = await c.request('GET', '/crp/v1/status', { signed: true, override: { timestamp: ts, signature } });
    expect(first.status === 200, `first request failed: ${first.status}`);
    expectError(await c.request('GET', '/crp/v1/status', { signed: true, override: { timestamp: ts, signature } }), 401, 'unauthorized');
  });
  await step('signed status is schema-valid', async () => valid('Status', await c.status()));

  // -- 6. command validation
  await step('unknown command type is 400 unsupported_command', async () =>
    expectError(await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: 'x1', type: 'rewind' } }), 400, 'unsupported_command'));
  await step('invalid JSON is 400 bad_request', async () =>
    expectError(await c.request('POST', '/crp/v1/commands', { signed: true, rawBody: Buffer.from('{"id":') }), 400, 'bad_request'));
  await step('file:// URL is 400 bad_request', async () =>
    expectError(await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: 'x2', type: 'load', items: [{ id: 'f', url: 'file:///x.mp4', kind: 'video', format: 'progressive', container: 'mp4', title: 'x' }] } }), 400, 'bad_request'));
  const unsupported = ['webm', 'heic', 'gif', 'wav', 'mkv'].find((x) => !info.capabilities.containers.includes(x));
  if (unsupported) {
    await step(`unsupported container (${unsupported}) is 415 unsupported_media`, async () => {
      const r = await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: 'x3', type: 'load', items: [{ id: 'u', url: `http://${host}/u.${unsupported}`, kind: unsupported === 'heic' || unsupported === 'gif' ? 'image' : 'video', format: 'progressive', container: unsupported, title: 'x' }] } });
      expectError(r, 415, 'unsupported_media');
      expect(typeof r.json.error.field === 'string', 'unsupported_media should name a field');
    });
  }
  await step('body over 64 KiB is 413 payload_too_large', async () => {
    const big = Buffer.from(JSON.stringify({ id: 'x4', type: 'play', pad: 'x'.repeat(70 * 1024) }));
    let r;
    try { r = await c.request('POST', '/crp/v1/commands', { signed: true, rawBody: big }); }
    catch (e) { throw new Error(`connection dropped instead of 413 (${e.cause?.code ?? e.message})`); }
    expectError(r, 413, 'payload_too_large');
  });
  await step('play with nothing loaded is 409 conflict', async () => {
    await cmd('stop');
    const r = await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: `${senderId}-c0`, type: 'play' } });
    expectError(r, 409, 'conflict');
  });

  // -- 5/6. playback
  const queue = [item('q1', media.hls), item('q2', media.hls2), item('q3', media.hls)];
  await step('load returns a valid CommandResult and starts playback', async () => {
    const r = valid('CommandResult', await cmd('load', { items: queue.slice(0, 2), startIndex: 0, autoplay: true }));
    expect(r.status.itemId === 'q1', `itemId ${r.status.itemId}`);
    expect(['loading', 'buffering', 'playing'].includes(r.status.state), `state ${r.status.state}`);
    await waitFor((s) => s.state === 'playing', 'playing');
  });
  await step('duplicate command id is not applied twice', async () => {
    const dup = { id: `${senderId}-dup`, type: 'queueAdd', items: [item('d1', media.hls)] };
    await c.command(dup);
    const again = await c.command(dup);
    expect(again.status.queue.filter((q) => q.id === 'd1').length === 1, 'item added twice');
    await cmd('queueRemove', { itemIds: ['d1'] });
  });
  await step('long-poll returns a newer seq after a change', async () => {
    const s0 = await c.status();
    const pending = c.status({ since: s0.seq, waitMs: 20_000 });
    await sleep(300);
    await cmd('pause');
    const s1 = valid('Status', await pending);
    expect(s1.seq > s0.seq, `seq did not increase (${s0.seq} -> ${s1.seq})`);
    await waitFor((s) => s.state === 'paused', 'paused');
  });
  await step('long-poll with no change waits, then returns', async () => {
    const s0 = await c.status();
    const t = Date.now();
    const s1 = valid('Status', await c.status({ since: s0.seq + 1000, waitMs: 1500 }));
    expect(Date.now() - t >= 1200, 'returned before waitMs');
    expect(s1.state === 'paused', `state ${s1.state}`);
  });
  await step('play resumes', async () => { await cmd('play'); await waitFor((s) => s.state === 'playing', 'playing'); });
  if (info.capabilities.seek) {
    await step('absolute seek', async () => { await cmd('seek', { positionMs: 20_000 }); await waitFor((s) => s.positionMs >= 18_000, 'position >= 18 s'); });
    await step('relative seek backwards', async () => { await cmd('seek', { deltaMs: -10_000 }); await waitFor((s) => s.positionMs < 18_000, 'position < 18 s'); });
  }
  if (info.capabilities.queue) {
    await step('queueAdd next inserts after the current item', async () => {
      const r = await cmd('queueAdd', { items: [queue[2]], position: 'next' });
      expect(r.status.queue.map((q) => q.id).join() === 'q1,q3,q2', `queue ${r.status.queue.map((q) => q.id)}`);
    });
    await step('queueMove reorders', async () => {
      const r = await cmd('queueMove', { itemId: 'q2', toIndex: 1 });
      expect(r.status.queue.map((q) => q.id).join() === 'q1,q2,q3', `queue ${r.status.queue.map((q) => q.id)}`);
    });
    await step('next moves to the following item', async () => { await cmd('next'); await waitFor((s) => s.itemId === 'q2' && s.state === 'playing', 'q2 playing'); });
    await step('previous returns to the previous item', async () => { await cmd('previous'); await waitFor((s) => s.itemId === 'q1', 'q1'); });
    await step('jump plays a queue item', async () => { await cmd('jump', { itemId: 'q3' }); await waitFor((s) => s.itemId === 'q3', 'q3'); });
    await step('jump to an unknown item is 404', async () =>
      expectError(await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: `${senderId}-j404`, type: 'jump', itemId: 'nope' } }), 404, 'not_found'));
    await step('queueRemove of the current item advances or ends', async () => {
      const r = await cmd('queueRemove', { itemIds: ['q3'] });
      expect(!r.status.queue.some((q) => q.id === 'q3'), 'q3 still queued');
    });
  }
  await step('setRepeat all', async () => { const r = await cmd('setRepeat', { mode: 'all' }); expect(r.status.repeat === 'all', `repeat ${r.status.repeat}`); });
  await step('setTextTrack null hides subtitles', async () => { const r = await cmd('setTextTrack', { trackId: null }); expect(r.status.textTrackId === null, 'textTrackId not null'); });
  if (!info.capabilities.volume) {
    await step('setVolume without the capability is 400 unsupported_command', async () =>
      expectError(await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: `${senderId}-v`, type: 'setVolume', level: 0.5 } }), 400, 'unsupported_command'));
  }
  await step('stop returns to idle with an empty queue', async () => {
    const r = await cmd('stop');
    await waitFor((s) => s.state === 'idle' && s.queue.length === 0, 'idle');
    expect(r.ok, 'not ok');
  });

  // -- 3.3 unpair
  await step('unpair is 204 and the secret stops working', async () => {
    const r = await c.unpair();
    expect(r.status === 204, `unpair returned ${r.status}`);
    expectError(await c.request('GET', '/crp/v1/status', { signed: true }), 401, 'unauthorized');
  });

  return summarize(results, log);
}

function summarize(results, log) {
  const failed = results.filter((r) => !r.ok);
  log(`\n${results.length - failed.length} passed, ${failed.length} failed`);
  return { passed: results.length - failed.length, failed: failed.length, results };
}
