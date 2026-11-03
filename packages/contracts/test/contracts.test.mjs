// Validates every fixture against the CRP v1 schema and checks the signing vectors.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash, createHmac } from 'node:crypto';
import Ajv2020 from 'ajv/dist/2020.js';

const read = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url), 'utf8'));
const schema = read('../schema/crp-v1.schema.json');
const { cases } = read('../fixtures/messages.json');
const signing = read('../fixtures/signing.json');

const ajv = new Ajv2020({ allErrors: true, strict: false });
ajv.addSchema(schema);
const validator = (type) => ajv.getSchema(`${schema.$id}#/$defs/${type}`);

test('schema compiles', () => {
  for (const name of Object.keys(schema.$defs)) assert.ok(validator(name), name);
});

for (const c of cases) {
  test(`${c.type}: ${c.name} is ${c.valid ? 'accepted' : 'rejected'}`, () => {
    const validate = validator(c.type);
    assert.ok(validate, `unknown type ${c.type}`);
    const ok = validate(c.message);
    assert.equal(ok, c.valid, JSON.stringify(validate.errors));
  });
}

test('every $defs message type has at least one valid fixture', () => {
  const messageTypes = ['Info', 'PairStartRequest', 'PairStartResponse', 'PairConfirmRequest', 'PairConfirmResponse', 'MediaItem', 'Status', 'Command', 'CommandResult', 'ErrorBody'];
  for (const t of messageTypes) assert.ok(cases.some((c) => c.type === t && c.valid), t);
});

for (const v of signing.vectors) {
  test(`signing: ${v.name}`, () => {
    const secret = Buffer.from(signing.secret, 'base64url');
    assert.equal(secret.toString('hex'), signing.secretHex);
    assert.equal(createHash('sha256').update(Buffer.from(v.body, 'utf8')).digest('hex'), v.bodySha256);
    assert.equal([v.method, v.path, v.timestamp, v.bodySha256].join('\n'), v.canonical);
    assert.equal(createHmac('sha256', secret).update(v.canonical, 'utf8').digest('hex'), v.signature);
  });
}
