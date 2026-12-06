// public/index.html: the landing page. The product first: the apps in their three looks on a phone and
// a TV, the colour choice live on the page, Find video, the Roku channel; then receivers, privacy, developers.
import { sectionHead, pill, kind, button, a, table } from '../lib/parts.mjs';
import { screens as S, demo, phone, tv } from '../lib/mockups.mjs';

const LOOKS = [
  {
    id: 'cinema',
    name: 'Cinema',
    tag: 'The default',
    lead: 'Dark and lit by what’s playing. The TV you cast to shows what’s on it, and Now Playing glows with the colours of the video.',
    home: S.cinemaHome,
    np: S.cinemaNowPlaying,
    alt: ['Cinema home: a large “Choose a screen” title, the Living Room Roku as a card showing Beach, July, and Bedroom, Studio and Sony TVs below.', 'Cinema Now Playing: the video’s artwork full size over a soft blurred copy of itself, a scrubber at 8:24, and large white controls.'],
  },
  {
    id: 'signal',
    name: 'Signal',
    tag: 'The cast is the interface',
    lead: 'Your TVs sit on rings that spread out from your phone. Tap one and send it; progress runs around the artwork.',
    home: S.signalHome,
    np: S.signalNowPlaying,
    alt: ['Signal home: TVs placed on rings around the phone, Living Room highlighted, a card at the bottom with a Cast button.', 'Signal Now Playing: round artwork with progress drawn as a ring around it, and round controls below.'],
  },
  {
    id: 'gallery',
    name: 'Gallery',
    tag: 'Quiet and typographic',
    lead: 'Paper, big type and hairlines. Numbered screens, controls set as words, and the picture given the room.',
    home: S.galleryHome,
    np: S.galleryNowPlaying,
    alt: ['Gallery home: a large “Screens” title and four numbered rows, each with its receiver type.', 'Gallery Now Playing: the artwork across the top, a large title, a hairline scrubber, and controls written as words.'],
  },
];

