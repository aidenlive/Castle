// Facts rendered on more than one page live here once. Sources: docs/product/spec.md (Receivers),
// docs/research/protocols.md, ADR 0004, ADR 0006, ADR 0007.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { root } from './config.mjs';
import { mdText } from './util.mjs';

// support: yes | no | partial | pending. text: the word shown next to the symbol.
export const receivers = [
  {
    id: 'roku',
    kind: 'roku',
    kindLabel: 'Roku',
    name: 'Roku with the Castle channel',
    examples: 'Roku players and Roku TVs',
    protocol: 'CRP',
    android: ['yes', 'Yes'],
    ios: ['yes', 'Yes'],
    queue: ['yes', 'Yes'],
    seek: ['yes', 'Yes'],
    status: ['yes', 'Live'],
    pairing: 'Once, by 4-digit PIN or QR code',
  },
  {
    id: 'roku-plain',
    kind: 'roku',
    kindLabel: 'Roku',
    name: 'Roku without the Castle channel',
    examples: 'Any Roku before the channel is installed',
    protocol: 'ECP (launch only)',
    android: ['partial', 'Listed'],
    ios: ['partial', 'Listed'],
    queue: ['no', 'No'],
    seek: ['no', 'No'],
    status: ['no', 'No'],
    pairing: 'Install the channel first',
  },
  {
    id: 'cast',
    kind: 'cast',
    kindLabel: 'Google Cast',
    name: 'Google Cast',
    examples: 'Chromecast, Google TV, Android TV, Cast-enabled TVs',
    protocol: 'Google Cast',
    android: ['yes', 'Yes'],
    ios: ['yes', 'Yes'],
    queue: ['yes', 'Cast queue'],
    seek: ['yes', 'Yes'],
    status: ['yes', 'Live'],
    pairing: 'None',
  },
  {
    id: 'airplay',
    kind: 'airplay',
    kindLabel: 'AirPlay',
    name: 'AirPlay',
    examples: 'Apple TV, AirPlay 2 TVs from LG, Samsung, Sony, Vizio, Roku 4K',
    protocol: 'AirPlay',
    android: ['no', 'No'],
    ios: ['yes', 'Yes'],
    queue: ['yes', 'App-side'],
    seek: ['yes', 'Yes'],
    status: ['yes', 'Live'],
    pairing: 'Handled by iOS',
  },
  {
    id: 'dlna',
    kind: 'dlna',
    kindLabel: 'DLNA',
    name: 'DLNA renderers',
    examples: 'Many Samsung, LG, Sony and Philips TVs, Xbox, Kodi',
    protocol: 'UPnP AV / DLNA',
    android: ['yes', 'Yes'],
    ios: ['pending', 'Needs entitlement'],
    queue: ['yes', 'App-side'],
    seek: ['partial', 'Model-dependent'],
    status: ['partial', 'Polled'],
    pairing: 'None',
  },
];

// The CRP endpoints, parsed from the protocol page so the list is never restated by hand.
export function crpEndpoints() {
  const md = readFileSync(join(root, 'docs/protocol/crp-v1.md'), 'utf8');
  const lines = md.split('\n');
  const found = new Map();
  // "Every endpoint except `info`, `pair/start` and `pair/confirm` must be signed."
  const ex = /Every endpoint except (.+?) must be signed/.exec(md);
  const unsigned = new Set(ex ? [...ex[1].matchAll(/`([^`]+)`/g)].map((x) => x[1]) : []);
  const re = /`(GET|POST|PUT|PATCH|DELETE) (\/crp\/v1\/[^`?\s]*)[^`]*`/;
  for (let i = 0; i < lines.length; i++) {
    const m = re.exec(lines[i]);
    if (!m) continue;
    const key = `${m[1]} ${m[2]}`;
    if (found.has(key)) continue;
    let text, before = '';
    if (/^#{2,4} /.test(lines[i])) {
      // Heading form: the paragraph that follows.
      let j = i + 1;
      while (j < lines.length && !lines[j].trim()) j++;
      text = lines[j] || '';
    } else {
      const line = lines[i].replace(/^\s*(\d+\.|[-*])\s+/, '');
      before = mdText(line.slice(0, line.indexOf(m[0])));
      text = line.slice(line.indexOf(m[0]) + m[0].length).replace(/^[\s,.:]+/, '');
    }
    let sentences = (mdText(text).match(/[^.]+(\.|$)/g) || []).map((x) => x.trim()).filter(Boolean);
    sentences = sentences.filter((x) => !/^(signed|unauthenticated)\.?$/i.test(x) && !/^with\b/i.test(x));
    let summary = sentences[0];
    if (!summary) {
      // The call is the end of its line: the next numbered step says what the receiver does.
      const nextLine = mdText((lines[i + 1] || '').replace(/^\s*\d+\.\s+/, ''));
      summary = (nextLine.match(/[^.]+\./) || [before])[0].trim();
    }
    summary = summary.charAt(0).toUpperCase() + summary.slice(1);
    const name = m[2].replace('/crp/v1/', '');
    const signed = !unsigned.has(name);
    found.set(key, { method: m[1], path: m[2], summary, signed });
  }
  return [...found.values()];
}
