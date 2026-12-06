// App screens drawn in HTML for the landing page, from the design references in docs/design/looks/.
// They are illustrations: every device is aria-hidden inside a figure with a written description,
// contains no controls, and takes every colour from tokens, so the person's primary choice recolours them.
import { markPaths } from './icons.mjs';

const mk = (cls = 'm-mark') => `<svg class="${cls}" viewBox="0 0 32 32" aria-hidden="true">${markPaths}</svg>`;
const ico = (d, cls = 'm-ico') => `<svg class="${cls}" viewBox="0 0 24 24" aria-hidden="true"><path d="${d}"/></svg>`;
const TV = 'M3.5 5.5h17a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-17a1 1 0 0 1-1-1v-10a1 1 0 0 1 1-1zM8 20.5h8';
const PLUS = 'M12 5v14M5 12h14';
const GEAR = 'M12 9a3 3 0 1 0 0 6a3 3 0 0 0 0-6zM12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1 7 17M17 7l2.1-2.1';
const DOWN = 'M6 9l6 6 6-6';
const LIST = 'M4 6h16M4 12h16M4 18h10';
const PREV = 'M6 5h2v14H6zM20 5v14L9 12z';
const NEXT = 'M16 5h2v14h-2zM4 5v14l11-7z';
const PHONE = 'M8 3h8a1.5 1.5 0 0 1 1.5 1.5v15A1.5 1.5 0 0 1 16 21H8a1.5 1.5 0 0 1-1.5-1.5v-15A1.5 1.5 0 0 1 8 3z';

// Flat artwork standing in for a home video (sky, sun, coral cloud, sea). Palette colours only.
const art = (cls = '') => `<div class="m-art ${cls}"><span class="m-art-sun"></span><span class="m-art-cloud"></span><span class="m-art-sea"></span></div>`;

const TVS = [
  { name: 'Living Room', model: 'Roku Ultra', kind: 'roku', label: 'Roku' },
  { name: 'Bedroom', model: 'Chromecast with Google TV', short: 'Chromecast', kind: 'cast', label: 'Cast' },
  { name: 'Studio', model: 'Apple TV 4K', short: 'Apple TV · AirPlay', kind: 'airplay', label: 'AirPlay' },
  { name: 'Sony Bravia 85″', model: 'Asleep · wakes when you cast', short: 'Google Cast · DLNA', kind: 'dlna', label: 'DLNA' },
];

const status = '<div class="m-status"><span>9:41</span><span class="m-status-icons"><i></i><i></i><i></i></span></div>';

// ---- Cinema ---------------------------------------------------------------
function cinemaHome() {
  const [hero, ...rest] = TVS;
  return `<div class="m-screen m-cinema theme-dark">${status}
  <span class="m-glow m-glow-a"></span>
  <div class="m-pad">
    <div class="m-bar"><span class="m-brand">${mk()}Castle</span><span class="m-icons"><span class="m-circle">${ico(PLUS)}</span><span class="m-circle">${ico(GEAR)}</span></span></div>
    <div class="m-title-xl">Choose<br>a screen</div>
    <div class="m-sub">4 screens on Hearth Wi‑Fi</div>
    <div class="m-hero-card"><span class="m-tap" aria-hidden="true"></span>
      ${art('m-art-card')}
      <span class="m-chip m-chip-on-art">Now showing · Beach, July</span>
      <div class="m-hero-foot"><div><div class="m-name">${hero.name}</div><div class="m-meta">${hero.model} · Castle</div></div><span class="m-pill-primary">Open</span></div>
    </div>
    <div class="m-grid">
      ${rest.slice(0, 2).map((t) => `<div class="m-tile">${ico(TV, `m-ico m-ico-lg m-cat-${t.kind}`)}<div><div class="m-name-sm">${t.name}</div><div class="m-meta">${t.short}</div></div></div>`).join('')}
      <div class="m-tile m-tile-wide">${ico(TV, 'm-ico m-ico-lg m-cat-dlna')}<div class="m-grow"><div class="m-name-sm">${rest[2].name}</div><div class="m-meta">${rest[2].short}</div></div><span class="m-meta">Asleep</span></div>
    </div>
  </div>
</div>`;
}

