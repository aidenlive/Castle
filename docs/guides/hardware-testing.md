# Hardware testing

Castle's release gate. Simulators prove logic; this page is how behaviour is proven on real devices. Platform-specific checklists are in the [Android](android.md), [iOS](ios.md) and [Roku](roku.md) guides; this page holds the shared matrix and the conformance procedure.

## Reference devices

| Class | Minimum set | Why |
|---|---|---|
| Android phones | One Pixel on the latest Android; one Samsung on One UI; one Android 8–10 device | Stock behaviour, OEM battery management, `minSdk 26` |
| Android tablet or foldable | One | List-detail layout, posture changes |
| iPhone | Latest iOS; one device on iOS 17 | Deployment floor |
| iPad | One | Split view, pointer, keyboard |
| Roku | One low-end HD player (Roku Express); one 4K stick; one Roku TV | Memory floor, decoder range, the TV variant of ECP |
| Google Cast | Chromecast with Google TV; one TV with Cast built in | Default Media Receiver on two stacks |
| AirPlay | Apple TV 4K; one AirPlay 2 TV (or a Roku 4K) | iOS adapter |
| DLNA | One Samsung and one LG TV | The two largest quirk sources |

## Network conditions

Test each flow on: a 5 GHz home network; a 2.4 GHz network; a mesh network with the phone and TV on different nodes; a network with client isolation (guest Wi-Fi), where discovery must fail with the isolation explanation, not a spinner.

## Receiver conformance

Every CRP receiver build passes the conformance runner before release:

```sh
cd packages/sim
npm ci
node bin/castle-sim.mjs conformance --host <receiver-ip>
# Type the PIN the TV shows. 37 checks; exit code 0 means pass.
```

On a network without internet, add `--media-hls <url> --media-hls2 <url>` with two HLS streams served on the LAN.

## Flow matrix

Run every row on every sender × receiver pair it applies to. Record pass/fail and the build numbers in the release's job record under `.station/jobs/`.

| # | Flow | Pass when |
|---|---|---|
| H1 | Discovery, cold start | The receiver appears within 2 s |
| H2 | Discovery, receiver powered on after the app | Appears without a manual refresh within 10 s |
| H3 | First pairing (Roku, PIN) | Paired within 45 s from tapping the TV, including channel launch |
| H4 | Pairing by QR | Camera → Castle → paired, no typing |
| H5 | Roku in Limited network access | Launch works or the named explanation appears; never a silent failure |
| H6 | Web URL, HLS | First frame < 5 s after tapping play |
| H7 | Local video, 1080p H.264 and 4K HEVC | Plays to the end; seeking works anywhere in the file |
| H8 | Photo slideshow, 20 items | Every item shows; queue order matches selection |
| H9 | Controls | Play, pause, ±seek, next, previous: TV responds < 250 ms (CRP, Cast) |
| H10 | Background the app during playback | Web items keep playing; local items keep playing on Android; iOS shows the documented warning |
| H11 | Wi-Fi off and on during playback | The app re-attaches to the session within 10 s |
| H12 | Second phone joins | Sees the current session; can control it after pairing |
| H13 | Unsupported item (WebM to Roku, DRM page) | Named reason before sending; nothing sent |
| H14 | TalkBack / VoiceOver full journey | Discover → pair → play → stop without sight |
| H15 | Roku remote-only | Every Roku screen reachable and leavable with the remote |
