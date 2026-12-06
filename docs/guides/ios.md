# iOS and iPadOS

How the Castle sender for iPhone and iPad is built, what each permission and entitlement is for, how to add Google Cast, and how to test it on devices. Product behaviour is in the [specification](../product/spec.md); module names follow the [architecture](../architecture.md).

**Verification status.** The code was written without a Swift toolchain (the authoring sandbox had none). Nothing in `apps/ios` has been compiled or run yet. The first CI run on `macos-15` (`.github/workflows/ios.yml`) is the first compile; record its result and every device result below in `.station/STATUS.md`.

## Build and run

Requirements: macOS with Xcode 16 or later (Swift 6), [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cd apps/ios
(cd CastleKit && swift test)      # the core, on macOS, no simulator needed
brew install xcodegen
xcodegen generate                 # writes Castle.xcodeproj (git-ignored)
open Castle.xcodeproj             # scheme "Castle"
```

Unsigned simulator build, as CI runs it:

```sh
xcodebuild -project Castle.xcodeproj -scheme Castle \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

To run on a device, set your team in Xcode (or `DEVELOPMENT_TEAM` in `project.yml`, locally) and register the App ID `com.aidenlive.castle`, the extension `com.aidenlive.castle.share` and the app group `group.com.aidenlive.castle`.

### Build switches

| Setting | Default | Effect |
|---|---|---|
| `CASTLE_MULTICAST` | `NO` | `YES` signs with `Castle/Castle-Multicast.entitlements` and compiles the SSDP multicast path (`#if CASTLE_MULTICAST`). Only after Apple grants the entitlement |
| `CASTLE_CAST_APP_ID` | `CC1AD845` | Google Cast receiver application id (Default Media Receiver, [ADR 0009](../decisions/0009-google-cast-default-receiver.md)). Also expands the Bonjour entry `_$(CASTLE_CAST_APP_ID)._googlecast._tcp` |
| `CASTLE_ROKU_CHANNEL_ID` | `dev` | The channel id ECP launches: `dev` for a side-loaded channel, the store id once published |

Pass any of them on the `xcodebuild` command line, e.g. `CASTLE_MULTICAST=YES`.

### Against the reference receiver

`packages/sim` is a complete CRP receiver. The iOS Simulator shares the Mac's network, so the app pairs with a sim on the same Mac:

```sh
cd packages/sim
node bin/castle-sim.mjs receiver --pin 1234           # http://<mac-lan-ip>:47630/crp/v1/info
node bin/castle-sim.mjs receiver --pin 1234 --ssdp    # also answers SSDP (unicast and multicast)
```

In the app: wait for the sweep to find "Castle Simulator" (or tap **Add by address** and type the Mac's LAN address), tap it, type `1234`. The sim prints a `castle://pair?…` link too; open it in the Simulator (`xcrun simctl openurl booted '<link>'`) to test QR pairing. The sim is the behavioural reference for the client: duplicate command ids return the cached result, `play`/`pause`/`seek` with nothing loaded answer `409 conflict`, `next` past the end with repeat off gives state `ended`, a fifth concurrent long-poll is `429 rate_limited`. The client keeps exactly one long-poll per session; each status stream, and every retry after a failure, starts with an immediate read so a restarted receiver (new `bootId`, `seq` back at 0) is adopted at once. When `info.pairing.required` is `false` the client sends unsigned requests.

## Code map

The six sender modules from the architecture, with their iOS homes. Everything in `CastleKit` is Foundation-only (plus CryptoKit and Network where present) and tested by `swift test`.

| Module | CastleKit (tested) | App target |
|---|---|---|
| Discovery | `Discovery/SSDP.swift` (M-SEARCH builder, response/NOTIFY parser), `SsdpSocket.swift` (BSD UDP, unicast and multicast), `SubnetSweep.swift` (/24 targets, 32 at a time, 600 ms; `LocalNetwork` Wi-Fi address), `ReceiverRegistry.swift` (actor, merge by identity) | `Discovery/DiscoveryService.swift` (Bonjour `NWBrowser`, scan orchestration, Local Network denial detection) |
| Adapters | `CRP/CrpClient.swift`, `Adapters/CrpAdapter.swift` (long-poll status), `RokuEcp.swift` (device-info, launch, Limited-mode detection), `Dlna.swift` + `DlnaAdapter.swift` (description, SOAP, DIDL-Lite, polling), `ReceiverAdapter.swift` (the interface) | `Adapters/AirPlayAdapter.swift` (`AVPlayer`, route monitor, `AVRoutePickerView`), `Adapters/CastAdapter.swift` (Google Cast behind `#if canImport(GoogleCast)`) |
| Pairing | `Pairing/PairingStore.swift` (Keychain store), `PairingLink.swift` (`castle://pair`) | `Pairing/PairingFlow.swift`, `PairingSheet.swift` (4 PIN cells) |
| Session | `Session/AppQueue.swift` (sender-held queue, CRP rules) | `Session/CastSession.swift`, `NowPlayingCenter.swift` |
| Media | `Media/MediaTypes.swift`, `CompatibilityCheck.swift` (reasons in words), `UrlResolver.swift` (ADR 0011 steps 1–2), `PageReader.swift` (page reading, ranking), `ProtectedSites.swift`, `ManifestInspector.swift` (DRM, master/rendition), `StreamSniffer.swift` (`StreamSniffer`, `StreamCollector`), `StreamHeaders.swift` (header capture, need probe, per-receiver policy) | `Media/MediaImport.swift` (PhotosPicker `Transferable`, Files, AVFoundation inspection), `FindVideo/` (in-app browser, ADR 0011 step 3) |
| Serve | `Serve/MediaServer.swift` (`NWListener`, GET/HEAD, single Range 206/416, CORS `*`, 128-bit tokens), `HTTPMessage.swift` | started on first local item, stopped with the session |

CRP types mirror `packages/contracts/schema/crp-v1.schema.json`: unknown fields are ignored, enum values are strict, and `validate()` checks lengths, patterns, ranges and the `oneOf` rules. `CrpCodec` encodes with sorted keys so the signed bytes are deterministic. Tests read `packages/contracts/fixtures` in place.

Screens follow the three looks ([ADR 0013](../decisions/0013-looks.md)); see **Appearance** below. `Screens/Home/` (`HomeView` wires `HomeContent`/`HomeActions` to the app model; `CinemaHome`, `SignalHome`, `GalleryHome` are presentational), `Screens/NowPlaying/` (`NowPlayingView` container, `CinemaNowPlaying`, `SignalNowPlaying`, `GalleryNowPlaying`, `QueueView`, `MiniPlayer`), `MediaSourcesSheet.swift` (Photos, Files, Link with Favourites and Recent, link chooser, compatibility review), `AddByAddressSheet.swift`, `SettingsView.swift` (Appearance, paired TVs, discovery facts, Links, Find video, about). iPad uses `NavigationSplitView` (Home beside Now Playing); iPhone presents Now Playing full screen after any other sheet has closed.

## Appearance (looks and colour)

- **State.** `Shared/Appearance.swift`: `Look` (`cinema` default, `signal`, `gallery`) and the primary family, in the app group's `UserDefaults` (`appearance.look`, `appearance.primary`) so the share extension matches. `Appearance` is `@MainActor @Observable`, injected with `.environment(appearance)`; it reloads when the app becomes active.
- **Theme.** `Design/Theme.swift`: `CastleTheme.resolve(look:family:systemIsDark:increasedContrast:reduceTransparency:)` builds every colour from `CastleColors.light/dark.withPrimary(CastlePrimaryOptions…)`; views read `@Environment(\.castleTheme)`. `.castleTheme(look:family:)` provides it, forces dark for Cinema and Signal (environment plus the window's `overrideUserInterfaceStyle`, which also hands control back to the system for Gallery; `preferredColorScheme(nil)` does not reliably) and tints with the primary. Increase Contrast strengthens hairlines and muted text; Reduce Transparency swaps glass for solid surfaces. Reference sizes from `docs/design/looks/*.dc.html` live in `LookMetrics`; no screen carries raw colours.
- **Components** (`Design/Components/`): `CastleButtonStyle` (primary, secondary, quiet, on-inverse, destructive), `CastleIconButtonStyle`/`IconButton` (44 pt+), `CastleChipStyle`, `castleCard`, `CastleSection`/`CastleRow`/`ValueRow`, `CategoryBadge`, `StatusDot`, `Callout`, `castleGlass` (Liquid Glass on iOS 26, `.ultraThinMaterial` before, solid with Reduce Transparency; chrome only), `castleField`, `SheetHeader`/`castleSheetChrome`, `LinearScrubber`, `RingScrubber`, `SessionScrubber` (adjustable, spoken time), `ArtworkView` (artwork URL, the photo, a local video's first frame or a song's embedded art, else `GeneratedArtwork`: flat shapes from the palette, deterministic per item), `AmbientGlow`, `CastleMarkShape` (the brand geometry, signal knocked out with `Path.subtracting`).
- **Motion.** `staggeredReveal` as TVs are found; Now Playing zooms out of the tapped TV or the mini player (`matchedTransitionSource`/`navigationTransition(.zoom)`, iOS 18, availability-checked; pull down to close otherwise); `sensoryFeedback` on cast, pair, wrong PIN, scrub and seek. Reduce Motion: no zoom, no drift or ripples, cross-fades.
- **Settings › Appearance** shows each look's real Home view with sample screens (`HomeContent.sample`), scaled from 390 × 844, and the fifteen primary swatches with VoiceOver names and the selected trait.
- **Icon.** `AppIcon` is `packages/design/brand/app-icon-1024.png` with a dark variant (same image) and a tinted variant (grayscale, generated from it). `AccentColor` is pink; the launch background is black.

## Find video (ADR 0011)

A link resolves in widening steps: a known protected platform is named first (`ProtectedSites`: "YouTube plays only in its own app" with **Open YouTube**); a media URL or `Content-Type` plays directly; otherwise `PageReader` reads the HTML without running scripts, following the shared contract in `packages/contracts/fixtures/pages/README.md` (tests run every case in `cases.json`). HLS/DASH finds are fetched once and refused if the manifest signals DRM. One find casts, several open a chooser (best first, receiver-supported first), none open **Find video**.

Find video (`Castle/FindVideo/`) is a `WKWebView` on its own persistent `WKWebsiteDataStore(forIdentifier:)`, cleared by Settings › Find video › **Clear browser data**. WKWebView can't see network requests, so `FindVideoScript` (document start, all frames, page content world) wraps `fetch`, `XMLHttpRequest`, media-element `src`/`play`, `URL.createObjectURL(MediaSource)` (MSE: the manifest fetched just before) and `requestMediaKeySystemAccess`/`WebKitMediaKeys` (EME: nothing is offered), and posts candidate URLs to a `WKScriptMessageHandler`. `StreamCollector` drops segments, init chunks, captions, ads and trackers, folds a master's renditions into it and removes DRM manifests. **Cast this** builds `MediaItem.headers` just before sending: `Referer` = the frame's address, `Origin` when cross-origin, `User-Agent` = `navigator.userAgent`, `Cookie` from the store's cookies for the stream host; only those four names, each ≤ 4096 characters. Opened from the Link section, from Home ("Find video on a web page"), or by the share sheet: the extension resolves a single shared link, and when steps 1–2 find nothing the app opens it in Find video on next launch (an extension can't open its app).

Headers by receiver (`HeaderPolicy`): the Castle channel sends them (CRP `requestHeaders`). For others Castle first asks the stream's server for 2 KB without headers; if it answers, headers are dropped and any TV can play it. Google Cast's Default Media Receiver can't send headers, so a stream that needs them is refused on Cast with a sentence pointing to the Castle channel. AirPlay gets cookies only, through `AVURLAssetHTTPCookiesKey` (documented); the undocumented header-dictionary option is not used, so a Referer-locked stream is refused on AirPlay with an explanation. `NSAllowsArbitraryLoadsInWebContent` lets Find video open plain-http pages; the resolver's own fetches stay ATS-protected.

## Recent links and favourites (ADR 0014)

[ADR 0014](../decisions/0014-recent-links-and-favorites.md). The rules are `CastleKit/Links/` (`LinkNormalizer`, `LinkLibrary`, `LinkLibraryFile`), tested against every case in `packages/contracts/fixtures/links/` (`LinkLibraryTests`). Kept query parameters keep their original text and order: the normaliser works on the raw query, so nothing is re-encoded.

- **Storage.** `links.json` (`{ "version": 1, "recents": [...], "favorites": [...] }`) in the app group container (`Shared/LinksFile.swift`), so the share extension records shared links itself; it is in the device backup. A file that can't be read is moved to `links.json.bad` and the lists start empty. "Remember recent links" is `links.remember` in the app group's defaults, honoured by the extension too.
- **Store.** `Castle/Links/LinksStore.swift`, `@MainActor @Observable`, owned by `AppModel` (`model.links`). Each change writes the whole file atomically on a detached task, chained so writes land in order; the store reloads when the app becomes active (picking up the extension's visits) unless a local change happened meanwhile.
- **Visits.** Typed or pasted links and taps on the lists (`SourcesModel.importLink`, one visit per link, titled by the page's `og:title`/`<title>` when the resolver read it: `ResolvedMedia.pageTitle`); shared links (the extension); every main-frame load in Find video, titled by `WKWebView.title` (a page already recorded where it entered the flow, or reloaded, only updates its title; the address field's search page is not recorded).
- **UI.** Sources › Link: the field, then **Favourites** (Edit reorders with `.onMove`) and **Recent** (newest first; site, `RelativeDateTimeFormatter` time, visit count above one). Rows have a context menu and swipe actions (Favourite/Unfavourite, Rename, Copy link, Remove); the sheet is a plain `List` with Castle-drawn rows so swipe and reorder work. Find video's top bar has a star ("Add to favourites" / "Remove from favourites" for VoiceOver, with haptics). The version chooser and the protected-site message offer **Save**. Settings › Links: Remember toggle, Clear recent links (confirmed), favourites count.

## Info.plist and entitlements

| Key | Value | Why |
|---|---|---|
| `NSLocalNetworkUsageDescription` | "Castle looks for TVs and speakers on your Wi-Fi and sends them the videos, photos and music you choose." | Every LAN feature: Bonjour, the sweep, unicast SSDP, CRP, DLNA, the media server |
| `NSBonjourServices` | `_castle._tcp`, `_googlecast._tcp`, `_CC1AD845._googlecast._tcp` (via `CASTLE_CAST_APP_ID`) | iOS only lets an app browse the service types it declares. The app-id form is what the Cast SDK browses for |
| `NSAppTransportSecurity` › `NSAllowsLocalNetworking` | `true` | CRP and DLNA are plain HTTP on the LAN by design (CRP integrity is request signing) |
| `NSAppTransportSecurity` › `NSAllowsArbitraryLoadsInWebContent` | `true` | Find video is a browser: people open plain-http news and studio pages in it |
| `NSAppTransportSecurity` › `NSAllowsArbitraryLoadsForMedia` | `true` | `AVPlayer` (AirPlay path) may play `http` media URLs a user pastes. Page fetches by the URL resolver stay ATS-protected: plain-`http` pages that are not direct media are refused with a reason |
| `CFBundleURLTypes` | `castle` | `castle://pair?r=…&h=…&p=…&c=…&n=…` from the TV's QR code, opened by the system Camera. No in-app scanner, so no camera permission |
| `UIBackgroundModes` | `audio` | Keeps AirPlay playback (the app's own `AVPlayer`) running when locked |
| `ITSAppUsesNonExemptEncryption` | `false` | HMAC-SHA256 authentication only |
| `PrivacyInfo.xcprivacy` | No tracking, no collected data; `UserDefaults` reason `CA92.1` | The sender id is kept in `UserDefaults` |

| Entitlements file | Contents | Used when |
|---|---|---|
| `Castle/Castle.entitlements` | App group `group.com.aidenlive.castle` | Default |
| `Castle/Castle-Multicast.entitlements` | App group + `com.apple.developer.networking.multicast` | `CASTLE_MULTICAST=YES`, only after Apple approves. With an unapproved entitlement, signing fails |
| `CastleShare/CastleShare.entitlements` | App group | Always |

Pairing secrets are generic-password Keychain items (`com.aidenlive.castle.crp-pairing`, one per receiver, `AfterFirstUnlockThisDeviceOnly`, not synced).

### Discovery without the multicast entitlement

Per [ADR 0007](../decisions/0007-discovery-strategy.md) and feasibility R3, a default build finds receivers with: Bonjour (`_castle._tcp`, `_googlecast._tcp`); the system AirPlay picker; the last address of each paired receiver (the fast path to "Ready"); unicast SSDP M-SEARCH sent to every host of the /24 (CRP and DLNA MediaRenderer targets; renderers that answer unicast M-SEARCH appear); the CRP (47630) and Roku ECP (8060) sweep; QR pairing; and **Add by address**. With the entitlement, multicast M-SEARCH for CRP, `roku:ecp` and MediaRenderer is added.

### Multicast entitlement request

Submit at <https://developer.apple.com/contact/request/networking-multicast> for App ID `com.aidenlive.castle`:

> **App:** Castle (com.aidenlive.castle), a casting app that plays the user's own photos, videos, music and web video links on TVs and speakers on their home network.
>
> **Why multicast is required:** Castle supports UPnP AV / DLNA media renderers: smart TVs from Samsung, LG, Sony and Philips, game consoles, Kodi and many AV receivers. The UPnP Device Architecture defines SSDP as their only discovery mechanism: a client sends `M-SEARCH` to `239.255.255.250:1900` for `urn:schemas-upnp-org:device:MediaRenderer:1`, and renderers announce themselves with `NOTIFY` to the same group. These renderers do not advertise Bonjour services, so `NWBrowser` cannot find them. Many older renderers ignore unicast M-SEARCH (a UPnP 1.1 addition), so a unicast scan misses them. Castle also uses SSDP to find Roku players (`ST: roku:ecp`), which have no Bonjour presence, and Castle's own Roku channel, which announces itself with SSDP because Roku channels cannot advertise mDNS.
>
> **What Castle does already without it:** Bonjour for Google Cast and Castle receivers, the system AirPlay picker, unicast M-SEARCH and an HTTP probe of the local /24, QR-code pairing and manual address entry. The entitlement closes the gap for DLNA renderers that answer only multicast SSDP.
>
> **Traffic:** One M-SEARCH burst (three search targets) when the user opens the device list or pulls to refresh, and listening for `NOTIFY` while the app is in the foreground. Only `239.255.255.250:1900`; no other multicast groups, no broadcast, nothing sent off the local network. No data is collected; the app has no server.

## Google Cast

The Google Cast iOS SDK is distributed through CocoaPods or as a manual xcframework, not Swift Package Manager. The default build has no SDK: Cast devices still appear (Bonjour finds them) with the state "Google Cast unavailable in this build", and tapping one explains why. Code that needs the SDK is inside `#if canImport(GoogleCast)` in `Castle/Adapters/CastAdapter.swift`. **That code has never been compiled**; check it against the SDK version you link.

To build with Cast:

1. Get the SDK (current guide: <https://developers.google.com/cast/docs/ios_sender>). Either:
   - **CocoaPods:** after `xcodegen generate`, add a `Podfile` next to `project.yml`:
     ```ruby
     platform :ios, '17.0'
     target 'Castle' do
       use_frameworks!
       pod 'google-cast-sdk'
     end
     ```
     then `pod install` and open `Castle.xcworkspace`. Re-run `pod install` after every `xcodegen generate` (XcodeGen rewrites the project), or move to a `postGenCommand: pod install` in `project.yml`.
   - **Manual xcframework:** download `GoogleCast.xcframework`, put it in `apps/ios/Vendor/` (keep it out of git; add the path to `.gitignore`) and add to the `Castle` target's dependencies in `project.yml`: `- framework: Vendor/GoogleCast.xcframework` with `embed: true`.
2. `CastRuntime.configure()` (already called at launch) creates the `GCKCastContext` with `GCKDiscoveryCriteria(applicationID: CASTLE_CAST_APP_ID)`, i.e. `kGCKDefaultMediaReceiverApplicationID` (`CC1AD845`) unless overridden.
3. `NSBonjourServices` already lists `_googlecast._tcp` and `_<APPID>._googlecast._tcp`; `NSLocalNetworkUsageDescription` is present. If you change `CASTLE_CAST_APP_ID`, nothing else needs editing.
4. Device identity: Castle keys Cast devices by the Bonjour TXT `id`; the adapter looks the device up by `GCKDevice.deviceID`. Confirm on a device that these match (they are expected to be the same value).

## Device test checklist

Run on hardware; simulators cannot do AirPlay, Cast or multicast. Shared matrix and conformance runner: [hardware testing](hardware-testing.md). Record results in `.station/STATUS.md`.

| # | Setup | Do | Expect |
|---|---|---|---|
| I1 | iPhone on iOS 17, iOS 18 and iOS 26 | Fresh install, open | Local Network prompt with the usage text; device list within 2 s for paired receivers |
| I2 | iPad (regular width), portrait and landscape | Open, cast, rotate | Split view: list beside Now Playing; nothing truncated at the largest Dynamic Type size |
| I3 | Any | Deny Local Network at the prompt | Red "Local Network is off" callout with Open Settings; empty state cause 2 says so; re-enable in Settings, return, devices appear |
| I4 | Phone on a different Wi-Fi / guest network | Open | After 8 s the empty state lists the causes in order; Add by address is offered |
| I5 | Roku with the Castle channel, `castle-sim` | Tap, enter PIN | Paired, sources sheet opens; wrong PIN shakes (no shake with Reduce Motion) and keeps the digits; expired PIN offers New PIN |
| I6 | Roku without the channel open | Tap it | ECP launch, channel opens, PIN appears. In Limited mode: the settings path and "I opened it" |
| I7 | Roku TV, QR on the idle screen | Scan with Camera | Castle opens and pairs with no PIN |
| I8 | Roku 4K that also supports AirPlay | Compare the Castle channel row with the AirPlay picker | One Castle row (CRP preferred over ECP); AirPlay also works through the picker; queue and status only on the Castle path |
| I9 | Apple TV 4K | AirPlay picker → choose → Choose → a video from Photos | Plays on the TV; lock the phone: keeps playing; lock-screen controls work |
| I10 | Apple TV | Pick photos for AirPlay | Each photo is listed with "AirPlay from Castle plays videos and music…" and left out |
| I11 | Chromecast (build with the Cast SDK) | Cast an MP4 link and a local video | Plays; seek, ±10/30, queue next work. Without the SDK: "Google Cast unavailable in this build" |
| I12 | Chromecast | Cast a HEVC 10-bit HDR file to a non-Ultra model | Refused with "This TV can't play HEVC 10-bit." |
| I13 | DLNA TV (default build) | Pull to refresh | Found if it answers unicast M-SEARCH; otherwise reachable by Add by address only if it answers unicast; note the model in STATUS |
| I14 | DLNA TV (`CASTLE_MULTICAST=YES`, entitlement granted) | Pull to refresh | Found by multicast; plays MP4; queue advances app-side |
| I15 | Local video on Castle/Roku, app in background | Press Home, wait 60 s | Now Playing warned beforehand; playback may stop after ~30 s; web URLs keep playing |
| I16 | Share sheet from Photos and from Safari | "Cast with Castle" | Extension says the items are saved; open Castle: "Shared items ready" callout; tap a TV: items play |
| I17 | VoiceOver | Navigate the list, pair, scrub | Every control labelled; scrubber is adjustable and speaks "1 minute, 5 seconds of 22 minutes" |
| I18 | Two phones on one Roku | Cast from phone A, open phone B | Phone B shows "Another phone is casting" and does not replace it |
| I19 | Any TV | Link: a news article with a JW Player/hls.js video; a page with several `<source>`s; a youtube.com link | Article casts or offers versions (best first); YouTube shows "YouTube plays only in its own app" with Open YouTube |
| I20 | Castle channel | Link: a Brightcove/Video.js page → Find video opens → press play | "Press play on the video" until the stream appears (master, not renditions or segments); Cast this plays; the Roku request carries Referer/User-Agent (check the sim log) |
| I21 | Chromecast | Find video on a hotlink-protected stream | Refused with the Google Cast sentence; a stream that plays without headers casts |
| I22 | Apple TV | Find video on a site you signed in to inside Find video (cookie-gated HLS) | Plays over AirPlay with the cookies; a Referer-locked stream is refused with the AirPlay sentence. **Record whether the Apple TV fetches with the cookies** (unverified) |
| I23 | Any | Find video on a page using EME (any DRM'd service) | Nothing is listed; "This video is copy-protected" |
| I24 | Safari share sheet | Share a page with no static video | The sheet says it opens in Find video; open Castle: Find video shows the page |
| I25 | Settings | Clear browser data | Sites signed in to in Find video ask again; Safari is unaffected; Recent and Favourites unchanged |
| I26 | Any TV | Paste `https://Example.org/a?utm_source=x#t`, then the same link without the extras; open a page in Find video | Recent shows one entry for the link with "2 visits", newest first, with the page title (or the host without `www.`); the Find video page is added with its title |
| I27 | Sources › Link | On a recent link: swipe right → Favourite; long-press → Rename to "Evening news", then rename to empty; Edit → drag favourites; swipe left → Remove; Copy link | Favourites gets it; the name changes, and empty restores the page title; the order sticks after relaunch; Remove takes it out of Recent; the pasteboard has the normalised link |
| I28 | Find video | Tap the star, navigate away and back, tap it again (VoiceOver on) | Star fills in the primary with a haptic; VoiceOver reads "Add to favourites" / "Remove from favourites"; state follows the list |
| I29 | Sources › Link | A page with several versions; a youtube.com link | The chooser and the "plays only in its own app" message both offer Save; Save adds the page to Favourites |
| I30 | Safari share sheet | Share a page with Castle closed, then open Castle | The page is at the top of Recent (shared links are recorded by the extension) |
| I31 | Settings › Links | Turn off Remember, open and share links; Clear recent links | Nothing new is recorded, existing recents stay; Clear asks first and empties Recent; the favourites count is unchanged |
| I32 | Any | Replace `links.json` in the app group with garbage (Xcode › Devices › container), relaunch | Lists start empty; `links.json.bad` is next to the new file |

## Known limits

- **Background with local files (R6).** iOS suspends a backgrounded app unless it plays audio itself. During Castle-channel, Cast and DLNA sessions the phone plays nothing, so the `audio` background mode does not keep the media server alive; Castle asks for the ~30 s background-task grace and says so on Now Playing. AirPlay sessions are unaffected (the app's `AVPlayer` is playing).
- **Lock-screen controls** appear reliably only for AirPlay (the app is the system's "now playing" app). For other receivers Castle sets Now Playing info and remote commands, which iOS may not show.
- **Live Activity** (spec F4) is not built yet: it needs a widget extension target.
- **Share extension hand-off.** A share extension cannot open its containing app. Items wait in the app group until the user opens Castle; a link that needs Find video opens there then.
- **Find video** sees only what the page's main thread loads (players fetching from a Web Worker or a service worker are missed), and an extensionless media-element source with no content type is not listed. Signed stream URLs may expire if the cast starts long after they were found.
- **Sender name.** Since iOS 16 `UIDevice.name` is the model ("iPhone") without the user-assigned-device-name entitlement, so the TV shows "iPhone wants to cast".