function cinemaNowPlaying() {
  return `<div class="m-screen m-cinema theme-dark">${status}
  <div class="m-backdrop">${art('m-art-fill')}</div>
  <div class="m-pad m-col">
    <div class="m-bar"><span class="m-circle m-glass">${ico(DOWN)}</span><span class="m-chip m-glass"><i class="m-live"></i>Living Room</span><span class="m-circle m-glass">${ico(LIST)}</span></div>
    ${art('m-art-square')}
    <div class="m-eyebrow">From your phone · 2 of 14</div>
    <div class="m-title-lg">Beach, July</div>
    <div class="m-scrub"><span class="m-scrub-fill" style="width:38%"></span><span class="m-scrub-knob" style="left:38%"></span></div>
    <div class="m-times"><span>8:24</span><span>−13:41</span></div>
    <div class="m-transport"><span class="m-tbtn">${ico(PREV, 'm-ico m-ico-fill')}</span><span class="m-tbtn">10</span><span class="m-play m-play-white"><i></i><i></i></span><span class="m-tbtn">30</span><span class="m-tbtn">${ico(NEXT, 'm-ico m-ico-fill')}</span></div>
    <div class="m-chips"><span class="m-chip m-glass">Subtitles</span><span class="m-chip m-glass">Stop</span></div>
  </div>
</div>`;
}

// ---- Signal ---------------------------------------------------------------
function signalHome() {
  return `<div class="m-screen m-signal theme-dark">${status}
  <svg class="m-rings" viewBox="0 0 390 844" aria-hidden="true">
    <circle cx="195" cy="560" r="90"/><circle cx="195" cy="560" r="170"/><circle cx="195" cy="560" r="260"/><circle cx="195" cy="560" r="360"/>
    <path d="M195 560 L94 392"/>
  </svg>
  <div class="m-pad">
    <div class="m-bar"><span class="m-brand">${mk()}Castle</span><span class="m-circle m-outline">${ico(GEAR)}</span></div>
    <div class="m-title-l">4 screens<br>around you</div>
  </div>
  <span class="m-node m-node-on" style="left:62px;top:356px"><span class="m-node-dot">${ico(TV)}</span>Living Room</span>
  <span class="m-node" style="left:250px;top:330px"><span class="m-node-dot m-cat-cast">${ico(TV)}</span>Bedroom</span>
  <span class="m-node" style="left:278px;top:520px"><span class="m-node-dot m-cat-airplay">${ico(TV)}</span>Studio</span>
  <span class="m-node m-node-off" style="left:6px;top:596px"><span class="m-node-dot">${ico(TV)}</span>Sony 85″ · asleep</span>
  <span class="m-phone-dot">${ico(PHONE)}</span>
  <div class="m-sheet theme-light"><div><div class="m-eyebrow">Roku · Castle · paired</div><div class="m-name">Living Room</div></div><span class="m-pill-ink">Cast</span></div>
</div>`;
}

function signalNowPlaying() {
  return `<div class="m-screen m-signal theme-dark">${status}
  <div class="m-pad m-col m-center">
    <div class="m-bar m-stretch"><span class="m-circle m-outline">${ico(DOWN)}</span><span class="m-eyebrow m-primary-text">● Live on Living Room</span><span class="m-circle m-outline">${ico(LIST)}</span></div>
    <div class="m-orbit">
      <svg viewBox="0 0 320 320" aria-hidden="true"><circle class="m-orbit-track" cx="160" cy="160" r="150"/><circle class="m-orbit-fill" cx="160" cy="160" r="150" stroke-dasharray="358 942" transform="rotate(-90 160 160)"/><circle class="m-orbit-knob" cx="292" cy="88" r="10"/></svg>
      ${art('m-art-round')}
    </div>
    <div class="m-title-md m-text-center">Beach, July</div>
    <div class="m-meta m-text-center">8:24 of 22:05 · 2 of 14 from your phone</div>
    <div class="m-transport m-transport-tight"><span class="m-round">−10</span><span class="m-play m-play-primary"><i></i><i></i></span><span class="m-round">+30</span></div>
  </div>
</div>`;
}

