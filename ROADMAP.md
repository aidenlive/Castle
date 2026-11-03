# Roadmap

Each version ships on every platform together. Dates are set when the previous version is on hardware.

## 0.1 — Foundation (current)

Contracts, reference receiver, first implementations on every platform, website. Exit: every platform builds in CI and passes the contract fixtures; the Roku channel passes conformance on two physical Rokus.

## 0.2 — First cast on hardware

- Android and iOS: discover, pair, and play a web URL and a local video on a Roku with Castle, a Chromecast, and (iOS) an Apple TV.
- Roku: pass the hardware matrix in [hardware testing](docs/guides/hardware-testing.md).
- Exit: the success criterion in the [spec](docs/product/spec.md#success-criterion) met on the reference devices, timed.

## 0.3 — Breadth

- DLNA adapter with the first quirk table (Samsung, LG, Sony).
- Share-sheet entry on both platforms; photo slideshows; subtitles.
- iOS multicast entitlement outcome applied.

## 1.0 — Store release

- Store listings: Google Play, App Store, Roku Channel Store (after Roku confirms ECP launch policy, risk R1).
- Accessibility audit (TalkBack, VoiceOver, Roku audio guide) and the release checklist in [release](docs/guides/release.md).
- CRP v1 frozen.

## 1.1

- Google Cast Styled Media Receiver with Castle branding.
- Now Playing Live Activity (iOS), Android home-screen widget.
- DLNA media servers as a source.

## 1.2

- FCast sender adapter: every FCast receiver (desktop, Android TV, Tizen, webOS) at no cost to Castle's receiver.
- A CRP receiver for Android TV / Google TV and Fire TV.

## Research, not committed

Screen mirroring; casting across networks; a CRP web receiver for smart-TV browsers.
