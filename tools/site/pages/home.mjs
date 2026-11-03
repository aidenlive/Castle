// public/index.html: the landing page. Value first, then how it works, receivers, privacy, developers.
import { sectionHead, pill, kind, button, a, table } from '../lib/parts.mjs';
import { artHero, artDiscover, artConnect, artPlay } from '../lib/art.mjs';

export default function home({ P, site, esc, docPath, receivers, endpoints }) {
  const out = P.home;
  const steps = [
    ['Discover', artDiscover(), 'Open Castle and the device list is the first screen. TVs appear as they answer, sorted into <strong>Ready</strong> and <strong>Nearby</strong>. A TV that speaks several protocols is listed once.'],
    ['Connect', artConnect(), 'Tap a TV. Google Cast, AirPlay and DLNA TVs connect at once. A Roku shows a 4-digit PIN to type once, or a QR code to scan with the camera.'],
    ['Play', artPlay(), 'Choose photos, files or a link. Castle checks each item against what the TV can decode and names the reason when it can’t. Controls follow you to the lock screen.'],
  ];
  const rows = receivers
    .filter((r) => r.id !== 'roku-plain')
    .map((r) => [`${kind(r.kind, r.kindLabel)}<span class="cell-sub">${esc(r.examples)}</span>`, pill(r.android), pill(r.ios), pill(r.queue)]);

  const main = `
<section class="frame hero" aria-labelledby="hero-title">
  <div class="hero-copy">
    <p class="eyebrow"><span class="badge">v${site.version}</span> ${esc(site.statusLine)}</p>
    <h1 id="hero-title" class="display">Cast from any phone to any TV in your home.</h1>
    <p class="lead">Castle finds the TVs on your Wi-Fi (Roku, Chromecast and Google TV, Apple TV, and DLNA smart TVs) and plays your photos, videos and web streams on them from an Android phone or an iPhone. There is no account and no ads, and nothing you cast leaves your home network.</p>
    <div class="actions">${button(out, P.download, 'Start', { primary: true })}${button(out, P.docs, 'Docs')}</div>
  </div>
  <div class="hero-art">${artHero()}</div>
</section>

<section class="frame section" aria-labelledby="how">
  ${sectionHead(1, 'How it works', 'how', 'Three steps from opening the app to the first frame on the TV. The target is under 15 seconds for a TV you have used before.')}
  <ol class="steps">
    ${steps.map(([t, art, body]) => `<li class="card step"><div class="step-art">${art}</div><h3>${t}</h3><p>${body}</p></li>`).join('\n    ')}
  </ol>
</section>

<section class="frame section" aria-labelledby="receivers">
  ${sectionHead(2, 'Supported TVs', 'receivers', 'Every receiver family in one list, from either phone. Where a platform can’t do something, Castle says so instead of failing quietly.')}
  ${table('Receivers Castle supports, by phone', ['Receiver', 'Android', 'iPhone &amp; iPad', 'Queue'], rows)}
  <p class="after-table">A Roku without the Castle channel is listed with <strong>Get Castle for Roku</strong>. ${a(out, P.devices, 'See every receiver, feature and known limit')}.</p>
</section>

<section class="frame section" aria-labelledby="privacy">
  ${sectionHead(3, 'Nothing leaves your network', 'privacy')}
  <div class="grid grid-3">
    <div class="card fact"><h3>No account, no tracking</h3><p>No sign-in, no analytics, no ads and no Castle server. There is nowhere for your data to go.</p></div>
    <div class="card fact"><h3>Secrets stay on two devices</h3><p>Pairing a Roku creates a secret kept only in the phone’s secure storage and on that TV. Every command after pairing is signed with it.</p></div>
    <div class="card fact"><h3>Media goes the short way</h3><p>The TV fetches web links straight from the site. Files from your phone are served to the TV over your Wi-Fi, at addresses that expire with the session.</p></div>
  </div>
  <p class="after-table">${a(out, P.privacy, 'Read the privacy policy')}.</p>
</section>

<section class="frame section" aria-labelledby="developers">
  ${sectionHead(4, 'For developers: an open receiver protocol', 'developers')}
  <div class="split">
    <div class="prose">
      <p>The Castle Receiver Protocol (CRP) is how the phone apps talk to the Castle channel on Roku: HTTP/1.1 and JSON on port 47630, pairing by PIN or QR code, HMAC-SHA256 signed requests and long-poll status. Any device that can listen on TCP can become a Castle receiver without a new phone release.</p>
      <p>The JSON Schema is the source of truth, and a conformance runner checks a receiver against it.</p>
      <div class="actions">${button(out, P.developers, 'Developers')}${button(out, docPath('docs/protocol/crp-v1.md'), 'Spec')}</div>
    </div>
    <pre class="code" tabindex="0" aria-label="CRP v1 endpoints"><code>${endpoints.map((e) => `${e.method.padEnd(6)} ${e.path}`).join('\n')}</code></pre>
  </div>
</section>
`;
  return { out, title: 'Castle: universal casting for phones and TVs', description: 'Castle plays photos, videos and web streams from Android and iPhone on Roku, Google Cast, AirPlay and DLNA TVs. No account, no ads, nothing leaves your network.', section: 'home', main, bodyClass: 'page-home' };
}
