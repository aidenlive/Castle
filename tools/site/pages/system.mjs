// public/system/index.html: the system graph. Senders → protocols → receivers, and which packages
// each part uses. Source: docs/architecture.md (Boundaries) and ADR 0002, ADR 0004, ADR 0007.
import { sectionHead, a, pageHead, table } from '../lib/parts.mjs';

const W = 1000;
const NODE = {
  // id: [label, sublabel, class, x, y, w, h]
  android: ['Android app', 'Kotlin · Compose', 'g-sender', 20, 120, 210, 72],
  ios: ['iPhone & iPad app', 'Swift · SwiftUI', 'g-sender', 20, 290, 210, 72],
  crp: ['CRP v1', 'HTTP + JSON, :47630', 'g-proto g-crp', 400, 80, 210, 52],
  cast: ['Google Cast', 'Cast SDK', 'g-proto g-cast', 400, 152, 210, 52],
  airplay: ['AirPlay', 'AVFoundation', 'g-proto g-airplay', 400, 224, 210, 52],
  dlna: ['UPnP AV / DLNA', 'SOAP, polled', 'g-proto g-dlna', 400, 296, 210, 52],
  ecp: ['Roku ECP', 'find and launch only', 'g-proto g-ecp', 400, 368, 210, 52],
  rokuch: ['Castle channel on Roku', 'apps/roku', 'g-recv', 760, 80, 220, 52],
  chromecast: ['Chromecast, Google TV', 'Default Media Receiver', 'g-recv', 760, 152, 220, 52],
  appletv: ['Apple TV, AirPlay TVs', 'system AirPlay stack', 'g-recv', 760, 224, 220, 52],
  dlnatv: ['DLNA TVs', 'the TV’s renderer', 'g-recv', 760, 296, 220, 52],
  rokuos: ['Roku OS', 'port 8060', 'g-recv', 760, 368, 220, 52],
  p_android: ['apps/android', '', 'g-app', 20, 500, 168, 48],
  p_ios: ['apps/ios', '', 'g-app', 218, 500, 168, 48],
  p_roku: ['apps/roku', '', 'g-app', 416, 500, 168, 48],
  p_sim: ['packages/sim', 'reference receiver', 'g-app', 614, 500, 168, 48],
  p_site: ['public/', 'this site', 'g-app', 812, 500, 168, 48],
  contracts: ['packages/contracts', 'CRP schema · fixtures · vectors', 'g-pkg', 150, 620, 300, 52],
  design: ['packages/design', 'tokens.json', 'g-pkg', 560, 620, 300, 52],
};
// [from, to, dashed?, note]
const EDGES = [
  ['android', 'crp'], ['android', 'cast'], ['android', 'dlna'], ['android', 'ecp'],
  ['ios', 'crp'], ['ios', 'cast'], ['ios', 'airplay'], ['ios', 'dlna', true, 'with the multicast entitlement'], ['ios', 'ecp'],
  ['crp', 'rokuch'], ['cast', 'chromecast'], ['airplay', 'appletv'], ['dlna', 'dlnatv'], ['ecp', 'rokuos'],
  ['p_android', 'contracts'], ['p_android', 'design'], ['p_ios', 'contracts'], ['p_ios', 'design'],
  ['p_roku', 'contracts'], ['p_roku', 'design'], ['p_sim', 'contracts'], ['p_site', 'design'],
];

const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');

