// public/devices/index.html: the compatibility directory. Detail lives in docs/support/compatibility.md.
import { sectionHead, pill, kind, a, table, pageHead } from '../lib/parts.mjs';

export default function devices({ P, esc, docPath, receivers }) {
  const out = P.devices;
  const compat = docPath('docs/support/compatibility.md');
  const trouble = docPath('docs/support/troubleshooting.md');
  const bySender = receivers.map((r) => [`${kind(r.kind, r.kindLabel)}<span class="cell-name">${esc(r.name)}</span><span class="cell-sub">${esc(r.examples)}</span>`, pill(r.android), pill(r.ios), esc(r.pairing)]);
  const features = receivers.filter((r) => r.id !== 'roku-plain').map((r) => [`${kind(r.kind, r.kindLabel)}<span class="cell-name">${esc(r.name)}</span>`, esc(r.protocol), pill(r.queue), pill(r.seek), pill(r.status)]);
  const limits = [
    ['roku', 'Roku in Limited mode', `Since Roku OS 14.1 Rokus limit what phone apps can do. Castle only opens its channel and sends no keypresses, so it works in Limited mode. If the Roku refuses to open the channel, open Castle with the remote and pair by QR code, or change <span class="path">Settings › System › Advanced system settings › Control by mobile apps › Network access</span>.`, `${trouble}#roku-is-listed-but-castle-does-not-open-on-it`],
    ['roku', 'Roku without the channel', 'Listed with <strong>Get Castle for Roku</strong>. Castle does not fall back to a keypress remote.', docPath('docs/decisions/0006-roku-ecp-launch-only.md')],
    ['airplay', 'AirPlay is iPhone and iPad only', 'Apple publishes no AirPlay sender for Android. On Android an Apple TV is listed as not supported.', docPath('docs/decisions/0004-airplay-ios-only.md')],
    ['dlna', 'DLNA varies by model', 'Some TVs refuse HLS, ignore seeking, or need exact file descriptions. Castle keeps a quirk table per model and hides controls a TV lacks.', `${compat}#dlna-varies-by-model`],
    ['dlna', 'DLNA on iPhone needs Apple’s approval', 'Finding DLNA TVs from iOS needs a multicast entitlement Castle has requested. Until it is granted, DLNA TVs do not appear on iOS.', `${compat}#dlna-on-iphone-and-ipad`],
    ['cast', 'Google Cast uses Google’s player', 'Castle uses the Default Media Receiver, so the TV shows Google’s playback screen. Web streams need the site to allow other players.', docPath('docs/decisions/0009-google-cast-default-receiver.md')],
  ];
  const main = `${pageHead('Devices', `Which TVs Castle reaches from which phone, what each can do, and the limits to know before you cast. Status reflects what version 0.1.0 is built to do; no device has finished ${a(out, docPath('docs/guides/hardware-testing.md'), 'hardware testing')} yet.`)}
<section class="frame section-tight" aria-labelledby="by-phone">
  ${sectionHead(1, 'Receivers by phone', 'by-phone')}
  ${table('Receivers by phone', ['Receiver', 'Android 8+', 'iPhone &amp; iPad, iOS 17+', 'Pairing'], bySender)}
  <p class="after-table">When one TV can be reached several ways, Castle lists it once and uses the best: Castle channel, then Google Cast, AirPlay, DLNA.</p>
</section>
<section class="frame section-tight" aria-labelledby="features">
  ${sectionHead(2, 'Features by receiver', 'features')}
  ${table('Features by receiver', ['Receiver', 'Protocol', 'Queue', 'Seek', 'Status on phone'], features)}
  <p class="after-table">“App-side” means the phone holds the queue and starts each next item. “Polled” means the phone asks the TV for its position every few seconds. Volume, subtitles and formats are in the ${a(out, compat, 'compatibility tables')}.</p>
</section>
<section class="frame section-tight" aria-labelledby="limits">
  ${sectionHead(3, 'Known limits', 'limits')}
  <ul class="grid grid-3 plain">${limits.map(([k, t, body, to]) => `<li class="card limit"><h3>${t}</h3><p>${body}</p><p class="card-link">${a(out, to, 'Details')}<span class="visually-hidden">: ${t}</span></p></li>`).join('')}</ul>
</section>
<section class="frame section-tight" aria-labelledby="not">
  ${sectionHead(4, 'Not supported in v1', 'not')}
  <p class="section-lead">Screen mirroring, DRM-protected media, casting from outside the home network, converting video, and native receivers for Fire TV, Samsung Tizen and LG webOS. Many Samsung and LG TVs still work through DLNA.</p>
</section>`;
  return { out, title: 'Devices', description: 'Castle compatibility: Roku, Google Cast, AirPlay and DLNA receivers from Android and iPhone, with queue, seek and status support and known limits.', section: 'devices', main };
}