export default function home({ P, site, esc, docPath, receivers, endpoints, tokens }) {
  const out = P.home;
  const families = tokens.json.primary.options;
  const rows = receivers
    .filter((r) => r.id !== 'roku-plain')
    .map((r) => [`${kind(r.kind, r.kindLabel)}<span class="cell-sub">${esc(r.examples)}</span>`, pill(r.android), pill(r.ios), pill(r.queue)]);

  const tabs = LOOKS.map((l, i) => `<button type="button" role="tab" class="look-tab" id="tab-${l.id}" aria-controls="look-${l.id}" aria-selected="${i === 0}" tabindex="${i === 0 ? 0 : -1}"><span class="look-tab-head"><span class="look-tab-name">${l.name}</span><span class="look-tab-tag">${l.tag}</span></span><span class="look-tab-lead">${l.lead}</span></button>`).join('');
  const panels = LOOKS.map((l) => `<div class="look-panel" role="tabpanel" id="look-${l.id}" aria-labelledby="tab-${l.id}" data-look-panel>
      <h3 class="look-panel-title">${l.name}</h3>
      <div class="look-devices">${phone(l.home(), l.alt[0])}${phone(l.np(), l.alt[1], 'm-phone-offset')}</div>
    </div>`).join('');
  const swatches = families.map((f) => `<button type="button" role="radio" class="swatch-button" data-primary-choice="${f}" aria-checked="${f === tokens.json.primary.default}" aria-label="${f[0].toUpperCase() + f.slice(1)}" style="--swatch: var(--${f}-500)"><span aria-hidden="true"></span></button>`).join('');

  const main = `
<section class="stage theme-dark hero-stage" aria-labelledby="hero-title">
  <span class="stage-glow stage-glow-a" aria-hidden="true"></span><span class="stage-glow stage-glow-b" aria-hidden="true"></span>
  <div class="frame hero-grid">
    <div class="hero-copy">
      <p class="eyebrow" data-reveal><span class="badge">v${site.version}</span> ${esc(site.statusLine)}</p>
      <h1 id="hero-title" class="display" data-reveal>Every TV in your home, one tap away.</h1>
      <p class="lead" data-reveal>Castle finds the TVs on your Wi‑Fi (Roku, Chromecast and Google TV, Apple TV and DLNA smart TVs) and plays your photos, videos and web streams on them from an Android phone or an iPhone. No account, no ads, and nothing leaves your home network.</p>
      <div class="actions" data-reveal>${button(out, P.download, 'Start', { primary: true })}<a class="btn" href="#looks">Looks</a></div>
    </div>
    <div class="hero-scene" data-demo data-demo-step="0">
      ${tv(demo.tv(), 'The Castle channel on a TV, waiting with a QR code to pair; then playing Beach, July sent from a phone.', 'hero-tv')}
      ${phone(demo.phone(), 'Castle on a phone: choose Living Room, and Now Playing shows Beach, July with its controls.', 'hero-phone')}
      <button type="button" class="demo-toggle" data-demo-toggle aria-pressed="false" hidden><span class="demo-toggle-icon" aria-hidden="true"></span><span data-demo-label>Pause</span></button>
    </div>
  </div>
  <ul class="frame hero-facts" aria-label="At a glance">
    <li><strong>4</strong> kinds of TV: Roku, Google Cast, AirPlay, DLNA</li>
    <li><strong>2</strong> phones: Android and iPhone</li>
    <li><strong>0</strong> accounts, ads or servers</li>
  </ul>
</section>

<section class="frame section" id="looks" aria-labelledby="looks-title">
  <div data-reveal>${sectionHead(1, 'Three looks. Pick the one that feels like yours.', 'looks-title', 'The same app, three ways to see it. Change the look any time in Settings › Appearance; the TV has the same three.')}</div>
  <div class="looks-grid">
    <div class="look-tabs" role="tablist" aria-label="Looks" aria-orientation="vertical" data-reveal>${tabs}</div>
    <div class="look-panels" data-reveal>${panels}</div>
  </div>
</section>

<section class="stage theme-dark colour-stage" aria-labelledby="colour-title">
  <div class="frame colour-grid">
    <div data-reveal>
      ${sectionHead(2, 'Your colour, everywhere.', 'colour-title', 'Pick one of fifteen colours and Castle wears it on your phone, and on your TV once paired. Every one is tested to stay readable in light and dark. Try it: this page changes with you.')}
      <div class="swatch-row" role="radiogroup" aria-label="Colour">${swatches}</div>
      <p class="swatch-note" data-primary-name aria-live="polite">Pink</p>
    </div>
    ${phone(S.cinemaHome(), 'Castle’s home screen in the colour you choose.', 'colour-phone reveal-device')}
  </div>
</section>

<section class="frame section" aria-labelledby="find-title">
  <div class="feature-grid">
    ${phone(S.findVideo(), 'Find video: a film festival page opened inside Castle, with two videos found and a Cast this button for each.', 'feature-phone reveal-device')}
    <div data-reveal>
      ${sectionHead(3, 'If a page plays video, Castle can find it.', 'find-title')}
      <ul class="feature-list">
        <li><strong>Share a link or paste it.</strong> Castle reads the page for the video file and offers every version, best for your TV first.</li>
        <li><strong>Find video.</strong> For sites with their own player, the page opens inside Castle. Press play and the stream appears with <em>Cast this</em>, sign-ins and all.</li>
        <li><strong>Honest about the rest.</strong> Netflix, YouTube, Vimeo and other protected services play only in their own apps; Castle tells you so and opens them for you.</li>
      </ul>
    </div>
  </div>
</section>

<section class="stage theme-dark tv-stage" aria-labelledby="tv-title">
  <div class="frame feature-grid feature-grid-tv">
    <div data-reveal>
      ${sectionHead(4, 'Castle on your TV.', 'tv-title')}
      <ul class="feature-list">
        <li><strong>Pair once.</strong> Type the four digits the TV shows, or scan its QR code with your camera.</li>
        <li><strong>Played by the TV itself.</strong> Video plays in the TV’s own player at full quality; your phone stays a remote.</li>
        <li><strong>The same looks.</strong> Cinema, Signal and Gallery, in your colour, on a 10‑foot screen.</li>
      </ul>
    </div>
    ${tv(S.tvPairing(), 'The Castle channel showing a four-digit PIN, 4027, for a phone named Pixel 9.', 'feature-tv reveal-device')}
  </div>
</section>

<section class="frame section" aria-labelledby="receivers">
  <div data-reveal>${sectionHead(5, 'Works with the TVs you already have', 'receivers', 'Every receiver family in one list, from either phone. Where a platform can’t do something, Castle says so instead of failing quietly.')}</div>
  ${table('Receivers Castle supports, by phone', ['Receiver', 'Android', 'iPhone &amp; iPad', 'Queue'], rows)}
  <p class="after-table">A Roku without the Castle channel is listed with <strong>Get Castle for Roku</strong>. ${a(out, P.devices, 'See every receiver, feature and known limit')}.</p>
</section>

<section class="frame section" aria-labelledby="privacy">
  ${sectionHead(6, 'Nothing leaves your network', 'privacy')}
  <div class="grid grid-3" data-reveal>
    <div class="card fact"><h3>No account, no tracking</h3><p>No sign-in, no analytics, no ads and no Castle server. There is nowhere for your data to go.</p></div>
    <div class="card fact"><h3>Secrets stay on two devices</h3><p>Pairing a Roku creates a secret kept only in the phone’s secure storage and on that TV. Every command after pairing is signed with it.</p></div>
    <div class="card fact"><h3>Media goes the short way</h3><p>The TV fetches web links straight from the site. Files from your phone are served to the TV over your Wi‑Fi, at addresses that expire with the session.</p></div>
  </div>
  <p class="after-table">${a(out, P.privacy, 'Read the privacy policy')}.</p>
</section>

<section class="frame section" aria-labelledby="developers">
  ${sectionHead(7, 'For developers: an open receiver protocol', 'developers')}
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
  return { out, title: 'Castle: universal casting for phones and TVs', description: 'Castle plays photos, videos and web streams from Android and iPhone on Roku, Google Cast, AirPlay and DLNA TVs. Three looks, your colour, no account, no ads, nothing leaves your network.', section: 'home', main, bodyClass: 'page-home' };
}
