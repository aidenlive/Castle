// The reference receiver must pass its own conformance suite, and the receiver
// must reject what the protocol says to reject.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Receiver } from '../src/receiver.mjs';
import { runConformance } from '../src/conformance.mjs';
import { CrpClient } from '../src/client.mjs';

const media = { hls: 'http://127.0.0.1/a.m3u8', hls2: 'http://127.0.0.1/b.m3u8' };

test('reference receiver passes the full conformance suite', { timeout: 120_000 }, async () => {
  const r = new Receiver({ fixedPin: '0427', defaultDurationMs: 600_000 });
  const port = await r.listen(0, '127.0.0.1');
  try {
    const lines = [];
    const out = await runConformance({ host: '127.0.0.1', port, askPin: async () => '0427', media, log: (l) => lines.push(l), settleMs: 5000 });
    assert.equal(out.failed, 0, lines.join('\n'));
    assert.ok(out.passed >= 35, `only ${out.passed} checks ran`);
  } finally { await r.close(); }
});

test('the same receiver fails conformance when volume is off and it is told otherwise', { timeout: 120_000 }, async () => {
  // A receiver without volume must answer setVolume with unsupported_command; the suite checks it.
  const r = new Receiver({ fixedPin: '1111', capabilities: { volume: false }, defaultDurationMs: 600_000 });
  const port = await r.listen(0, '127.0.0.1');
  try {
    const out = await runConformance({ host: '127.0.0.1', port, askPin: async () => '1111', media, log: () => {}, settleMs: 5000 });
    assert.equal(out.failed, 0);
    assert.ok(out.results.some((x) => x.name.startsWith('setVolume without')));
  } finally { await r.close(); }
});

async function paired(r, port) {
  const c = new CrpClient({ host: '127.0.0.1', port, senderId: 'and-test', senderName: 'Pixel', platform: 'android' });
  await c.info();
  const p = await c.pairStart();
  await c.pairConfirm({ pairingId: p.pairingId, pin: '2222' });
  return c;
}

test('five wrong PINs lock the pairing', async () => {
  const r = new Receiver({ fixedPin: '2222' });
  const port = await r.listen(0, '127.0.0.1');
  try {
    const c = new CrpClient({ host: '127.0.0.1', port, senderId: 'ios-x', senderName: 'iPhone', platform: 'ios' });
    const p = await c.pairStart();
    const codes = [];
    for (let i = 0; i < 6; i++) codes.push((await c.request('POST', '/crp/v1/pair/confirm', { body: { ...c.identity(), pairingId: p.pairingId, pin: '9999' } })).json.error.code);
    assert.deepEqual(codes, ['pin_mismatch', 'pin_mismatch', 'pin_mismatch', 'pin_mismatch', 'pairing_locked', 'pairing_locked']);
    const ok = await c.request('POST', '/crp/v1/pair/confirm', { body: { ...c.identity(), pairingId: p.pairingId, pin: '2222' } });
    assert.equal(ok.status, 429);
  } finally { await r.close(); }
});

test('QR code pairs once and then rotates', async () => {
  const r = new Receiver();
  const port = await r.listen(0, '127.0.0.1');
  try {
    const code = new URL(r.pairUrl('127.0.0.1')).searchParams.get('c');
    const c = new CrpClient({ host: '127.0.0.1', port, senderId: 'ios-q', senderName: 'iPad', platform: 'ipados' });
    const first = await c.request('POST', '/crp/v1/pair/confirm', { body: { ...c.identity(), code } });
    assert.equal(first.status, 200);
    const again = await c.request('POST', '/crp/v1/pair/confirm', { body: { ...c.identity(), code } });
    assert.equal(again.json.error.code, 'pin_mismatch');
    assert.notEqual(new URL(r.pairUrl('127.0.0.1')).searchParams.get('c'), code);
  } finally { await r.close(); }
});

test('playback ends after the last item and repeat all loops', { timeout: 20_000 }, async () => {
  const r = new Receiver({ fixedPin: '2222', defaultDurationMs: 600 });
  const port = await r.listen(0, '127.0.0.1');
  try {
    const c = await paired(r, port);
    const item = { id: 'a', url: 'http://127.0.0.1/a.mp4', kind: 'video', format: 'progressive', container: 'mp4', title: 'A' };
    await c.command({ id: 'l', type: 'load', items: [item] });
    let s = await c.status();
    while (s.state !== 'ended') s = await c.status({ since: s.seq, waitMs: 3000 });
    assert.equal(s.positionMs, 600);
    await c.command({ id: 'r', type: 'setRepeat', mode: 'all' });
    await c.command({ id: 'p', type: 'play' });
    s = await c.status();
    while (s.state !== 'playing') s = await c.status({ since: s.seq, waitMs: 3000 });
    await new Promise((res) => setTimeout(res, 1200));
    s = await c.status();
    assert.notEqual(s.state, 'ended', 'repeat all should loop');
  } finally { await r.close(); }
});

test('a simulated 403 surfaces as a playback error, not a command failure', { timeout: 20_000 }, async () => {
  const r = new Receiver({ fixedPin: '2222' });
  const port = await r.listen(0, '127.0.0.1');
  try {
    const c = await paired(r, port);
    const res = await c.command({ id: 'l', type: 'load', items: [{ id: 'x', url: 'http://127.0.0.1/__sim/error/http_403', kind: 'video', format: 'hls', title: 'X' }] });
    assert.equal(res.ok, true);
    let s = res.status;
    while (s.state !== 'error') s = await c.status({ since: s.seq, waitMs: 3000 });
    assert.equal(s.error.code, 'http_403');
    assert.equal(s.error.itemId, 'x');
  } finally { await r.close(); }
});

test('a rejected load leaves the existing queue alone', async () => {
  const r = new Receiver({ fixedPin: '2222', capabilities: { containers: ['mp4'] } });
  const port = await r.listen(0, '127.0.0.1');
  try {
    const c = await paired(r, port);
    const ok = { id: 'a', url: 'http://127.0.0.1/a.mp4', kind: 'video', format: 'progressive', container: 'mp4', title: 'A' };
    await c.command({ id: 'l1', type: 'load', items: [ok] });
    const bad = await c.request('POST', '/crp/v1/commands', { signed: true, body: { id: 'l2', type: 'load', items: [{ ...ok, id: 'b', container: 'mkv' }] } });
    assert.equal(bad.status, 415);
    assert.equal(bad.json.error.field, 'items[0].container');
    assert.deepEqual((await c.status()).queue.map((q) => q.id), ['a']);
  } finally { await r.close(); }
});
