// public/download/index.html: per platform, honest status, build-from-source routes.
import { button, a, pageHead } from '../lib/parts.mjs';
import { icon } from '../lib/icons.mjs';

export default function download({ P, site, esc, docPath, exists }) {
  const out = P.download;
  const guide = (name, fallbackAnchor) =>
    exists(`docs/guides/${name}.md`) ? docPath(`docs/guides/${name}.md`) : `${docPath('docs/support/setup.md')}#${fallbackAnchor}`;
  const platforms = [
    {
      id: 'android',
      name: 'Android',
      needs: 'Android 8.0 or later, phones and tablets',
      store: 'Google Play',
      does: 'Finds Roku, Google Cast and DLNA TVs. Casts from the photo picker, Files, the share sheet and pasted links. Media controls in the notification and on the lock screen.',
      build: guide('android', 'android'),
    },
    {
      id: 'ios',
      name: 'iPhone &amp; iPad',
      needs: 'iOS and iPadOS 17 or later',
      store: 'the App Store',
      does: 'Finds Roku, Google Cast and AirPlay TVs. Casts from Photos, Files, the share sheet and pasted links. Now Playing controls on the lock screen.',
      build: guide('ios', 'iphone-and-ipad'),
    },
    {
      id: 'roku',
      name: 'Roku',
      needs: 'A Roku player or Roku TV in developer mode',
      store: 'the Roku Channel Store',
      does: 'The Castle channel: receives casts from both phone apps, shows a pairing PIN and QR code, plays queues, slideshows and subtitles, and is fully usable with the remote.',
      build: guide('roku', 'roku'),
    },
  ];
  const cards = platforms
    .map(
      (p) => `<article class="card platform" aria-labelledby="pl-${p.id}">
  <div class="platform-head"><h2 id="pl-${p.id}">${p.name}</h2><span class="pill pill-info">${icon.info}<span>${esc(site.status)}</span></span></div>
  <p>${p.does}</p>
  <dl class="facts"><div><dt>Needs</dt><dd>${p.needs}</dd></div><div><dt>Store</dt><dd>Not on ${p.store} yet</dd></div></dl>
  <p class="card-link">${a(out, p.build, `Build ${p.name} from source`)}</p>
</article>`,
    )
    .join('\n');
  const main = `${pageHead('Download Castle', `Castle ${site.version} is in development. No store has a release yet, so there is nothing to download from a store. To use Castle today, build it from source; each guide below takes you from a clean checkout to the app on your device.`, `<div class="actions">${button(out, site.repo, 'Source', { primary: true, external: true })}${button(out, docPath('docs/support/setup.md'), 'Setup')}</div>`)}
<div class="frame section-tight"><div class="grid grid-3">${cards}</div></div>
<div class="frame section-tight prose narrow">
  <h2 id="when">When will it be in stores?</h2>
  <p>Store releases on Google Play, the App Store and the Roku Channel Store are planned for version 1.0, after testing on real devices. The ${a(out, docPath('ROADMAP.md'), 'roadmap')} lists what comes first, and ${a(out, P.releases, 'releases')} records each version.</p>
  <p>Store listings, ratings and download links will appear on this page only when a release is live.</p>
</div>`;
  return { out, title: 'Download', description: `Castle ${site.version} is in development: build the Android, iPhone and iPad, and Roku apps from source. No store releases yet.`, section: 'download', main };
}
