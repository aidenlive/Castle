# Status

Castle 0.1.0 · draft · 2026-12-06

## What passes

`make validate` is green in this repository's development environment:

| Check | Result |
|---|---|
| Design tokens up to date; contrast pairs, both themes | Pass |
| Site generated output up to date | Pass, 66 outputs |
| Internal links | 0 broken of 6,309 |
| Site layout checks (Playwright, 390 and 1440 px, light and dark) | 0 problems in 232 runs (run by `tools/site/layout-check.mjs`, not part of `validate`) |
| Development defaults documented | Pass, 7 |
| Roku: BrighterScript + bslint | 0 errors, 0 warnings |
| Roku: unit tests (brs, QR vs npm `qrcode`, schema) | 463 passed |
| Contracts: fixtures, signing vectors, link normalisation | 85 passed |
| Reference receiver vs its conformance suite | 7 tests, 37 conformance checks passed |
| Android `:core` (kotlinc 2.2.21, local JUnit stubs) | 165 passed, including end to end against the sim with `CASTLE_SIM=1` |

## Seen on devices

Reported by the owner; not repeated in this environment.

| Item | Result |
|---|---|
| iOS app builds in Xcode and runs | Works (the Now Playing type-check error was fixed after; rebuild to confirm) |
| Android app builds in Android Studio and runs on a phone | Works |
| Roku channel side-loads | Froze on the logo (`MainScene.brs` line 107, status before the server task existed); fixed, not yet re-tested on the Roku |

## Not verified yet

Nothing below has been compiled or run. Each is first exercised by CI or by a device.

| Item | How it gets verified |
|---|---|
| Android `:app` compiles, lints, tests (Gradle, AGP 8.13, Compose BOM 2025.09, Cast 22.1) | `.github/workflows/android.yml` |
| iOS `CastleKit` `swift test` and the app build (53 Swift files parse with tree-sitter; no type check) | `.github/workflows/ios.yml` on macos-15 |
| Google Cast iOS adapter (behind `#if canImport(GoogleCast)`) | Integrating the Cast SDK; it is not compiled in CI |
| Roku sockets, `roHMAC`/`roEVPDigest`, Video node behaviour, SSDP port 1900 shared with the OS responder | Side-load + `make e2e HOST=<roku>` |
| Android `:app` looks rebuild (type-checked against API stubs, 0 errors; not built with AGP) and Find video | Android Studio build, device pass |
| iOS looks rebuild and Find video (syntax-checked only) | Xcode build, device pass |
| Roku looks, bundled fonts, tinted 9-patch images, idle motion on a low-end Roku | Side-load; console on first launch |
| Every flow in the hardware matrix | [Hardware testing](../docs/guides/hardware-testing.md) |

## Open

| Item | Owner | Note |
|---|---|---|
| Confirm the name Castle and the identifiers `com.aidenlive.castle` | Owner | [ADR 0001](../docs/decisions/0001-product-name.md) |
| Choose a licence | Owner | LICENSE reserves all rights until then |
| Roku: is ECP `launch` from a mobile app allowed? | Release lead | Risk R1; ask Roku partner support before certification |
| Apple multicast entitlement request | Owner | Request text in [iOS guide](../docs/guides/ios.md); without it iOS has no DLNA |
| Google Cast developer account; Styled Media Receiver | Owner | v1.1 |
| First CI run on GitHub: fix compile errors in Android `:app` and iOS | Engineering | Expected to need small fixes |
| CRP: optional `receiver.serial` in Info, so ECP and CRP rows for one Roku merge without relying on IP | Protocol | Raised by the Android build; additive |
| CRP: the 64 KiB body cap cannot hold a 200-item queue with long URLs | Protocol | Decide: raise the cap or lower `maxItems` before v1 freezes |
| CRP: `videoCodecs` is free text with no profile or bit depth | Protocol | Define a vocabulary before v1 freezes |
| Session restore after Android process death (spec F5) | Android | Re-attach works only while the process lives |
| iOS share extension cannot open the app | iOS | Items wait in the app group until Castle opens |
| iOS lock-screen controls only for AirPlay; Live Activity not built | iOS | v1.1 |
| Android uses system fonts, not DM Sans / JetBrains Mono (Roku and the site bundle them) | Android | Bundle the OFL fonts in `res/font` |
| Look sizes (display type, margins) live in look code, not tokens | Design | Add a `looks` block to tokens.json and generate them |
| Phone → TV sync of look and colour | Protocol | Additive CRP command after v1 |
| Android backup of `links.json` (iOS backs it up; Android has `allowBackup="false"`) | Owner | ADR 0014 |
| Recent links and favourites UI on Android and iOS (core tested: Android 165/165, fixtures 85/85; UI not compiled) | Engineering | First Android Studio and Xcode build |
| DLNA quirk table is empty | Engineering | Fill from hardware testing |

## Jobs

| Job | Status |
|---|---|
| [001-foundation](jobs/001-foundation/SESSION.md) | DONE |