// ---- Gallery --------------------------------------------------------------
function galleryHome() {
  return `<div class="m-screen m-gallery theme-light">${status}
  <div class="m-pad m-col">
    <div class="m-bar"><span class="m-brand">${mk()}Castle</span><span class="m-circle m-paper">${ico(GEAR)}</span></div>
    <div class="m-title-giant">Screens</div>
    <div class="m-sub">Hearth Wi‑Fi · found in 1.2 s</div>
    <ol class="m-rows">${TVS.map((t, i) => `<li class="${i === 3 ? 'm-dim' : ''}"><span class="m-num">0${i + 1}</span><span class="m-grow"><span class="m-name">${t.name}</span><span class="m-meta">${i === 0 ? 'Roku Ultra · now showing Beach, July' : t.model}</span></span><span class="m-badge m-badge-${t.kind}">${t.label}</span></li>`).join('')}</ol>
    <div class="m-foot-actions"><span class="m-pill-primary m-wide">Cast</span><span class="m-pill-outline">Add</span></div>
  </div>
</div>`;
}

function galleryNowPlaying() {
  return `<div class="m-screen m-gallery theme-light">
  ${art('m-art-top')}
  <div class="m-pad m-col m-pad-top">
    <div class="m-bar"><span class="m-eyebrow">02 / 14 · Living Room</span><span class="m-badge m-badge-roku">Roku</span></div>
    <div class="m-title-gallery">Beach, July</div>
    <div class="m-hair"><span style="width:38%"></span></div>
    <div class="m-times m-mono"><span>08:24</span><span>22:05</span></div>
    <div class="m-words"><span>Previous</span><span>−10</span><span class="m-play m-play-primary"><i></i><i></i></span><span>+30</span><span>Next</span></div>
    <div class="m-words m-words-quiet"><span>Queue · 12 more</span><span>Subtitles</span><span>Stop</span></div>
  </div>
</div>`;
}

// ---- Find video -------------------------------------------------------------
function findVideo() {
  return `<div class="m-screen m-cinema theme-dark">${status}
  <div class="m-pad m-col">
    <div class="m-bar"><span class="m-circle m-glass">${ico('M18 6 6 18M6 6l12 12')}</span><span class="m-url">harbourfilms.example/premiere</span><span class="m-circle m-glass">${ico('M4 12a8 8 0 1 0 2.4-5.7M4 4v4h4')}</span></div>
    <div class="m-page theme-light">
      <div class="m-page-kicker">Festival · Short film</div>
      <div class="m-page-title">The Lighthouse Keeper’s Daughter</div>
      <div class="m-player">${art('m-art-fill')}<span class="m-player-play"></span></div>
      <span class="m-line"></span><span class="m-line"></span><span class="m-line m-line-short"></span>
    </div>
    <div class="m-found">
      <div class="m-found-head"><span class="m-name-sm">Found 2 videos</span><span class="m-meta">Press play to find more</span></div>
      <div class="m-found-row"><span class="m-grow"><span class="m-name-sm">HLS · up to 1080p</span><span class="m-meta">Best for Living Room</span></span><span class="m-pill-primary">Cast this</span></div>
      <div class="m-found-row"><span class="m-grow"><span class="m-name-sm">MP4 · 720p</span><span class="m-meta">Plays on every TV</span></span><span class="m-pill-outline">Cast this</span></div>
    </div>
  </div>
</div>`;
}

