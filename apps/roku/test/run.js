#!/usr/bin/env node
// Runs the BrightScript unit tests in the brs interpreter, then checks the
// outputs brs cannot check itself: QR matrices against the npm qrcode package,
// the PNG file structure, status/info JSON against the CRP schema, and HMAC
// over the canonical strings the BrightScript code builds.
'use strict';
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const crypto = require('node:crypto');
const QRCode = require('qrcode');

const app = path.resolve(__dirname, '..');
const repo = path.resolve(app, '..', '..');
const outDir = path.join(app, 'out', 'test');
fs.mkdirSync(outDir, { recursive: true });

let pass = 0;
let fail = 0;
const failures = [];
const ok = (cond, name) => {
  if (cond) pass++;
  else { fail++; failures.push(name); console.log(`FAIL ${name}`); }
};

// ---- QR cases ---------------------------------------------------------------
function rng(seed) {
  let s = seed >>> 0;
  return () => ((s = (s * 1664525 + 1013904223) >>> 0) / 2 ** 32);
}
const rand = rng(52);
const pairUrl = (name, host = '192.168.1.40') =>
  `castle://pair?r=rk-YJ00AB123456&h=${host}&p=47630&c=7K3M9QX2TA&n=${encodeURIComponent(name).replace(/[!'()*]/g, (c) => '%' + c.charCodeAt(0).toString(16).toUpperCase())}`;
const cases = [
  { name: 'one byte', text: 'A' },
  { name: 'hello', text: 'hello world' },
  { name: 'pair url', text: pairUrl('Living Room') },
  { name: 'pair url, long name', text: pairUrl('Grandma’s bedroom TV upstairs, the one by the window', '10.100.200.250') },
  { name: 'pair url, unicode name', text: pairUrl('Café — día') },
  { name: 'pair url, 100-char name', text: pairUrl('x'.repeat(100)) },
];
for (let m = 0; m < 8; m++) cases.push({ name: `forced mask ${m}`, text: pairUrl('Den'), mask: m });
// Lengths that land in every version 1-15 at level M (byte capacities 14 ... 412).
for (const n of [14, 15, 26, 27, 42, 43, 62, 63, 84, 85, 106, 107, 122, 123, 152, 153, 180, 181, 213, 214, 251, 287, 331, 362, 412]) {
  let t = '';
  for (let i = 0; i < n; i++) t += String.fromCharCode(32 + Math.floor(rand() * 95));
  cases.push({ name: `random ${n} bytes`, text: t });
}
// brs resolves pkg:/ against a root and parses every XML file under it, so
// give it a clean root holding only the fixtures.
const brsRoot = path.join(outDir, 'root');
fs.rmSync(brsRoot, { recursive: true, force: true });
fs.mkdirSync(path.join(brsRoot, 'fixtures'), { recursive: true });
for (const f of ['messages.json', 'signing.json']) fs.copyFileSync(path.join(repo, 'packages', 'contracts', 'fixtures', f), path.join(brsRoot, 'fixtures', f));
fs.writeFileSync(path.join(brsRoot, 'fixtures', 'qr-cases.json'), JSON.stringify({ cases }));