function svg() {
  const nodes = Object.entries(NODE)
    .map(([id, [l, sub, cls, x, y, w, h]]) => {
      const cy = y + h / 2;
      return `<g class="g-node ${cls}"><rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${h > 50 ? 12 : 10}"/>` +
        (sub ? `<text class="g-label" x="${x + 16}" y="${cy - 3}">${esc(l)}</text><text class="g-sub" x="${x + 16}" y="${cy + 15}">${esc(sub)}</text>` : `<text class="g-label" x="${x + 16}" y="${cy + 5}">${esc(l)}</text>`) +
        '</g>';
    })
    .join('\n');
  // Spread arrival points along each target's edge so arrows stay readable.
  const incoming = {};
  EDGES.forEach(([, to]) => (incoming[to] = (incoming[to] || 0) + 1));
  const seen = {};
  const edges = EDGES.map(([from, to, dashed]) => {
    const [, , , fx, fy, fw, fh] = NODE[from];
    const [, , , tx, ty, tw, th] = NODE[to];
    const k = (seen[to] = (seen[to] || 0) + 1);
    const n = incoming[to];
    let d;
    if (fy >= 480) {
      // package band: bottom of the user to the top of the package
      const x1 = fx + fw / 2, y1 = fy + fh, x2 = tx + (tw * k) / (n + 1), y2 = ty - 2;
      d = `M${x1} ${y1}C${x1} ${y1 + 36} ${x2} ${y2 - 36} ${x2} ${y2}`;
    } else {
      const x1 = fx + fw, y1 = fy + fh / 2 + (n > 1 && fx > 300 ? 0 : 0), x2 = tx - 2, y2 = ty + (th * k) / (n + 1);
      const mx = (x1 + x2) / 2;
      d = `M${x1} ${y1}C${mx} ${y1} ${mx} ${y2} ${x2} ${y2}`;
    }
    return `<path class="g-edge${dashed ? ' g-edge-dashed' : ''}" d="${d}" marker-end="url(#g-arrow)"/>`;
  }).join('\n');
  const heads = [['Senders', 20, 64], ['Protocols', 400, 64], ['Receivers', 760, 64]].map(([t, x, y]) => `<text class="g-col" x="${x}" y="${y}">${t}</text>`).join('');
  return `<svg class="graph" viewBox="0 0 ${W} 700" role="img" aria-labelledby="graph-title graph-desc">
<title id="graph-title">Castle system graph</title>
<desc id="graph-desc">The Android and iPhone apps use CRP, Google Cast, DLNA and Roku ECP; the iPhone app also uses AirPlay, and uses DLNA only with Apple's multicast entitlement. Each protocol reaches one receiver family. The apps, the reference receiver and the site use the contracts and design packages. The table below lists every arrow.</desc>
<defs><marker id="g-arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path class="g-arrowhead" d="M0 0L10 5L0 10Z"/></marker></defs>
<text class="g-band" x="20" y="28">Casting path</text>${heads}
<text class="g-band" x="20" y="476">Build-time: shared packages</text>
${edges}
${nodes}
</svg>`;
}

export default function system({ P, docPath }) {
  const out = P.system;
  const label = (id) => esc(NODE[id][0]);
  const rows = Object.keys(NODE)
    .map((id) => [id, EDGES.filter(([f]) => f === id)])
    .filter(([, e]) => e.length)
    .map(([id, e]) => [label(id), e.map(([, t, , note]) => label(t) + (note ? ` (${note})` : '')).join(', ')]);
  const legend = [
    ['g-sender', 'Sender app on the phone'],
    ['g-proto g-crp', 'Protocol, coloured by receiver category'],
    ['g-recv', 'Receiver'],
    ['g-app', 'Code in this repository'],
    ['g-pkg', 'Shared package'],
  ];
  const main = `${pageHead('System', `How Castle’s parts connect. An arrow points from a part to what it uses. The apps share contracts and tokens, not code; ${a(out, docPath('docs/architecture.md'), 'the architecture page')} explains each module.`)}
<section class="frame section-tight" aria-labelledby="graph">
  ${sectionHead(1, 'Graph', 'graph')}
  <figure class="figure">
    <div class="figure-scroll" tabindex="0" role="region" aria-label="System graph, scrolls sideways on small screens">${svg()}</div>
    <figcaption>
      <ul class="legend plain">${legend.map(([c, t]) => `<li><svg class="legend-swatch" viewBox="0 0 20 14" aria-hidden="true"><rect class="g-node ${c}" x="1" y="1" width="18" height="12" rx="3"/></svg>${t}</li>`).join('')}
        <li><svg class="legend-swatch" viewBox="0 0 28 14" aria-hidden="true"><path class="g-edge" d="M1 7H22" marker-end="url(#g-arrow)"/></svg>Uses</li>
        <li><svg class="legend-swatch" viewBox="0 0 28 14" aria-hidden="true"><path class="g-edge g-edge-dashed" d="M1 7H22" marker-end="url(#g-arrow)"/></svg>Uses only when a platform permission is granted</li>
      </ul>
    </figcaption>
  </figure>
</section>
<section class="frame section-tight" aria-labelledby="edges">
  ${sectionHead(2, 'Every arrow', 'edges', 'The graph as a list.')}
  ${table('What each part uses', ['Part', 'Uses'], rows)}
  <p class="after-table">Why each line exists: ${a(out, docPath('docs/decisions/0002-repository-shape.md'), 'repository shape')}, ${a(out, docPath('docs/decisions/0004-airplay-ios-only.md'), 'AirPlay on iOS only')}, ${a(out, docPath('docs/decisions/0006-roku-ecp-launch-only.md'), 'ECP for launch only')}, ${a(out, docPath('docs/decisions/0007-discovery-strategy.md'), 'discovery')}.</p>
</section>`;
  return { out, title: 'System', description: 'The Castle system graph: sender apps, protocols, receivers and shared packages, and what each part uses.', section: 'developers', main };
}
