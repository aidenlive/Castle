// Site-wide facts. Name, purpose and version come from station.json so they are stated once.
import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

export const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const station = JSON.parse(readFileSync(join(root, 'station.json'), 'utf8'));

export const site = {
  name: station.name,
  purpose: station.purpose,
  version: station.version,
  status: 'In development',
  statusLine: 'In development. No store releases yet.',
  // The copyright year in LICENSE; fixed text, so the build never reads the clock.
  year: (readFileSync(join(root, 'LICENSE'), 'utf8').match(/\b(20\d\d)\b/) || [, '2026'])[1],
  repo: 'https://github.com/aidenlive/Castle',
  issues: 'https://github.com/aidenlive/Castle/issues',
  newIssue: 'https://github.com/aidenlive/Castle/issues/new',
  licence: 'All rights reserved, licence pending',
};

// Every page of the site, as repo-relative output paths.
export const P = {
  rootIndex: 'index.html',
  home: 'public/index.html',
  download: 'public/download/index.html',
  devices: 'public/devices/index.html',
  docs: 'public/docs/index.html',
  developers: 'public/developers/index.html',
  support: 'public/support/index.html',
  releases: 'public/releases/index.html',
  privacy: 'public/privacy/index.html',
  terms: 'public/terms/index.html',
  design: 'public/design/index.html',
  system: 'public/system/index.html',
  search: 'public/search/index.html',
  llm: 'public/llm.txt',
  schema: 'public/docs/crp-v1.schema.json',
  css: 'public/assets/site.css',
  tokens: 'public/design/tokens.css',
  js: 'public/assets/site.js',
  mark: 'public/assets/castle-mark.svg',
  favicon: 'public/assets/favicon.svg',
};

// Docs pages by source path (filled by build.mjs); helpers read it to link into the docs.
export const doc = (src) => `public/docs/${src.replace(/^docs\//, '').replace(/\.md$/, '.html')}`;