// ---- TV ---------------------------------------------------------------------
function qr() {
  // A decorative stand-in: three finder squares and a module texture; the real code is drawn on the TV.
  return `<svg class="m-qr" viewBox="0 0 29 29" aria-hidden="true"><defs><pattern id="mq" width="3" height="3" patternUnits="userSpaceOnUse"><rect width="1" height="1"/><rect x="2" y="1" width="1" height="1"/><rect x="1" y="2" width="1" height="1"/></pattern></defs><rect class="m-qr-bg" width="29" height="29"/><rect width="29" height="29" fill="url(#mq)"/><g class="m-qr-finder"><rect class="m-qr-bg" width="9" height="9"/><rect class="m-qr-bg" x="20" width="9" height="9"/><rect class="m-qr-bg" y="20" width="9" height="9"/><rect x=".5" y=".5" width="7" height="7" fill="none" stroke-width="1"/><rect x="2" y="2" width="4" height="4"/><rect x="21.5" y=".5" width="7" height="7" fill="none" stroke-width="1"/><rect x="23" y="2" width="4" height="4"/><rect x=".5" y="21.5" width="7" height="7" fill="none" stroke-width="1"/><rect x="2" y="23" width="4" height="4"/></g></svg>`;
}

function tvIdle() {
  return `<div class="m-tv-screen m-cinema theme-dark">
  <span class="m-glow m-glow-tv-a"></span><span class="m-glow m-glow-tv-b"></span>
  <div class="m-tv-brand">${mk('m-mark m-mark-tv')}Castle</div>
  <div class="m-tv-copy"><div class="m-tv-eyebrow">This TV · Living Room</div><div class="m-tv-title">Ready when<br>you are.</div><div class="m-tv-lead">Open Castle on your phone and choose Living Room. Photos, videos and streams play here.</div></div>
  <div class="m-tv-qr">${qr()}<div class="m-tv-qr-title">Scan to pair</div><div class="m-tv-qr-sub">with your phone’s camera</div></div>
  <div class="m-tv-foot"><span>10.0.0.49</span><span>Press ✱ for settings</span></div>
</div>`;
}

function tvPlaying() {
  return `<div class="m-tv-screen m-tv-playing theme-dark">
  ${art('m-art-fill m-art-tv')}
  <div class="m-tv-overlay">
    <div class="m-tv-overlay-meta"><span class="m-tv-eyebrow">${mk('m-mark m-mark-tv-sm')}Living Room · from Pixel 9</span><div class="m-tv-overlay-title">Beach, July</div></div>
    <div class="m-tv-scrub"><span class="m-tv-scrub-fill"></span></div>
    <div class="m-tv-times"><span>8:24</span><span>22:05</span></div>
  </div>
</div>`;
}

function tvPairing() {
  return `<div class="m-tv-screen m-cinema theme-dark">
  <span class="m-glow m-glow-tv-a"></span>
  <div class="m-tv-brand">${mk('m-mark m-mark-tv')}Castle</div>
  <div class="m-tv-pair"><div class="m-tv-eyebrow">Pixel 9 wants to cast</div><div class="m-tv-title m-tv-title-sm">Type this PIN on your phone</div>
    <div class="m-pin"><span>4</span><span>0</span><span>2</span><span>7</span></div>
    <div class="m-countdown"><span style="width:64%"></span></div><div class="m-tv-qr-sub">Expires in 1:17 · Back to cancel</div></div>
</div>`;
}

const phone = (screen, label, cls = '') =>
  `<figure class="m-device m-phone ${cls}"><div class="m-phone-frame" aria-hidden="true"><div class="m-phone-scale">${screen}</div></div><figcaption class="visually-hidden">${label}</figcaption></figure>`;
const tv = (screen, label, cls = '') =>
  `<figure class="m-device m-tv ${cls}"><div class="m-tv-frame" aria-hidden="true"><div class="m-tv-scale">${screen}</div></div><figcaption class="visually-hidden">${label}</figcaption></figure>`;

export const screens = { cinemaHome, cinemaNowPlaying, signalHome, signalNowPlaying, galleryHome, galleryNowPlaying, findVideo, tvIdle, tvPlaying, tvPairing };

// Two screens in one device, swapped by the hero demo (site.js): data-demo-step 0 = choose, 1 = tap, 2 = playing.
const stack = (a, b) => `<div class="m-swap"><div class="m-swap-a">${a}</div><div class="m-swap-b">${b}</div></div>`;
export const demo = {
  phone: () => stack(cinemaHome(), cinemaNowPlaying()),
  tv: () => stack(tvIdle(), tvPlaying()),
};
export { phone, tv };