// ---- run brs ------------------------------------------------------------------
const libDir = path.join(app, 'source', 'lib');
const pureLibs = fs.readdirSync(libDir).filter((f) => f.endsWith('.brs')).map((f) => path.join(libDir, f));
// appearance.brs reads the generated tokens (colours, primaries).
pureLibs.push(path.join(app, 'source', 'generated', 'tokens.brs'));
const testDir = path.join(__dirname, 'brs');
const tests = fs.readdirSync(testDir).filter((f) => f.endsWith('.brs')).map((f) => path.join(testDir, f));
const brs = require.resolve('brs/bin/cli.js');
let stdout;
const t0 = Date.now();
try {
  stdout = execFileSync(process.execPath, [brs, '--root', brsRoot, ...pureLibs, ...tests], { cwd: brsRoot, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
} catch (e) {
  console.error(e.stdout || '', e.stderr || '');
  console.error('brs run failed');
  process.exit(1);
}
const lines = stdout.split('\n');
let brsPass = 0;
let brsFail = 0;
let summary = null;
const qr = [];
const schemaChecks = [];
const hmacs = [];
const bodies = [];
let png = null;
for (const line of lines) {
  if (line.startsWith('PASS ')) brsPass++;
  else if (line.startsWith('FAIL ')) { brsFail++; failures.push(`brs: ${line.slice(5)}`); console.log(line); }
  else if (line.startsWith('SUMMARY ')) summary = line;
  else if (line.startsWith('QR ')) qr.push(JSON.parse(line.slice(3)));
  else if (line.startsWith('PNG ')) png = JSON.parse(line.slice(4));
  else if (line.startsWith('HMAC ')) hmacs.push(JSON.parse(line.slice(5)));
  else if (line.startsWith('BODY ')) bodies.push(JSON.parse(line.slice(5)));
  else if (line.startsWith('SCHEMA ')) {
    const rest = line.slice(7);
    const sp = rest.indexOf(' ');
    const type = rest.slice(0, sp);
    let json = rest.slice(sp + 1);
    let label = type;
    const end = json.lastIndexOf('}');
    if (end < json.length - 1) { label = json.slice(end + 2); json = json.slice(0, end + 1); }
    schemaChecks.push({ type, json, label });
  } else if (line.trim() && !line.startsWith('QR')) {
    // Interpreter errors and warnings surface here.
    if (/error|Error|ERROR/.test(line)) { brsFail++; failures.push(`brs output: ${line}`); console.log(line); }
  }
}
if (!summary) { console.log(stdout.split('\n').slice(-30).join('\n')); ok(false, 'brs suite ran to completion (no SUMMARY line)'); }
console.log(`brs: ${brsPass} passed, ${brsFail} failed (${Date.now() - t0} ms)`);

// ---- QR against npm qrcode -------------------------------------------------------
let qrMatched = 0;
for (const c of cases) {
  const mine = qr.find((q) => q.name === c.name);
  if (!mine || mine.error) { ok(false, `qr ${c.name}: no matrix from BrightScript`); continue; }
  const ref = QRCode.create([{ data: c.text, mode: 'byte' }], { errorCorrectionLevel: 'M', ...(c.mask !== undefined ? { maskPattern: c.mask } : {}) });
  const refBits = Array.from(ref.modules.data, (b) => (b ? '1' : '0')).join('');
  const same = mine.version === ref.version && mine.mask === ref.maskPattern && mine.bits === refBits;
  if (same) qrMatched++;
  ok(same, `qr ${c.name}: version ${mine.version}/${ref.version} mask ${mine.mask}/${ref.maskPattern} modules ${mine.bits === refBits ? 'equal' : 'differ'}`);
}
console.log(`qr: ${qrMatched}/${cases.length} matrices identical to npm qrcode (versions ${[...new Set(qr.map((q) => q.version))].sort((a, b) => a - b).join(',')})`);

// ---- PNG structure --------------------------------------------------------------
if (!png) ok(false, 'png: BrightScript produced a PNG');
else {
  const buf = Buffer.from(png.hex, 'hex');
  ok(buf.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])), 'png: signature');
  let off = 8;
  const chunks = [];
  while (off < buf.length) {
    const len = buf.readUInt32BE(off);
    const type = buf.subarray(off + 4, off + 8).toString('ascii');
    const data = buf.subarray(off + 8, off + 8 + len);
    const crc = buf.readUInt32BE(off + 8 + len);
    ok(zlib.crc32(buf.subarray(off + 4, off + 8 + len)) === crc, `png: ${type} CRC`);
    chunks.push({ type, data });
    off += 12 + len;
  }
  ok(chunks.map((c) => c.type).join() === 'IHDR,PLTE,IDAT,IEND', 'png: chunk order');
  const ihdr = chunks[0].data;
  const width = ihdr.readUInt32BE(0);
  ok(width === (png.size + 2 * png.quiet) * png.scale && ihdr.readUInt32BE(4) === width, 'png: dimensions');
  ok(ihdr[8] === 1 && ihdr[9] === 3, 'png: 1-bit palette');
  ok(chunks[1].data.toString('hex') === 'eeeeee121212', 'png: palette from tokens (inverseSurface, onInverseSurface)');
  let raw;
  try { raw = zlib.inflateSync(chunks[2].data); ok(true, 'png: zlib stream inflates (Adler-32 verified)'); } catch (e) { ok(false, `png: inflate ${e.message}`); }
  if (raw) {
    const ref = QRCode.create([{ data: 'castle://pair?r=rk-YJ00AB123456&h=192.168.1.40&p=47630&c=7K3M9QX2TA&n=Living%20Room', mode: 'byte' }], { errorCorrectionLevel: 'M' });
    const n = ref.modules.size;
    const rowBytes = Math.ceil(width / 8) + 1;
    let pixelsOk = raw.length === rowBytes * width;
    for (let y = 0; y < width && pixelsOk; y++) {
      if (raw[y * rowBytes] !== 0) pixelsOk = false;
      for (let x = 0; x < width && pixelsOk; x++) {
        const bit = (raw[y * rowBytes + 1 + (x >> 3)] >> (7 - (x & 7))) & 1;
        const mx = Math.floor(x / png.scale) - png.quiet;
        const my = Math.floor(y / png.scale) - png.quiet;
        const want = mx >= 0 && my >= 0 && mx < n && my < n ? ref.modules.get(my, mx) : 0;
        if (bit !== want) pixelsOk = false;
      }
    }
    ok(pixelsOk, 'png: every pixel matches the reference QR with quiet zone');
  }
}

