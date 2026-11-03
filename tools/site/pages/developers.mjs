// public/developers/index.html: CRP overview, conformance, adding a receiver. Facts are parsed from
// the docs where they are written (endpoints from crp-v1.md, the adapter interface from architecture.md).
import { sectionHead, button, a, table, pageHead } from '../lib/parts.mjs';
import { rel as relOut } from '../lib/util.mjs';

export default function developers({ P, esc, docPath, endpoints, read, exists, docs }) {
  const descOf = (s) => (docs.find((d) => d.src === s) || {}).description || '';
  const out = P.developers;
  const spec = docPath('docs/protocol/crp-v1.md');
  const arch = read('docs/architecture.md');
  const adapter = (/```\n(interface ReceiverAdapter[\s\S]*?)```/.exec(arch) || [, ''])[1].trimEnd();
  const rows = endpoints.map((e) => [`<code>${e.method}</code>&nbsp;<code>${esc(e.path)}</code>`, e.signed ? 'Signed' : 'Open', esc(e.summary)]);
  const facts = [
    ['Transport', 'HTTP/1.1, JSON bodies up to 64 KiB, port <code>47630</code>, base path <code>/crp/v1</code>'],
    ['Discovery', 'SSDP <code>urn:castle-cast:service:receiver:1</code>, unicast M-SEARCH, a /24 sweep, optional mDNS <code>_castle._tcp</code>, QR code'],
    ['Pairing', '4-digit PIN or single-use QR code; yields a 32-byte secret'],
    ['Signing', 'HMAC-SHA256 over method, path, timestamp and body hash; 120 s window; replays rejected'],
    ['Status', 'Long-poll <code>GET /status?since=&amp;waitMs=</code>; no other event channel'],
  ];
  const guides = [
    ['docs/architecture.md', 'Architecture'],
    ['docs/guides/local-development.md', 'Local development'],
    ['docs/guides/hardware-testing.md', 'Hardware testing'],
    ['docs/decisions/0005-crp-transport.md', 'Why CRP is HTTP and long-poll'],
  ].filter(([s]) => exists(s));
  const main = `${pageHead('Developers', 'Castle’s phones talk to receivers through adapters, one per protocol. The Castle Receiver Protocol is the open one: implement it on a device and every Castle phone can cast to it, with no new app release.', `<div class="actions">${button(out, spec, 'Spec', { primary: true })}${button(out, P.schema, 'Schema')}</div>`)}
<section class="frame section-tight" aria-labelledby="crp">
  ${sectionHead(1, 'Castle Receiver Protocol v1', 'crp', `Stable for v1 development and frozen at the first public release. Within v1, fields and commands are only added. The ${a(out, P.schema, 'JSON Schema')} wins wherever it and the ${a(out, spec, 'specification')} disagree.`)}
  <dl class="facts facts-wide">${facts.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('')}</dl>
  ${table('CRP v1 endpoints', ['Endpoint', 'Auth', 'Does'], rows)}
  <p class="after-table">Commands (<code>load</code>, <code>seek</code>, <code>queueAdd</code> and the rest), media items and error codes are in the ${a(out, `${spec}#6-commands`, 'specification')}. Message fixtures and signing test vectors are in <code>packages/contracts/fixtures/</code>.</p>
</section>
<section class="frame section-tight" aria-labelledby="conformance">
  ${sectionHead(2, 'Conformance runner', 'conformance', 'The reference receiver in <code>packages/sim</code> also drives any CRP receiver through pairing, signing, every command and every error case. A receiver build passes it before release.')}
  <pre class="code" tabindex="0" aria-label="Run the conformance checks"><code>cd packages/sim
npm ci
node bin/castle-sim.mjs conformance --host &lt;receiver-ip&gt;
# Type the PIN the TV shows. Exit code 0 means every check passed.</code></pre>
  <p class="after-table">Run <code>make sim</code> for a reference receiver to cast to while you build a sender. ${exists('docs/guides/hardware-testing.md') ? `Offline options and the device matrix are in ${a(out, docPath('docs/guides/hardware-testing.md'), 'hardware testing')}.` : ''}</p>
</section>
<section class="frame section-tight" aria-labelledby="add">
  ${sectionHead(3, 'Add a receiver', 'add')}
  <div class="grid grid-2">
    <div class="card route">
      <h3>Implement CRP on the device</h3>
      <p>For a device you can program: a TV app, a desktop player, a smart-TV web app.</p>
      <ol>
        <li>Answer <code>GET /crp/v1/info</code> with your capabilities, and SSDP M-SEARCH, unicast included.</li>
        <li>Show a PIN and a <code>castle://pair</code> QR code; store paired senders.</li>
        <li>Verify signatures and the replay window on every other call.</li>
        <li>Apply commands and serve long-poll status.</li>
        <li>Pass the conformance runner.</li>
      </ol>
      <p>Phones need no change: they already speak CRP.</p>
    </div>
    <div class="card route">
      <h3>Add a sender adapter</h3>
      <p>For a protocol the phones do not speak yet, on a device you cannot program.</p>
      <ol>
        <li>Implement <code>ReceiverAdapter</code> in both apps, Kotlin and Swift, under the same module names.</li>
        <li>Translate to and from the CRP <code>MediaItem</code> and <code>Status</code> shapes, which are the apps’ internal model.</li>
        <li>Report what the receiver cannot do in <code>capabilities</code>; the session fills gaps or hides controls.</li>
        <li>Add its discovery method and an identity key so the device merges into one row.</li>
        <li>Record an ADR and update the compatibility tables.</li>
      </ol>
    </div>
  </div>
  <pre class="code" tabindex="0" aria-label="The adapter interface, from the architecture page"><code>${esc(adapter)}</code></pre>
  <p class="after-table">From ${a(out, `${docPath('docs/architecture.md')}#adapter-interface`, 'the architecture page')}.</p>
</section>
<section class="frame section-tight" aria-labelledby="more">
  ${sectionHead(4, 'Reference', 'more')}
  <ul class="grid grid-3 plain">
    <li><a class="card list-card" href="${esc(relOut(out, P.design))}"><span class="list-card-title">Design kit</span><span class="list-card-text">Colours in both themes, type roles, space and radius from the shared tokens.</span></a></li>
    <li><a class="card list-card" href="${esc(relOut(out, P.system))}"><span class="list-card-title">System graph</span><span class="list-card-text">Senders, protocols, receivers and packages, and what each uses.</span></a></li>
    <li><a class="card list-card" href="${esc(relOut(out, P.llm))}"><span class="list-card-title">llm.txt</span><span class="list-card-text">Every page and the CRP endpoints in one plain-text file for tools and agents.</span></a></li>
    ${guides.map(([s, t]) => `<li><a class="card list-card" href="${esc(relOut(out, docPath(s)))}"><span class="list-card-title">${t}</span><span class="list-card-text">${esc(descOf(s))}</span></a></li>`).join('')}
  </ul>
</section>`;
  return { out, title: 'Developers', description: 'The Castle Receiver Protocol: endpoints, pairing and signing, the conformance runner, and how to add a receiver to Castle.', section: 'developers', main };
}
