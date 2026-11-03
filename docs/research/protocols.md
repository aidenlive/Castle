# Protocol analysis

What each receiver protocol actually allows a third-party sender to do, checked against vendor documentation on 2026-11-03. Castle treats each as a separate adapter. They are not interchangeable.

## Summary

| Protocol | Receivers | Discovery | Who renders | Castle sender on Android | Castle sender on iOS | Status / control channel |
|---|---|---|---|---|---|---|
| Google Cast | Chromecast, Google TV, Android TV, Cast-enabled TVs and speakers | mDNS `_googlecast._tcp` | A web receiver app on the device | Cast SDK (Play services) | Google Cast iOS SDK | Cast SDK media channel (full) |
| AirPlay | Apple TV, AirPlay 2 TVs (LG, Samsung, Sony, Vizio, Roku 4K) | Bonjour, owned by the OS | The receiver's AirPlay stack | Not supported (no public API) | AVFoundation route picker + `AVPlayer` external playback | `AVPlayer` state (full) |
| Roku ECP | Every Roku player and Roku TV | SSDP `ST: roku:ecp` | A Roku channel | Launch, input, queries | Launch, input, queries | `query/media-player` polling (partial) |
| Castle Receiver Protocol (CRP) | Castle Roku channel; any receiver that implements it | SSDP `urn:castle-cast:service:receiver:1`, QR pairing, manual address | The Castle receiver | Full | Full | Long-poll events (full) |
| UPnP AV / DLNA | Samsung, LG, Sony, Philips TVs; Xbox; Kodi; many AV receivers | SSDP `urn:schemas-upnp-org:device:MediaRenderer:1` | The TV's DLNA renderer | Full | Needs multicast entitlement, or unicast fallback | AVTransport `GetPositionInfo` / `GetTransportInfo` polling (partial) |

## Google Cast

- The Default Media Receiver needs no registration and uses a constant application ID (`CC1AD845`). Styled and Custom receivers must be registered in the Cast SDK Developer Console. Source: [Cast registration](https://developers.google.com/cast/docs/registration).
- Custom receivers are web apps served over HTTPS; the media they load may be HTTP. Same source.
- Castle v1 uses the Default Media Receiver. A Styled Media Receiver with Castle branding is a v1.1 item: it is a CSS file, not an app, but needs console registration and a paid developer account.
- On Android 16+ the Cast SDK's Output Switcher lets the user pick a device without the app holding `ACCESS_LOCAL_NETWORK` ([Android local network permission](https://developer.android.com/privacy-and-security/local-network-permission)).
- Content requirements: CORS headers on HLS/DASH manifests and segments; MP4 needs no CORS. Castle's local media server sends `Access-Control-Allow-Origin: *` on every response.
- DRM content: Widevine only through a Custom receiver with license configuration. Castle does not cast DRM-protected media in v1 (see [feasibility](feasibility.md)).

## AirPlay

- The sender side is AVFoundation. An app presents `AVRoutePickerView`, plays with `AVPlayer`, and sets `allowsExternalPlayback`. The OS owns discovery, pairing codes, and the connection.
- There is no public AirPlay sender API on Android. Third-party Android AirPlay implementations reverse-engineer the protocol. Castle does not ship one ([ADR 0004](../decisions/0004-airplay-ios-only.md)).
- Roku 4K devices accept AirPlay, so an iPhone can reach a Roku either through AirPlay or through the Castle channel.

## Roku External Control Protocol (ECP)

Source: [External Control Protocol](https://developer.roku.com/dev/docs/external-control-api.md).

- RESTful API on port 8060. Discovery by SSDP to `239.255.255.250:1900` with `ST: roku:ecp`; the response `Location` is the ECP base URL and the serial number follows `uuid:roku:ecp:` in `USN`. Devices send NOTIFY roughly every 20 minutes.
- `POST /launch/<channelId>?contentId=…&mediaType=…` starts a channel with deep-link arguments. `contentId` must be under 255 characters. `mediaType` is one of `series`, `season`, `episode`, `movie`, `shortFormVideo`, `tvSpecial`.
- `POST /input?…` delivers parameters to a running channel as an `roInputEvent`. With `supports_input_launch=1` in the manifest, a launch to an already-running channel arrives as input instead of a relaunch ([handling roInputEvent](https://briandunnington.github.io/handling_roInputEvent)).
- `GET /query/media-player` reports the active channel's player: `state`, `position` and `duration` in milliseconds, `buffering`, `format`, `is_live`.
- `keypress`, `keydown`, `keyup` require **Control by mobile apps = Enabled**.
- Since Roku OS 14.1 the default network-access mode is **Limited**, which refuses keypresses ("ECP command not allowed in Limited mode") but still accepts launch ([Roku Community](https://community.roku.com/t5/Remotes/rremote-and-romote-quit-working/m-p/1024765)).
- The ECP page states that ECP commands "may not be sent from 3rd-party platforms (for example, mobile applications)", under a note about the in-app ECP sunset. The scope of this sentence (channel-store policy, or device enforcement) is unconfirmed. It is the largest Roku risk; see [feasibility](feasibility.md#r1-roku-ecp-policy).

Consequence: Castle uses ECP only to discover a Roku and to launch the Castle channel. All playback control after that goes over CRP to the channel itself, so Castle never depends on keypresses or on the Limited/Enabled setting.

## Castle Receiver Protocol (CRP)

Castle's own application-level protocol, specified in [crp-v1.md](../protocol/crp-v1.md) and validated by [`packages/contracts`](../../packages/contracts/). It exists because:

1. ECP cannot carry a queue, subtitles, request headers, or rich status, and keypress control is off by default.
2. A Roku channel can run a TCP server (`roStreamSocket.listen`, [roStreamSocket](https://developer.roku.com/dev/docs/rostreamsocket)) and send UDP multicast (`roDatagramSocket` with `ifSocketCastOption`, [ifSocketCastOption](https://developer.roku.com/dev/docs/ifsocketcastoption)).
3. BrightScript has no WebSocket server and no TLS server, so CRP is HTTP/1.1 + JSON with long-poll events.
4. Other receivers (a Fire TV app, a desktop receiver, a smart-TV web app) can implement CRP later without changing the senders.

## UPnP AV / DLNA

- Discovery: SSDP M-SEARCH for `urn:schemas-upnp-org:device:MediaRenderer:1`, then fetch the device description XML from `LOCATION` and find the `AVTransport:1` and `RenderingControl:1` control URLs.
- Control: SOAP `SetAVTransportURI` (with DIDL-Lite metadata), `Play`, `Pause`, `Stop`, `Seek` (`REL_TIME`); status by polling `GetTransportInfo` and `GetPositionInfo`. Volume through `RenderingControl.SetVolume`.
- Renderer quirks are common: some require DIDL-Lite `protocolInfo` to match exactly, some refuse HLS, some ignore `Seek`. The adapter keeps a quirk table keyed by manufacturer and model.

## Comparable open protocol: FCast

[FCast](https://github.com/futo-org/fcast) (FUTO, MIT) is an open casting protocol with mDNS discovery and receivers for Linux, Windows, macOS, Android, Tizen and webOS. It is the closest existing peer to CRP. Castle does not adopt it in v1 because there is no Roku receiver and its framing is a binary TCP protocol that BrightScript would have to reimplement. An FCast sender adapter is on the [roadmap](../../ROADMAP.md) for v1.2; it would add every FCast receiver at no cost to the Castle receiver.
