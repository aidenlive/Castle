# Castle for Android

The Android sender: finds TVs on the Wi-Fi and plays photos, videos, music and web streams on them. Kotlin, Jetpack Compose, Material 3; one activity; min SDK 26, target SDK 36.

| Receiver | How |
|---|---|
| Castle on Roku | CRP: pairing, signed commands, queue, long-poll status |
| Roku without the channel open | ECP launch of the channel, then CRP; never keypresses |
| Google Cast | Cast SDK, Default Media Receiver, Cast queue |
| DLNA TVs | UPnP AV with a sender-held queue |
| Apple TV | Listed, explained as not available on Android |

```sh
./gradlew :core:test :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
tools/local-core-test/run.sh     # core tests with kotlinc only, no Gradle
```

- `core/` — pure Kotlin, no third-party dependencies: CRP models, JSON, signing, client; SSDP; Roku ECP; DLNA; receiver registry; app queue; compatibility check; URL resolver, page reader and stream sniffer (ADR 0011); recent links and favourites (ADR 0014); local media server and header relay. Tested against `packages/contracts` fixtures.
- `app/` — Compose UI, discovery, adapters, pairing storage, session, foreground media service, Find video (in-app WebView).

Guide (permissions, code map, device checklist): [docs/guides/android.md](../../docs/guides/android.md). Protocol: [CRP v1](../../docs/protocol/crp-v1.md).
