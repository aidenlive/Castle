// Shared CRP helpers: schema validation, signing, base32 codes. Used by the
// reference receiver and the conformance runner.
import { readFileSync } from 'node:fs';
import { createHash, createHmac, randomBytes, randomInt } from 'node:crypto';
import Ajv2020 from 'ajv/dist/2020.js';

const schemaUrl = new URL('../../contracts/schema/crp-v1.schema.json', import.meta.url);
export const schema = JSON.parse(readFileSync(schemaUrl, 'utf8'));

const ajv = new Ajv2020({ allErrors: true, strict: false });
ajv.addSchema(schema);

/** Returns null when `value` is a valid `type`, else a short reason with the failing path. */
export function check(type, value) {
  const validate = ajv.getSchema(`${schema.$id}#/$defs/${type}`);
  if (!validate) throw new Error(`unknown CRP type ${type}`);
  if (validate(value)) return null;
  const e = validate.errors[0];
  return { field: e.instancePath.replace(/^\//, '').replace(/\//g, '.') || '(root)', message: `${e.instancePath || 'body'} ${e.message}` };
}

export const sha256hex = (buf) => createHash('sha256').update(buf).digest('hex');

export function canonical(method, path, timestamp, body) {
  return [method.toUpperCase(), path, String(timestamp), sha256hex(body ?? Buffer.alloc(0))].join('\n');
}

export function sign(secretB64url, method, path, timestamp, body) {
  const key = Buffer.from(secretB64url, 'base64url');
  return createHmac('sha256', key).update(canonical(method, path, timestamp, body), 'utf8').digest('hex');
}

export const newSecret = () => randomBytes(32).toString('base64url');
export const newToken = (bytes = 16) => randomBytes(bytes).toString('hex');
export const newPin = () => String(randomInt(0, 10000)).padStart(4, '0');

const CROCKFORD = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
export const newCode = () => Array.from(randomBytes(10), (b) => CROCKFORD[b & 31]).join('');
