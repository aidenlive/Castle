# Product specification

Castle v1. What it does, for whom, and how each platform behaves. Technical structure is in [architecture](../architecture.md); the wire protocol is in [CRP v1](../protocol/crp-v1.md).

## Success criterion

A person with an Android phone or an iPhone opens Castle, sees their TV, taps it, picks a video, and it plays on the TV. Target: under 15 seconds from launch to first frame for a receiver already paired, under 45 seconds for a first-time Roku pairing.

## Principles

1. **The device list is the home screen.** No onboarding carousel, no account, no browser first.
2. **Explain every refusal.** Each unsupported case has a named reason and a next step.
3. **Native on every surface.** Material 3 on Android, HIG on iOS, 10-foot remote-first on Roku.
4. **Nothing leaves the network.** No accounts, analytics, or backend ([ADR 0003](../decisions/0003-local-first-no-backend.md)).
5. **Respect content rules.** No DRM circumvention, no stream ripping, no proxying of protected media.

## Users

| Who | Wants | Castle's answer |
|---|---|---|
| Mixed household: Android phone, iPhone, a Roku TV, a Chromecast | One app that reaches every TV from either phone | Every receiver family in one list on both platforms |
| Someone showing photos or a home video at a gathering | A queue of local items on the TV, fast | Multi-select from the library, slideshow timing, queue reorder |
| Someone watching a web video or stream | The video on the TV, not mirrored | Share-sheet entry from any app; URL paste; HLS/DASH/MP4 |
| A TV-only guest (no app yet) | To be invited | The Roku channel's idle screen shows a QR code that opens the store page or pairs |

## Media sources

| Source | Android | iOS |
|---|---|---|
| Photo library (photos, videos) | Photo Picker (`PickVisualMedia`), no storage permission | `PhotosPicker`, no library permission |
| Files | Storage Access Framework (`OpenMultipleDocuments`) | `fileImporter` (Files) |
| Share sheet: a file | `ACTION_SEND` / `ACTION_SEND_MULTIPLE` with `video/*`, `audio/*`, `image/*` | Share extension, "Cast with Castle" |
| Share sheet: a URL | `ACTION_SEND` `text/plain` | Share extension, URL type |
| Pasted or typed URL | Yes | Yes |
| Web pages and browser video | Share or paste the page; Castle reads the page for media, then offers **Find video**, an in-app browser that catches the stream as it plays ([ADR 0011](../decisions/0011-find-every-playable-video.md)) | Same |
| Network media (DLNA servers) | v1.1 | v1.1 |

Castle never casts DRM-protected media and never bypasses sign-in. Sites whose video exists only inside their own protected player (Netflix, Disney+, YouTube, Vimeo) get a named message pointing to that site's app and its AirPlay or Chromecast button.

## Receivers

| Receiver | Android | iOS | Queue | Seek | Status | Notes |
|---|---|---|---|---|---|---|
| Castle on Roku (CRP) | Yes | Yes | Yes | Yes | Live | Primary Roku path |
| Roku without Castle installed | Shown, with "Get Castle for Roku" | Same | — | — | — | No keypress fallback ([ADR 0006](../decisions/0006-roku-ecp-launch-only.md)) |
| Google Cast | Yes | Yes | Yes (Cast queue) | Yes | Live | Default Media Receiver |
| AirPlay | No ([ADR 0004](../decisions/0004-airplay-ios-only.md)) | Yes | App-side | Yes | Live | System route picker |
| DLNA renderer | Yes | With the multicast entitlement | App-side | Model-dependent | Polled | Quirk table per model |

"App-side" queue: the sender holds the queue and loads the next item when the current one ends.

## Core flows

### F1. Discover

The home screen lists receivers as they are found, grouped as **Ready** (paired, or no pairing needed) and **Nearby** (needs pairing or an app install). Each row: the device name, its kind (icon + one word: Roku, Chromecast, Apple TV, TV), and its state. Pull to refresh re-runs discovery. After 8 s with nothing found, the list shows an empty state that names the likely cause in order: different Wi-Fi network, local-network permission off, guest network isolation, receiver off. "Add by address" is always one tap away.

### F2. Connect and pair

- Google Cast, AirPlay, DLNA: tap connects; no pairing.
- Castle on Roku: first tap starts pairing. If the channel is not running, Castle launches it over ECP. The TV shows a 4-digit PIN; the phone shows four digit cells. Alternative: scan the TV's QR code with the phone's camera, which opens Castle and pairs in one step.
- Errors: wrong PIN (cells shake, value kept, "That PIN doesn't match the one on the TV"), expired (new PIN offered), Roku in Limited mode (path to the setting, plus "Open Castle on your TV instead").

### F3. Choose media

From the device sheet: **Photos**, **Files**, **Link**. Multi-select builds a queue in selection order. Before sending, each item is checked against the receiver's capabilities; an incompatible item is marked with its reason ("This TV can't play HEVC 10-bit") and left out, never silently dropped.

