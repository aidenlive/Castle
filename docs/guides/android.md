# Android

How the Castle sender for Android is built, what each permission is for, where each part of the [architecture](../architecture.md) lives in the code, and how to test it on devices. Product behaviour is in the [specification](../product/spec.md).

**Verification status.** `:core` (pure Kotlin/JVM) was compiled and its 123 tests run green in the authoring sandbox with `kotlinc` 2.2.21, including an end-to-end CRP run against `packages/sim`. The `:app` module (Compose, Cast SDK, Android framework) could not be compiled there: the sandbox has no Android SDK and no Maven access. The first CI run (`.github/workflows/android.yml`) is the first compile, lint and unit-test run of `:app`; record its result and every device result below in `.station/STATUS.md`.

## Build and run

Requirements: JDK 17 or later (CI uses 21), Android SDK with platform 36, Android Studio Narwhal or later.

```sh
cd apps/android
./gradlew :core:test                 # protocol core, no emulator
./gradlew :app:testDebugUnitTest     # ViewModel and Compose UI tests (Robolectric)
./gradlew :app:lintDebug
./gradlew :app:installDebug          # to a connected device
```

Without Gradle (sandboxes, quick checks), the core runs on `kotlinc` alone:

```sh
apps/android/tools/local-core-test/run.sh               # unit tests
CASTLE_SIM=1 apps/android/tools/local-core-test/run.sh  # plus the CRP end-to-end test against packages/sim
```

`run.sh` compiles `core/src/main`, `core/src/test`, stub `org.junit` annotations and a small reflective runner, then runs every `@Test`. The same test sources compile against real JUnit 4 in Gradle.

### Build settings

