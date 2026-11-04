# Roku guide

The Castle channel is the Roku receiver: it runs a [CRP v1](../protocol/crp-v1.md) server on TCP 47630, answers SSDP, pairs phones by PIN or QR code, and plays media with the native `Video` node. Source: [`apps/roku`](../../apps/roku/).

## Build

Needs Node 20 or later. From the repository root, `make setup` installs everything; for the channel alone:

```sh
cd apps/roku
npm ci
npm run validate   # BrighterScript + bslint over the whole channel; fails on any diagnostic
npm test           # brs unit tests, QR check against npm qrcode, schema and signing checks
npm run package    # validate, then out/castle-roku-0.1.0.zip
```

`make roku` runs the same `npm run package`. `npm run images` redraws every bitmap from the design tokens and the brand geometry (see [Appearance](#appearance)).

What the tests cover: everything in `source/lib/` (look and colour settings: parsing, defaults, registry format, theme colours, font coverage; HTTP parser, CRP validation against every receiver-side fixture in `packages/contracts/fixtures/messages.json`, request routing with signing against `fixtures/signing.json`, pairing, the playback model and its state rules, SSDP messages, the QR encoder and PNG writer). They run in the `brs` interpreter, which has no `roHMAC`, `roEVPDigest`, `roByteArray` or sockets, so the tests sign with a test-only SHA-256 in `test/brs/sha256.brs`. The device crypto path (`source/lib/device.brs`) and all socket and SceneGraph code are only proven on a TV, by the conformance run below.

## Side-load

1. **Developer mode.** On the remote press Home 3×, Up 2×, Right, Left, Right, Left, Right. Accept the agreement, set a web server password, and let the device reboot. Note the IP address it shows.
2. **Install.** Open `http://<roku-ip>` (port 80) in a browser, sign in as `rokudev` with that password, choose `out/castle-roku-0.1.0.zip`, and press Install. From a shell:

   ```sh
   curl --user rokudev:<password> --digest \
     -F mysubmit=Install -F archive=@out/castle-roku-0.1.0.zip \
     http://<roku-ip>/plugin_install
   ```

3. **Console.** `telnet <roku-ip> 8085` shows the BrightScript console. The channel logs lines starting with `castle:` (listener failures, multicast join failure, address changes, playback errors).

The side-loaded channel's ECP id is `dev`.

## Smoke test with ECP

ECP is only for launching the channel and checking state; Castle never sends keypresses ([ADR 0006](../decisions/0006-roku-ecp-launch-only.md)).

```sh
R=<roku-ip>
# Launch into the idle screen (deep link, crp-v1.md §8)
curl -d '' "http://$R:8060/launch/dev?contentId=castle.receiver&mediaType=shortFormVideo"
# Deep link while the channel is already running (roInput)
curl -d '' "http://$R:8060/input/dev?contentId=castle.receiver&mediaType=shortFormVideo"
# Which channel is in front
curl "http://$R:8060/query/active-app"
# CRP info: receiver.id should be rk-<serial-number from query/device-info>
curl -i "http://$R:47630/crp/v1/info"
curl "http://$R:8060/query/device-info" | grep serial-number
# Unicast SSDP, the way iOS finds the TV (replies come from port 1900)
printf 'M-SEARCH * HTTP/1.1\r\nHOST: %s:1900\r\nMAN: "ssdp:discover"\r\nMX: 1\r\nST: urn:castle-cast:service:receiver:1\r\n\r\n' "$R" | nc -u -w 3 "$R" 1900
```

Expected: the TV shows the idle screen with the TV name, a QR code and `<ip>:47630`; `info` returns `200` with `X-CRP-Version: 1`; the M-SEARCH gets one `HTTP/1.1 200 OK` with `ST`, `USN`, `LOCATION`, `SERVER` and `X-CRP-NAME`.

## Conformance

The runner in [`packages/sim`](../../packages/sim/) drives the channel through pairing, signing, every command and every error case, validating each response against the schema:

```sh
cd packages/sim
npm run conformance -- --host <roku-ip>
# or from the root
make e2e HOST=<roku-ip>
```

When asked, type the PIN shown on the TV (the runner sends one wrong PIN first on purpose; the TV keeps showing the same PIN). Playback steps use Apple's public HLS test streams, so the TV needs internet access; on an offline network pass `--media-hls <url> --media-hls2 <url>` pointing at local HLS streams. All 37 checks must pass. A failure in any "signature" step on a TV whose unit tests pass points at `roHMAC` / `roEVPDigest` usage in `source/lib/device.brs`.

## Device checklist

Run on the [hardware matrix](hardware-testing.md): one low-end HD player (Roku Express), one 4K stick, one Roku TV. Record results in `.station/STATUS.md`.

| Area | Check |
|---|---|
| Install and launch | Side-load, launch from Home and by ECP deep link; idle screen within 3 s; `AppLaunchComplete` beacon in the console |
| Conformance | 37/37 on every model |
| Identity | `info.receiver.id` is `rk-` plus the ECP `serial-number`; `model` matches; name defaults to the TV's friendly name |
| Capabilities | `videoCodecs` include `hevc` on 4K models and not on HD-only ones; `maxVideoHeight` 2160 on 4K, 1080 on HD; containers list matches what plays |
| Port 1900 | The channel binds UDP 1900 next to the system's own ECP SSDP responder; both answer: the sender sees `roku:ecp` and Castle's `urn:castle-cast:service:receiver:1` |
| Multicast | Multicast M-SEARCH from a phone or `packages/sim` is answered; NOTIFY `ssdp:alive` seen at launch and every 300 s; `ssdp:byebye` on Back from idle. If the console shows "multicast join failed", unicast M-SEARCH and the /24 sweep must still find the TV |
| Pairing | PIN screen shows the phone's name and counts down from 2:00; Back cancels (the phone then gets `404`); five wrong PINs give `429 pairing_locked`; QR from the idle screen pairs in one step and the code changes afterwards; codes rotate after 10 minutes |
| Persistence | Paired phones and the TV name survive a reboot; Settings › Remove and Forget all revoke at once (`401` on the next signed request) |
| Long-poll | Four phones (or four sim clients) hold `status?since=&waitMs=25000` at once; a fifth gets `429 rate_limited`; a held poll returns within 1 s of a change and within 1 s after `waitMs` |
| Playback | HLS, DASH, MP4, MKV, MP3, AAC and FLAC items; an HTTP 403 and a 404 URL give `http_403` / `http_404` with the plain message; headers (`Referer`, `User-Agent`, `Cookie`) reach the origin; WebVTT, SRT and TTML side-loaded subtitles show and hide; captions on by default when the TV's caption setting is on; `setAudioTrack` with a language id on a multi-audio stream |
| Slideshow | JPEG, PNG and GIF items advance after `imageDurationMs`; OK pauses; Left/Right go to the previous/next photo |
| Remote | OK and Play/Pause toggle; Left/Right ±10 s, held for 20 s steps; Rewind/Fast-forward ±30 s; Up/Down open the queue, OK jumps; `*` opens Subtitles and Repeat; Back hides the overlay, then asks before stopping; Back on idle exits |
| Memory | `telnet <roku-ip> 8080`, `chanperf` during a 200-item queue and a 30-minute 4K HEVC play: stays inside certification limits on the Roku Express |
| Network change | Switch the TV to another Wi-Fi: the idle address and QR code update within 5 s and senders reconnect |
| Limited mode | Settings › System › Advanced system settings › Control by mobile apps › Network access: Limited. The ECP launch still works (or the sender shows its explanation); CRP on 47630 is unaffected |
| Exit | Back on idle stops the server (port 47630 refuses connections) and sends `ssdp:byebye` |
| Keyboard | Settings › TV name uses `StandardKeyboardDialog` (Roku OS 10 or later); confirm on the oldest supported OS |
| Looks | Settings › Look: each of Cinema, Signal, Gallery applies at once to idle, settings, pairing, overlay, queue, error and toast, and survives a relaunch; the QR code re-renders for the new frame and still scans from 3 m |
| Colour | Settings › Colour: all fifteen swatches; the chosen family tints the mark, glows/rings, focus fills, scrubber and pairing countdown; survives a relaunch |
| Motion | Cinema glows drift, Signal pulses; `chanperf` on the Roku Express stays smooth on the idle screen for 10 minutes; Settings › Ambient motion Off stops both |
| Fonts | DM Sans and JetBrains Mono render (not the system font) on every model; a TV or phone name in Cyrillic or CJK falls back to the system font instead of empty boxes |
| Brand | Home screen focus icon (FHD and HD) and side icon show the pink mark on black; splash is the mark on black with no flash of another colour |

## Appearance

The channel has the three looks of [ADR 0013](../decisions/0013-looks.md) and the fifteen primaries of [ADR 0012](../decisions/0012-color-system.md). Settings › Look, Settings › Colour and Settings › Ambient motion apply at once and persist in the registry (section `castle`, key `appearance`, JSON `{"look","color","motion"}`); unknown values fall back to Cinema, the tokens' `primaryDefault` and motion on, one field at a time.

- **How it applies.** `main.brs` puts the stored appearance on `m.global.appearance` before the scene exists. `UiTokens()` (`components/common/ui.brs`) returns the dark scheme with the primary roles taken from `CastleTokens().primaries[family]`. When Settings changes it, MainScene saves it, updates the global and sets `restyle` on every screen, which rebuilds its nodes; state (pairing request, playback view, settings page and focus) is kept.
- **Idle per look.** Cinema: two glows (primary and its hue partner, two steps along the wheel) that drift slowly. Signal: rings about the QR code with a pulse leaving it every 4.5 s. Gallery: hairline grid, no motion. Measurements are the references' (`docs/design/looks/*-tv.dc.html`, 1920×1080), kept in the look table in `ui.brs`.
- **Bitmaps.** SceneGraph has no blur or rounded rectangles, so `tools/make-images.js` draws them: white radial glows (`glow_soft`, `glow_wide`, 256 and 512 px, dithered), Signal's rings at half resolution, a soft ring for the pulse, a disc, scrims, the mark (white, signal cut out) and rounded rectangles as 9-patches (fill, 2 px and 4 px outline). All are tinted at runtime with `Poster.blendColor`, so a colour change needs no new images. Channel icons and splash: pink-400 mark on neutral-950 (`splash_color=#000000`).
- **Type.** `fonts/` holds DM Sans (display, medium, regular) and JetBrains Mono medium, cut from the Google Fonts variable sources by `tools/make-fonts.py` (Latin, Latin Extended-A, punctuation). Text with characters outside them, checked by `CastleBrandFontCovers`, is drawn with the system font.
- **Node budget.** Idle is about 30 nodes with at most three alpha images and two `Animation`s, which stop while the idle screen is hidden. Screens cross-fade in 260 ms; the overlay fades in 180 ms.

## Layout

```
apps/roku/
  manifest                 title, version 0.1.0, supports_input_launch=1, ui_resolutions=fhd,
                           splash_color=#000000
  source/main.brs          roSGScreen, roInput, launch args → MainScene
  source/generated/        tokens.brs (generated, do not edit)
  source/lib/              no SceneGraph: http, crp (validation), router, auth, pairing,
                           base32, player (queue and state rules), media, ssdp, qr, png,
                           appearance (look and colour), util; device.brs and store.brs
                           wrap Roku OS APIs
  components/
    MainScene              screen router and remote mapping
    CrpServerTask          sockets on :47630 around source/lib/router.brs
    SsdpTask               roDatagramSocket on :1900
    QrTask                 QR code to tmp:/ PNG off the render thread
    PlayerController       Video node, slideshow, status publishing
    screens/               Idle, Pairing, PlayerOverlay, Error, Settings, ListPanel, Toast
    common/                CastleList, ui.brs (tokens with the chosen primary, looks, type)
  images/                  channel icons, splash; ui/ tintable glows, rings, mark, 9-patches
  fonts/                   DM Sans, JetBrains Mono (SIL OFL 1.1)
  test/                    brs suites (test/brs) and the Node runner (test/run.js)
  tools/                   package.js (zip), make-images.js (all bitmaps from tokens),
                           make-fonts.py (fonts from the Google Fonts sources)
```

Threads talk only through fields: `CrpServerTask.command` → `PlayerController.applyRemote` (via MainScene) → `CrpServerTask.commandResult`; `PlayerController.status` → `CrpServerTask.status`.
