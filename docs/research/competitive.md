# Competitive research

Checked 2026-11-03 from store listings and product pages. The category is crowded; the gap is not device coverage but trust and simplicity.

## Products

| Product | Platforms | Receivers | Model | Notes |
|---|---|---|---|---|
| [Web Video Caster](https://apple.co/2RCUMwW) (InstantBits) | Android, iOS | Google Cast, DLNA, Roku, Fire TV | Free with ads, premium tier | Extracts the video URL from a page and sends it to the receiver, so the phone is not in the stream path |
| [LocalCast](https://www.apkmirror.com/?p=13046919) | Android, iOS | Chromecast, Roku, Fire TV, DLNA | Free, ads, upsells | Claims 50 million users since 2013; bundles mirroring, IPTV, file browser |
| [Castify](https://apps.apple.com/bg/app/id1530642487) | iOS, Android | Roku, Chromecast, Fire TV, Apple TV, DLNA | Free with subscription | Notes that DLNA receivers get a limited feature set |
| TV Cast (2kit consulting) | iOS, Android | One app per receiver family (Roku, Chromecast, Fire TV, LG, Samsung) | Paid upgrades per app | Splits by manufacturer, the pattern Castle avoids |
| [CastBrowser](https://www.similarweb.com/app/google/tv.castbrowser.app/brazil/) | Android | Chromecast, Roku, Fire TV, DLNA | Free | In-app browser with video detection |
| [BubbleUPnP](https://alternativeto.net/software/localcast-for-chromecast) | Android | DLNA, Chromecast | Freemium | The reference DLNA control point for enthusiasts |
| [FCast](https://github.com/futo-org/fcast) | Sender SDK; receivers on desktop, Android TV, Tizen, webOS | FCast receivers, Default Media Receiver | Open source, MIT | Open protocol; no Roku receiver |

## What users get today

- **Device coverage is solved.** Every leading app reaches Chromecast, Roku, Fire TV and DLNA. Coverage alone does not differentiate.
- **The experience is not.** Common patterns across the leaders: interstitial and banner ads during playback setup, subscription prompts before the first cast, an in-app browser as the home screen, and screen mirroring bundled in to justify a subscription.
- **Fragmentation by manufacturer persists** in some product lines (one app per receiver family).
- **Failure is opaque.** "Cast failed" with no reason is the norm when a source is DRM-protected, a format is unsupported, or Roku network access is Limited.

## Castle's position

| Decision | Reason |
|---|---|
| Discover, connect, play on the first screen | Every competitor puts a browser, a paywall, or onboarding first |
| No account, no ads, no subscription in v1 | The category's main complaint; also removes the backend from v1 ([ADR 0003](../decisions/0003-local-first-no-backend.md)) |
| One app for every receiver family | Against the per-manufacturer split |
| Say why something cannot play | DRM, codec, and Roku "Limited" mode each get a named explanation and a next step |
| An open, versioned receiver protocol | Lets other receivers join without new sender releases |
| No screen mirroring in v1 | Mirroring is a different product (encoding, latency, battery); it is on the roadmap as research, not a commitment |