| `BuildConfig` field | Default | Effect |
|---|---|---|
| `CASTLE_CAST_APP_ID` | `CC1AD845` | Google Cast receiver app id: the Default Media Receiver ([ADR 0009](../decisions/0009-google-cast-default-receiver.md)) |
| `CASTLE_ROKU_CHANNEL_ID` | `dev` | Channel id for the ECP launch: `dev` for a side-loaded channel, the store id once published (crp-v1 #8) |
| `CASTLE_ROKU_STORE_URL` | empty | When set, "Get Castle for Roku" opens it; when empty, the app shows install steps only |

Set them in `app/build.gradle.kts`.

### Against the reference receiver

`packages/sim` is a complete CRP receiver. Run it on a computer on the same Wi-Fi as the phone:

```sh
node packages/sim/bin/castle-sim.mjs receiver --ssdp --pin 1234
```

It appears under **Nearby** (SSDP, or the /24 sweep). Pair with PIN 1234, or open the printed `castle://pair?…` URL on the phone (`adb shell am start -d '<url>'`) to pair by code.

## Code map

Module names follow the architecture's sender core. Package root `com.aidenlive.castle`.

| Architecture module | `:core` (pure Kotlin, tested in the sandbox) | `:app` (Android) |
|---|---|---|
| Contracts / codec | `core.json.CrpJson` (strict JSON), `core.crp.Models` (every `$defs` type), `core.crp.Signing` (HMAC, canonical string, clock offset), `core.crp.CrpClient`, `core.crp.PairingLink` | — |
| **Discovery** | `core.ssdp.Ssdp`, `core.discovery.SubnetSweep`, `core.receiver.ReceiverRegistry` (merge by identity, best endpoint) | `data.discovery`: `DiscoveryRepository`, `SsdpSource` (multicast lock), `NsdSource` (`_castle._tcp`, `_airplay._tcp`), `SweepSource`, `CastRouteSource` (MediaRouter), `EndpointProber` |
| **Adapters** | `core.roku.RokuEcp`, `core.dlna` (description, SOAP, DIDL-Lite, quirk table) | `data.adapters`: `CrpAdapter`, `CastAdapter`, `DlnaAdapter`, `RokuEcpLauncher` behind `ReceiverAdapter` / `Connection` |
| **Pairing** | `core.crp.PairingLink` | `data.pairing`: `PairingStore` (DataStore + Keystore AES-GCM), `PairingRepository` |
| **Session** | `core.session.AppQueue` | `data.session.CastSession` |
| **Media** | `core.media`: `UrlResolver`, `PageReader`, `MediaRanking`, `ProtectedSites`, `StreamSniffer` + `SniffedStreams`, `StreamHeaders`, `ManifestInspector`, `CompatibilityCheck`, `MimeTypes` | `data.media`: `MediaResolver` (Photo Picker / SAF / share URIs, MediaExtractor probe, URL fetch), `HeaderPlan`, `ArtworkLoader`; `data.browser.BrowserData`; `ui.findvideo` |
| **Serve** | `core.serve.MediaServer`, `core.serve.HttpRelaySource` | `data.serve`: `LocalMediaHost` (local files, header relay for DLNA), `CastleSessionService` (foreground service, MediaSession, notification, Wi-Fi and wake locks) |

UI (`ui.*`): one activity (`MainActivity`), state-driven navigation in `AppViewModel`, screens Home, Now Playing, Settings, and sheets for pairing, media picking, add-by-address, queue and subtitles. Every screen has a ViewModel exposing one immutable `StateFlow`, collected with `collectAsStateWithLifecycle`. `ui.theme.Theme` maps the generated `CastleTokens.kt` onto Material 3 (light and dark, dynamic colour off). Compact width shows one screen; medium and expanded widths show the device list beside Now Playing or Settings.

Dependencies are wired by hand in `AppContainer` (no DI framework).

### Finding video in web pages (ADR 0011)

[ADR 0011](../decisions/0011-find-every-playable-video.md) in three steps, stopping at the first that finds media. Known protected hosts (`core.media.ProtectedSites`: YouTube, Vimeo, Netflix, Disney+, Max, Hulu, Prime Video, Apple TV, Peacock, Paramount+) are decided first: "<Site> plays only in its own app…" with **Open <Site>** (an `ACTION_VIEW` of the link, so the site's app takes it when installed).

1. **Direct media**: extension or `Content-Type` (`UrlResolver.fromUrl` / `fromResponse`).
2. **Page reading** (`PageReader`, no scripts): media tags, JSON-LD, `og:`/`twitter:` metas, `<link rel="alternate">`, inline player configs and `data-*` JSON, `loadSource(…)`. Finds are deduplicated and ranked (`MediaRanking`: HLS, DASH, tallest MP4, other video, audio), then the receiver's supported types move first. Several finds open a chooser in the picker sheet. The rules and the cross-platform cases live in `packages/contracts/fixtures/pages/` (`cases.json`, `README.md`); `PageFixturesTest` runs every case.
3. **Find video** (`ui.findvideo`): a `WebView` (JavaScript, DOM storage, third-party cookies on). `shouldInterceptRequest` reports every request without altering it; an injected script (`CastleFind` bridge) reports `<video>`/`<audio>` sources, `blob:` MediaSource use and `requestMediaKeySystemAccess` (EME). `StreamSniffer` drops segments, byte-range chunks, ads and trackers; `SniffedStreams` keeps masters over the variants they list (the app reads each manifest, which also catches DRM). An EME request, a DRM licence POST or a DRM manifest marks the page protected and nothing is offered. Opened from the link field (**Find video**), from the picker when steps 1–2 find nothing, and automatically for a shared link that finds nothing.

Headers: a sniffed stream carries `Referer`, `Origin`, `User-Agent` and `Cookie` (from `CookieManager`) only (`StreamHeaders`, the CRP allowlist). On send, `HeaderPlan` decides: CRP receivers get them; for others the app requests the first byte with and without them and drops them when they aren't needed; a DLNA TV gets a progressive file that needs them through the phone's relay (`HttpRelaySource` on the local media server); Google Cast's Default Media Receiver can't send headers, so the person is told to choose another TV. Every web find is re-checked just before sending (`MediaResolver.prepare`: manifest DRM, signed URLs fresh). Settings → **Clear browser data** removes Find video's cookies, storage and cache.

## Permissions

| Permission | Why |
|---|---|
| `INTERNET` | CRP, ECP, DLNA SOAP, page reading for shared links, the Find video browser, the local media server |
| `ACCESS_NETWORK_STATE` | Follow the Wi-Fi network; bind to it when it has no internet so the LAN stays reachable |
| `ACCESS_WIFI_STATE` | Wi-Fi IPv4 address for the sweep and the media server's bind address |
| `CHANGE_WIFI_MULTICAST_STATE` | `MulticastLock` while SSDP runs, or Wi-Fi drivers drop multicast replies |
| `WAKE_LOCK` | Partial wake lock and Wi-Fi lock while the phone serves a local file |
| `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | `CastleSessionService` keeps the session, media server and notification alive in the background (feasibility R6) |
| `POST_NOTIFICATIONS` | The media notification on Android 13+. Without it the session still works |
| `ACCESS_LOCAL_NETWORK` | Android 17 local network permission (feasibility R5). Declared now; requested at the first scan for non-Cast devices when the device runs SDK 37 or later, after an in-app explanation. Raising `targetSdk` to 37 is the only change needed |

No storage permission: photos come from the Photo Picker and files from the Storage Access Framework.

Cleartext HTTP is allowed app-wide (`res/xml/network_security_config.xml`): LAN receivers are plain HTTP on arbitrary private addresses (CRP has no TLS and relies on request signing).

## Device test checklist

Record each run in `.station/STATUS.md` and the matrix in [hardware testing](hardware-testing.md).

**Phones**: Pixel (stock) and Samsung (One UI), on Android 8.0, 12, 14 and 16; one Android 17 device or emulator image with `targetSdk` raised to 37 for the permission path.

| Area | Check |
|---|---|
| First launch | Device list is the home screen; cold start to list under 1 s; no prompts before the list |
| Chromecast | Appears under Ready within 2 s; plays an MP4 link, an HLS link and a local video; queue next/previous; subtitles (WebVTT); volume; Stop clears the queue |
| Roku with Castle | Found by SSDP and by sweep (disable multicast on the router to test the sweep); PIN pairing, wrong PIN keeps the digits and shakes, expired PIN offers New PIN, five wrong PINs lock; QR pairing from the idle screen via the camera; long-poll status within 1 s; seek ±10/30 s |
| Roku without Castle running | ECP launch starts the channel and pairing continues; Limited mode shows the settings path; not installed shows install steps |
| DLNA TV (Samsung, LG or Sony) | Found by SSDP; local MP4 and photo slideshow advance; seek; volume; a model that refuses a format shows the receiver's error. Add tested models to `DlnaQuirks` only after testing |
| Apple TV | Listed as "AirPlay only" with the explanation sheet |
| Compatibility | An MKV or HEVC 10-bit file is listed as left out with its reason, never silently dropped |
| Share sheet | Share a video from Photos, several images from Files, and a page URL from Chrome; a page Castle can't read opens Find video by itself |
| Page reading | A news page with JW Player or Video.js casts from the link field without Find video; a page with an MP4 and an HLS find shows the chooser with HLS first; a Cast receiver lists WebM last and marked |
| Protected sites | A YouTube, Vimeo and Netflix link shows "<Site> plays only in its own app…"; **Open <Site>** opens the installed app (or the browser) |
| Find video | A Brightcove or hls.js page: the panel says "Press play on the video", then lists the stream after play; **Cast this** plays on a Roku, a Chromecast and a DLNA TV; segments and pre-roll ads are not listed; back navigates inside the page before leaving |
| Find video, DRM | A page using Widevine (EME) shows the protected message and lists nothing; a FairPlay/Widevine manifest is refused |
| Find video, headers | A stream that needs its Referer/cookies plays on Roku (CRP headers) and on DLNA through the phone's relay; on Chromecast the "choose another TV" message shows; a stream that plays without headers casts to Chromecast |
| Find video, data | Sign in on a page in Find video, then Settings → Clear browser data: the next visit is signed out; nothing appears in Chrome's history |
| Foreground service | Local video keeps playing with the screen off for 30 minutes; notification controls work from the lock screen; Stop removes the notification |
| Doze | `adb shell dumpsys deviceidle force-idle` during local playback: the media server keeps serving (wake and Wi-Fi locks held) |
| Multicast lock | SSDP replies arrive with the screen on; lock released when the home screen is left (`adb shell dumpsys wifi | grep -i multicast`) |
| Local network permission (SDK 37) | Explanation card at first scan; Allow grants and rescans; Deny keeps Cast devices and shows the Settings path |
| Network | Wi-Fi off shows "Connect to Wi-Fi"; guest network with client isolation shows the empty state causes; a Wi-Fi without internet still reaches the TV |
| Reconnect | Toggle Wi-Fi during playback: "Reconnecting…", then status resumes; another phone's playback is shown and not overwritten without "Replace" |
| Accessibility | TalkBack reads every row and control; the scrubber is adjustable and speaks time; font scale 200% truncates no actions; all targets at least 48 dp; dark theme |
| Adaptive | Tablet and unfolded foldable show list and Now Playing side by side; predictive back animates the screen |
