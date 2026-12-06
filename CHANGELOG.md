# Changelog

## 0.1.0 — in development

The foundation release. Nothing is in a store yet.

- Research: competitive landscape, protocol analysis, platform feasibility with eight named risks.
- Product specification, architecture, and ten decision records.
- Castle Receiver Protocol v1: specification, JSON Schema, 52 conformance fixtures, HMAC signing vectors.
- `packages/sim`: reference CRP receiver and a 37-check conformance runner.
- Design tokens (Neue 2.0.0 with Castle overrides) generated for CSS, Kotlin, Swift and BrightScript, with contrast checks.
- First implementations of the Roku channel, the Android app, the iOS app, and the website. See [STATUS](.station/STATUS.md) for what is verified.
- Looks (ADR 0013): Cinema by default, Signal and Gallery in Settings › Appearance, with fifteen primary colours; colour system rebuilt on OKLCH with a pure white to pure black neutral scale.
- Find video (ADR 0011): an in-app browser that finds every playable stream on a page; DRM-protected video is never cast.
- Recent links and favourites (ADR 0014), with shared normalisation fixtures.
- Landing page: themed header, live hero demo (phone to TV), looks and colour sections, scroll and hover motion; the README hero shows the demo playing.
- Fixes from first device runs: Android `NowPlayingViewModel`, the Roku start-up crash, Swift concurrency and type-check errors on iOS.