### F4. Play and control

The now-playing screen: artwork or first frame, title, scrubber with elapsed and remaining time, play/pause, back 10 s, forward 30 s, previous/next, queue, subtitles (when the item has tracks), volume (when the receiver supports it), and Stop. Status follows the receiver: buffering shows a spinner on the scrubber head, not a blocking overlay. The control surface also appears as:

- Android: a media-style notification with `MediaSession`, lock-screen controls, and a Quick Settings–style output chip.
- iOS: Now Playing (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`) and a Live Activity during an active session.

### F5. Reconnect

If the network drops or the app is backgrounded, the session is kept. On return Castle re-attaches to the receiver's current status (CRP long-poll, Cast session resume, AirPlay route state). If the receiver is playing something else, Castle shows it and does not overwrite it.

### F6. Stop and leave

Stop clears the receiver queue. Leaving the app without stopping leaves the TV playing; local-file items keep playing only while the phone's media server is alive, and Castle says so on the now-playing screen.

## Roku channel

| Screen | Content |
|---|---|
| Idle | Castle wordmark, "Open Castle on your phone and choose this TV", the TV's name, a QR code (pairing, or store link for phones without Castle), the IP address in small type |
| Pairing | 4-digit PIN, sender's name ("Pixel 9 wants to cast"), 120 s countdown, Back to cancel |
| Player | Native `Video` node; overlay on any remote key: title, scrubber, queue position; auto-hides after 5 s |
| Slideshow | Images full-bleed with letterbox in the background colour; OK pauses |
| Queue | Up/Down on the overlay shows the queue as a list; OK jumps |
| Error | Plain sentence, the error's reason, OK to dismiss, return to idle with the QR code |
| Settings | TV name for Castle, paired phones (remove), "Forget all", version |

Remote: OK play/pause, Left/Right seek ±10 s (hold for ×2 steps), Play/Pause key, Rewind/Fast-forward ±30 s, Back exits the overlay, then returns to idle (stopping playback after a confirm), `*` opens options (subtitles, repeat). Deep link `contentId=castle.receiver` lands on the idle screen.

## Website

Public site at `public/`: landing, download per platform, compatibility directory, setup guides, troubleshooting, FAQ, release notes, privacy, terms, support and contact, developer documentation (CRP, adding a receiver adapter). Built to the Neue site shell, static, no tracking.

## Appearance

Castle has three looks ([ADR 0013](../decisions/0013-looks.md)); the design reference is [`docs/design/looks/`](../design/looks/). Settings › Appearance offers the look and the primary colour ([ADR 0012](../decisions/0012-color-system.md)); both apply instantly.

| Look | Feel | Home | Now Playing | Roku idle |
|---|---|---|---|---|
| **Cinema** (default) | Dark, lit by content | Large title; the active or last-used TV as a hero card showing what is on it; other TVs as a two-column grid; ambient glow from the primary | Full-bleed artwork with a blurred, content-coloured backdrop; large white transport, glass chips | "Ready when you are." with an ambient glow and the QR card |
| **Signal** | The cast itself | TVs placed on rings spreading from the phone, nearer rings for stronger signal; a bottom card for the selected TV with Cast | Artwork in a circle with progress as a ring around it; round controls | Rings spreading from the QR code; "<TV> is listening." |
| **Gallery** | Neue at full strength | Huge "Screens" title; numbered hairline rows with category badges; one primary Cast button | Content full-bleed on top; big type; hairline scrubber; controls set as words | Editorial grid: "Cast something." with the QR in a hairline frame |

Motion, in every look: TVs appear with a short stagger as they are found; the chosen TV card expands into Now Playing; a light haptic on Cast and on a successful pair. Reduced motion replaces all of these with cross-fades.

## Accessibility

- WCAG 2.2 AA contrast on every surface in both themes.
- TalkBack and VoiceOver labels on every control; the scrubber is an adjustable control with spoken time.
- Dynamic Type and Android font scaling to 200% without truncating actions.
- Roku: 10-foot type minimums (body 28 px at 1080p), focus always visible, captions on by default when the item has a track and the TV's caption setting is on.
- Reduced motion respected everywhere.

## Out of scope for v1

Screen mirroring; DRM-protected media; casting from outside the home network; transcoding; Fire TV, Samsung Tizen and LG webOS native receivers (DLNA covers many of those TVs); accounts; cloud libraries.

## Non-functional targets

| Measure | Target |
|---|---|
| Discovery: first receiver shown | < 2 s on a typical home network |
| Command round trip (CRP, play/pause) | < 250 ms p95 |
| Status freshness while playing | ≤ 1 s position drift on the phone |
| Local media server throughput | ≥ 60 Mbit/s on 5 GHz Wi-Fi (4K HEVC headroom) |
| Cold start to device list | < 1 s on a mid-range phone |
| Roku channel memory | Within Roku's certification limits on the lowest supported device |
