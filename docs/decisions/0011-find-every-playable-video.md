# 0011. Castle finds every playable video it legally can

Status: Accepted · 2026-11-03 · Replaces the "does not scrape players" rule in the spec's media sources

## Context

The first resolver read only `og:video` and direct media links. Most news publications and small studio sites load their video with a JavaScript player (JW Player, Brightcove, Video.js, hls.js), so Castle refused them. The owner's goal is that people never have to guess whether something will cast.

## Decision

Castle resolves a link in widening steps and stops at the first that finds media:

1. **Direct media.** The URL or its `Content-Type` is a playable file or manifest.
2. **Page reading, no scripts.** `<video>`/`<source>`/`<audio>` tags; JSON-LD `VideoObject`/`AudioObject` `contentUrl` and `embedUrl` when it is media; `og:video*`, `twitter:player:stream`; `<link rel="alternate">` to HLS/DASH; media URLs in inline JSON configs (`"file"`, `"src"`, `"hls"`, `"manifestUrl"`, `"sources"`) when they end in a media extension. Several finds are offered as a choice (quality, language).
3. **Find video, an in-app browser.** The page opens inside Castle. While the person presses play, Castle watches the page's network requests and media elements and lists every stream it sees (HLS, DASH, MP4, WebM, MP3/AAC) with "Cast this". The request's `Referer`, `Origin`, `User-Agent` and cookies go into `MediaItem.headers` so the TV is allowed to fetch it. The share sheet from any browser opens straight into this when steps 1–2 find nothing.

Castle never casts DRM-protected streams (Widevine, FairPlay, PlayReady signalled in the manifest or by EME use), never decrypts or re-serves protected media, and never defeats sign-in. Platforms whose video is only reachable through their own DRM'd or token-locked player (Netflix, Disney+, YouTube, Vimeo) get a named message: "&lt;Site&gt; plays only in its own app. Open it there and use its AirPlay or Chromecast button."

## Consequences

- News sites and small studio sites cast. Headers carry over to Roku (CRP `headers`) and DLNA where supported; Google Cast's Default Media Receiver cannot send custom headers, so a stream that needs them is offered on other receivers and explained on Cast.
- The Find video browser is a WebView with no Castle account and no stored history beyond the session; cookies stay in the app's own web data store, clearable in Settings.
- Streams with short-lived signed URLs may expire if the cast starts late; Castle resolves just before sending.
