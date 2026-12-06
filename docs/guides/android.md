# Android

How the Castle sender for Android is built, what each permission is for, where each part of the [architecture](../architecture.md) lives in the code, and how to test it on devices. Product behaviour is in the [specification](../product/spec.md).

**Verification status.** `:core` (pure Kotlin/JVM) was compiled and its tests run green in the authoring sandbox with `kotlinc` 2.2.21, including an end-to-end CRP run against `packages/sim`. After ADR 0014 `run.sh` was run again: 165 tests green (the CRP end-to-end test returns early without the sim), plus `LinksRepositoryTest` compiled with `kotlinc` and the bundled coroutines. The `:app` module (Compose, Cast SDK, Android framework) could not be compiled there: the sandbox has no Android SDK and no Maven access. The first CI run (`.github/workflows/android.yml`) is the first compile, lint and unit-test run of `:app`; record its result and every device result below in `.station/STATUS.md`.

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

UI (`ui.*`): one activity (`MainActivity`), state-driven navigation in `AppViewModel`, screens Home, Now Playing, Settings, Find video, and sheets for pairing, media picking, add-by-address, queue and subtitles. Every screen has a ViewModel exposing one immutable `StateFlow`, collected with `collectAsStateWithLifecycle`. Compact width shows one screen at a time; medium and expanded widths show the device list beside Now Playing or Settings.

### Appearance: looks and colour (ADR 0012, 0013)

| Part | Where |
|---|---|
| State | `data.settings.AppearanceRepository`: `Look { CINEMA, SIGNAL, GALLERY }` and the primary family, in their own DataStore file (`appearance`), exposed as `StateFlow<Appearance?>` (null only until first read). `AppContainer.appearance` |
| Theme | `ui.theme.Theme`: `CastleTheme(look, primary, dark?)`. Cinema and Signal are always dark, Gallery follows the system. Colours are `CastleColors.light/dark.withPrimary(CastlePrimaryOptions…[family])`; Material 3 slots are mapped from them. Provides `LocalLook`, `LocalLookStyle` (radii, screen-title type, caption style, control style: glass / outline / framed, hairlines) and `LocalReducedMotion` |
| Switching | `ui.components.AppearanceCrossfade` (in `MainActivity`): the app is recorded into a `GraphicsLayer`; on a change the last frame is captured (`toImageBitmap`), the new look composes underneath and the frame fades out. The app is composed once, so scroll position and screen state survive. `MainActivity` also switches the system-bar icon style with the look |
| Settings › Appearance | `ui.settings.AppearanceSection`: three look cards, each a live miniature of the real Home of that look (scaled 390 × 844 dp, font scale pinned, sample TVs), and the fifteen colour swatches (radio semantics: "Pink, selected") |
| Signature screens | One implementation per look: `ui.home.CinemaHome`, `SignalHome`, `GalleryHome`; `ui.nowplaying.CinemaNowPlaying`, `SignalNowPlaying`, `GalleryNowPlaying`. `HomeScreen` / `NowPlayingScreen` dispatch on `LocalLook` with one shared state and action set. Pixel reference: `docs/design/looks/*.dc.html` |
| Everything else | One implementation styled by the look: pairing, picker (sources, link chooser), add by address, Find video, queue, subtitles, settings, snackbars, sheets |
| Components | `ui.components`: `CastleButton` (primary / secondary / ghost / on-inverse / danger, 52 dp, full radius, press scale), `CastleIconButton`, `CastleRoundButton`, `WordButton`, `CastleCard`, `CastleChip`, `CategoryBadge` (Roku violet, Cast teal, AirPlay sky, DLNA orange), `CastleNotice`, `Caption`, `NumberCell`, `Hairline`, `CastleTextField`, `CastleSheet`, `CastleMenu` (row menus, a `Popup` in the look), `CastleDialog` (a `Dialog` in the look), `CastleSwitch`, `CastleSnackbarHost`, `ScreenTopBar`, `ScrubBar` (bar or hairline; adjustable for TalkBack), `RingScrubber` (Signal's draggable arc), `StatePanel` / `StateIllustration` (empty, offline, permission, discovering, nothing playing), `CastleMark`, `Artwork` / `GeneratedArtwork` |
| Artwork | Real thumbnails or artwork from `ArtworkLoader`; otherwise `GeneratedArtwork`, a flat geometric picture from `CastlePalette`, deterministic from the item (or receiver) id. Cinema's backdrop and glows use `Modifier.blur` on Android 12+ and radial gradients below (`blurAvailable`, also off under Robolectric) |
| Motion | TVs appear with a short stagger (`staggerIn`); the tapped TV's card is a shared element into Now Playing (`SharedTransitionLayout` around the compact screen stack, `receiverSharedBounds`); controls scale when pressed; `CONFIRM` haptic on Cast and on a successful pair (a short success moment before the picker), `CLOCK_TICK` while scrubbing. With `ANIMATOR_DURATION_SCALE == 0` screens cross-fade and the shared element, stagger movement, springs and pulses are off |
| Icon | Adaptive icon: background `neutral-950`, foreground the brand mark in pink-400 (66 dp of the 108 dp canvas), monochrome layer from `mark-knockout`. The signal is cut out as outlines with `evenOdd`, so the same path serves the foreground, the monochrome layer, the notification small icon and `CastleMark` (verified pixel-identical to `mark.svg`). The notification accent follows the chosen primary; the store icon stays pink |

No new dependencies: all of this is Compose BOM 2025.09.00 (foundation, animation, ui, material3) already in the catalog. Fonts are the platform's (the references' DM Sans and JetBrains Mono would need downloadable fonts or bundled files).