// ---- Schema: status and info JSON the channel builds ----------------------------------
const Ajv2020 = require('ajv/dist/2020');
const schema = JSON.parse(fs.readFileSync(path.join(repo, 'packages', 'contracts', 'schema', 'crp-v1.schema.json'), 'utf8'));
const ajv = new Ajv2020({ allErrors: true, strict: false });
ajv.addSchema(schema);
for (const s of schemaChecks) {
  const v = ajv.getSchema(`${schema.$id}#/$defs/${s.type}`);
  let value;
  try { value = JSON.parse(s.json); } catch { ok(false, `schema ${s.type} ${s.label}: JSON parses`); continue; }
  const valid = v(value);
  ok(valid, `schema ${s.type} ${s.label}${valid ? '' : ': ' + ajv.errorsText(v.errors)}`);
}
ok(schemaChecks.length >= 10, `schema: ${schemaChecks.length} channel-built messages checked`);

// ---- Signing: HMAC over the BrightScript canonical strings ---------------------------------
const signing = JSON.parse(fs.readFileSync(path.join(repo, 'packages', 'contracts', 'fixtures', 'signing.json'), 'utf8'));
const key = Buffer.from(signing.secret, 'base64url');
for (const h of hmacs) ok(crypto.createHmac('sha256', key).update(h.canonical.replace(/\\n/g, '\n'), 'utf8').digest('hex') === h.signature, `signing: HMAC of BrightScript canonical string, ${h.name}`);
for (const b of bodies) ok(crypto.createHash('sha256').update(Buffer.from(b.hex, 'hex')).digest('hex') === b.sha, `signing: SHA-256 of BrightScript UTF-8 body bytes, ${b.name}`);
ok(hmacs.length === signing.vectors.length, 'signing: every vector checked');

const total = pass + fail;
console.log(`node checks: ${pass} passed, ${fail} failed`);
console.log(`TOTAL: ${brsPass + pass} passed, ${brsFail + fail} failed`);
if (brsFail + fail > 0) {
  console.log('\nFailures:\n  ' + failures.join('\n  '));
  process.exit(1);
}
void total;
