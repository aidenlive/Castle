# Page fixtures (ADR 0011)

Hand-written HTML pages and stream manifests that every sender's resolver must agree on. All
content, names and hosts are invented (`.example` domains, except the protected-site hosts the
ADR names). `cases.json` is the contract; Android (`apps/android/core`) and iOS run every case.

## cases.json

- `pages[]`: `{ name, file, url, expect }`. `url` is the page's own address (base for relative links).
  `expect` is exactly one of:
  - `{ "media": [ { url, format, container?, kind } ] }`: every find, deduplicated, in preference order.
    `format` is `hls` | `dash` | `progressive`; `container` (CRP wire value) only for `progressive`;
    `kind` is `video` | `audio`.
  - `{ "needsBrowser": true }`: steps 1–2 find nothing; offer **Find video**.
  - `{ "protectedSite": "<Display name>" }`: the host decides before the page is read.
- `manifests[]`: `{ name, file, expect: { drm } }`: DRM detection from manifest text.
- `protectedHosts[]`: `{ url, site }`, `site` is the display name or `null`.

## Rules

1. **Protected host first.** If the URL's host is (or is a subdomain of) a known host, the answer is
   `protectedSite`, whatever the page contains. Hosts: youtube.com, youtu.be, youtube-nocookie.com →
   YouTube; vimeo.com (incl. player.vimeo.com) → Vimeo; netflix.com → Netflix; disneyplus.com →
   Disney+; max.com → Max; hulu.com → Hulu; primevideo.com, and amazon.com when the path starts with
   `/video` or `/gp/video` → Prime Video; tv.apple.com → Apple TV; peacocktv.com → Peacock;
   paramountplus.com → Paramount+. Match on whole labels (`notyoutube.com` is not YouTube).
2. **Sources read** (no scripts run):
   - `<video src>`, `<audio src>`, `<source src>` inside them, and lazy-loading `data-src` on the same tags (`<video-js>` is not `<video>`; `<track>` and
     `<picture><source srcset>` are ignored). `<audio>` makes the find `audio`.
   - JSON-LD (`<script type="application/ld+json">`, any nesting, `@graph`): objects whose `@type` is
     `VideoObject`, `AudioObject` or `MediaObject` → `contentUrl`, and `embedUrl` only when it is media.
     `AudioObject` makes the find `audio`.
   - `og:video`, `og:video:url`, `og:video:secure_url` (one find per `og:video` group, secure URL
     preferred; `og:video:type` of `text/html` or flash means a player page, not a find).
   - `og:audio` (and `og:audio:secure_url`, `og:audio:url`): an `audio` find.
   - `twitter:player:stream` (+ `:content_type`). `twitter:player` is a player page, not a find.
   - `<link rel="alternate" type="<HLS or DASH type>" href>`.
   - Inline scripts (not JSON-LD) and `data-*` attribute values (HTML-entity decoded): string values of
     the keys `file`, `src`, `source`, `url`, `hls`, `hlsUrl`, `dash`, `dashUrl`, `manifest`,
     `manifestUrl`, `contentUrl`, `videoUrl`, `streamUrl`, `mp4` (quoted or bare keys, `:` separator),
     and the argument of `loadSource("…")`. JS escapes are decoded (`\/`, `\uXXXX`, `\"`).
3. **A find must be media**: a recognised type (`type` attribute / content type) or a path extension of
   `m3u8`, `mpd`, `mp4`, `m4v`, `mov`, `mkv`, `webm`, `mp3`, `m4a`, `aac`, `flac`, `wav`. Not media:
   `.ts`/`.m4s` segments, `vtt`, images, `blob:`/`data:` URLs, anything not http(s).
4. **Resolve** against `<base href>` (itself resolved against the page URL) else the page URL. Decode HTML
   entities in attributes (`&amp;` → `&`). Drop the `#fragment`. Dedupe on the resulting URL.
5. **Kind**: `audio` from `<audio>`, `AudioObject`, an `audio/*` type or an audio extension
   (`mp3`, `m4a`, `aac`, `flac`, `wav`); otherwise `video`.
6. **Order**: HLS, then DASH, then progressive mp4/m4v/mov video, then other progressive video, then audio.
   Within a tier, taller first; then first appearance in the page text. Height comes from a `<source>`'s
   `res`, `size`, `height`, `data-res`, `data-quality` or `label` (`"720p"`), else from the last path
   segment of the URL (`1080`, `_720p`, `-480` — standard heights only). Unknown height sorts after known.
   A sender that knows the receiver's capabilities may then move supported finds ahead (stable).
7. **DRM** in manifests: HLS `#EXT-X-KEY` / `#EXT-X-SESSION-KEY` with `METHOD=SAMPLE-AES` or
   `SAMPLE-AES-CTR`, or a `KEYFORMAT` of FairPlay (`com.apple.streamingkeydelivery`), Widevine
   (`urn:uuid:edef8ba9-…`) or PlayReady (`urn:uuid:9a04f079-…`, `com.microsoft.playready`). AES-128 is not DRM.
   DASH: any `<ContentProtection>` element, with or without a namespace prefix.