**Verification status of the UI.** The `:app` UI layer has not been compiled with the Android Gradle plugin in the authoring sandbox. It was type-checked with `kotlinc` 2.2.21 against hand-written stubs of the Compose, AndroidX and data-layer APIs it uses (frontend clean, including `ScreensUiTest`), which catches unresolved references, imports, named arguments, types and opt-ins, but not Compose-compiler rules or differences between the stubs and the real libraries. The first Android Studio build is the real check.

Dependencies are wired by hand in `AppContainer` (no DI framework).

### Finding video in web pages (ADR 0011)

[ADR 0011](../decisions/0011-find-every-playable-video.md) in three steps, stopping at the first that finds media. Known protected hosts (`core.media.ProtectedSites`: YouTube, Vimeo, Netflix, Disney+, Max, Hulu, Prime Video, Apple TV, Peacock, Paramount+) are decided first: "&lt;Site&gt; plays only in its own app…" with **Open &lt;Site&gt;** (an `ACTION_VIEW` of the link, so the site's app takes it when installed).

1. **Direct media**: extension or `Content-Type` (`UrlResolver.fromUrl` / `fromResponse`).
2. **Page reading** (`PageReader`, no scripts): media tags, JSON-LD, `og:`/`twitter:` metas, `<link rel="alternate">`, inline player configs and `data-*` JSON, `loadSource(…)`. Finds are deduplicated and ranked (`MediaRanking`: HLS, DASH, tallest MP4, other video, audio), then the receiver's supported types move first. Several finds open a chooser in the picker sheet. The rules and the cross-platform cases live in `packages/contracts/fixtures/pages/` (`cases.json`, `README.md`); `PageFixturesTest` runs every case.
3. **Find video** (`ui.findvideo`): a `WebView` (JavaScript, DOM storage, third-party cookies on). `shouldInterceptRequest` reports every request without altering it; an injected script (`CastleFind` bridge) reports `<video>`/`<audio>` sources, `blob:` MediaSource use and `requestMediaKeySystemAccess` (EME). `StreamSniffer` drops segments, byte-range chunks, ads and trackers; `SniffedStreams` keeps masters over the variants they list (the app reads each manifest, which also catches DRM). An EME request, a DRM licence POST or a DRM manifest marks the page protected and nothing is offered. Opened from the link field (**Find video**), from the picker when steps 1–2 find nothing, and automatically for a shared link that finds nothing.

Headers: a sniffed stream carries `Referer`, `Origin`, `User-Agent` and `Cookie` (from `CookieManager`) only (`StreamHeaders`, the CRP allowlist). On send, `HeaderPlan` decides: CRP receivers get them; for others the app requests the first byte with and without them and drops them when they aren't needed; a DLNA TV gets a progressive file that needs them through the phone's relay (`HttpRelaySource` on the local media server); Google Cast's Default Media Receiver can't send headers, so the person is told to choose another TV. Every web find is re-checked just before sending (`MediaResolver.prepare`: manifest DRM, signed URLs fresh). Settings → **Clear browser data** removes Find video's cookies, storage and cache.

### Recent links and favourites (ADR 0014)

[ADR 0014](../decisions/0014-recent-links-and-favorites.md): two lists of web links, on the phone only.

| Part | Where |
|---|---|
| Rules | `core.links.LinkNormalizer` (same link: scheme and host lower-cased, default port, `#fragment`, tracking parameters and a bare `/` removed; kept query parameters keep their text and order; only http(s)) and `core.links.LinkLibrary` (immutable: `visit`, `setRemember`, `removeRecent`, `clearRecents`, `favorite`, `unfavorite`, `rename`, `move`; Recent newest first, at most 100; Favourites at most 500; untitled links titled by the host without `www.`; an empty name restores the title the favourite was saved with). `LinkFixturesTest` runs every case in `packages/contracts/fixtures/links/`, the cases iOS runs; `LinkLibraryTest` covers the caps, the file and normaliser edge cases. `retitle` (not a contract operation) sets a recent's title when the page reports it after the visit |
| Storage | `data.links.LinksRepository` (`AppContainer.links`): `files/links.json`, `{ "version": 1, "remember": true, "recents": [...], "favorites": [...] }`, one `StateFlow<LinkLibrary>`, changes applied in order on one `Dispatchers.IO` worker and written atomically (temporary file, `fsync`, rename). A file that isn't a v1 library is moved to `links.json.bad` and the lists start empty. The same link again within a minute at the top of Recent counts as one opening (Find video after the picker read the page). "Remember recent links" is stored in the same file. Plain JVM: `LinksRepositoryTest` |
| Visits | `PickerViewModel.onLink` (typed, pasted, shared in, and taps on the lists), `FindVideoViewModel.onPageStarted`. Titles: `og:title` or `&lt;title&gt;` when `MediaResolver.fromLink` reads the page (`UrlResolver.pageTitle`), the WebView title in Find video |
| Sources › Link | `ui.picker.LinkLists` under the link field: **Favourites** (Edit shows move up / down; TalkBack can also move from the row's actions) and **Recent** ("site · 2 h ago · 3 visits"). Row menu (`CastleMenu`): recents Favourite / Unfavourite, Copy link, Remove; favourites Unfavourite, Rename (`CastleDialog`), Copy link. A tap runs the normal link flow. The sheet opens on the Link section when there are links |
| Find video | Star in the top bar ("Add to favourites" / "Remove from favourites", confirm haptic); filled while the page is a favourite |
| Link results | The version chooser and the protected-site message have **Save** / **Saved** |
| Settings › Links | `CastleSwitch` "Remember recent links", "Clear recent links" (confirmation dialog), the favourites count. "Clear browser data" does not touch the lists |

Backup: ADR 0014 says `links.json` is included in the device's own backup. The manifest still has `allowBackup="false"` and the data-extraction rules exclude the `file` domain, so it is **not** backed up yet; including only `links.json` (an `<include>` in both rule files and `allowBackup="true"`) is an open change for the owner to review.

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
| Protected sites | A YouTube, Vimeo and Netflix link shows "&lt;Site&gt; plays only in its own app…"; **Open &lt;Site&gt;** opens the installed app (or the browser) |
| Find video | A Brightcove or hls.js page: the panel says "Press play on the video", then lists the stream after play; **Cast this** plays on a Roku, a Chromecast and a DLNA TV; segments and pre-roll ads are not listed; back navigates inside the page before leaving |
| Find video, DRM | A page using Widevine (EME) shows the protected message and lists nothing; a FairPlay/Widevine manifest is refused |
| Find video, headers | A stream that needs its Referer/cookies plays on Roku (CRP headers) and on DLNA through the phone's relay; on Chromecast the "choose another TV" message shows; a stream that plays without headers casts to Chromecast |
| Find video, data | Sign in on a page in Find video, then Settings → Clear browser data: the next visit is signed out; nothing appears in Chrome's history; Recent and Favourites are unchanged |
| Recent links | Paste a link, share one from Chrome and open one in Find video: each appears at the top of Sources › Link › Recent with the page title (or the host), "Just now"; opening one again moves it up and shows "2 visits"; the same link with `utm_source=` or `#t=30` is one entry |
| Favourites | Star a page in Find video (haptic, star fills, TalkBack says "Remove from favourites"); Save in the version chooser and on a YouTube link's message; rename one, then clear the name: the page title returns; Edit, move one up and down; Copy link pastes the link; tapping a favourite runs the link flow |
| Settings › Links | Turn off "Remember recent links": new links are not recorded and the list stays; "Clear recent links" asks first, then empties Recent and keeps Favourites; the favourites count matches; the lists survive a force stop |
| Links, accessibility | TalkBack reads each row as "title, site, 2 h ago, 3 visits"; the row's ⋯ is "More for &lt;title&gt;"; every control is at least 48 dp; each look |
| Foreground service | Local video keeps playing with the screen off for 30 minutes; notification controls work from the lock screen; Stop removes the notification |
| Doze | `adb shell dumpsys deviceidle force-idle` during local playback: the media server keeps serving (wake and Wi-Fi locks held) |
| Multicast lock | SSDP replies arrive with the screen on; lock released when the home screen is left (`adb shell dumpsys wifi | grep -i multicast`) |
| Local network permission (SDK 37) | Explanation card at first scan; Allow grants and rescans; Deny keeps Cast devices and shows the Settings path |
| Network | Wi-Fi off shows "Connect to Wi-Fi"; guest network with client isolation shows the empty state causes; a Wi-Fi without internet still reaches the TV |
| Reconnect | Toggle Wi-Fi during playback: "Reconnecting…", then status resumes; another phone's playback is shown and not overwritten without "Replace" |
| Accessibility | TalkBack reads every row and control; the scrubber (and Signal's ring) is adjustable and speaks time; font scale 200% truncates no actions; all targets at least 48 dp; each look; colour swatches read "&lt;colour&gt;, selected" |
| Looks | Settings › Appearance: each look card shows a live miniature; choosing a look or colour applies at once with a cross-fade and keeps the scroll position; Gallery follows the system theme, Cinema and Signal stay dark; status-bar icons stay readable in each |
| Motion | TVs fade and rise in as found; tapping a TV and casting grows its card into Now Playing; haptic on Cast and on pairing; with animations off (Developer options › Animator duration scale off) everything cross-fades |
| Icon | Launcher icon (round, squircle, themed/monochrome on Android 13+), notification small icon |
| Adaptive | Tablet and unfolded foldable show list and Now Playing side by side; predictive back animates the screen |
