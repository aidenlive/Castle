# Castle Receiver Protocol, version 1

CRP is how a Castle sender (Android, iOS) discovers, pairs with and controls a Castle receiver (the Roku channel today). It is HTTP/1.1 with JSON bodies on the local network. The machine-readable contract is [`packages/contracts/schema/crp-v1.schema.json`](../../packages/contracts/schema/crp-v1.schema.json); this page explains it. Where they disagree, the schema wins and this page is a bug.

Status: **stable for v1 development**, frozen at the first public release. Changes after that follow [versioning](#versioning).

## 1. Transport

| | |
|---|---|
| Scheme | `http` only. Receivers such as Roku cannot terminate TLS; integrity comes from request signing (#4) |
| Default port | `47630`. The real port is whatever discovery reports |
| Base path | `/crp/v1` |
| Bodies | `application/json; charset=utf-8`, UTF-8, at most 64 KiB |
| Keep-alive | Optional. Receivers may close after each response; senders must not depend on reuse |
| Time | Milliseconds everywhere: positions, durations, timestamps (Unix epoch ms) |

Every response carries `X-CRP-Version: 1`. A receiver answers an unknown path with `404` and an [error body](#7-errors).

## 2. Discovery

A sender may find a receiver in any of five ways. All lead to the same `info` call.

| Method | How |
|---|---|
| SSDP | `M-SEARCH` to `239.255.255.250:1900` with `ST: urn:castle-cast:service:receiver:1`. The receiver replies unicast and also sends `NOTIFY ssdp:alive` every 300 s with `CACHE-CONTROL: max-age=1800` |
| Unicast SSDP | The same `M-SEARCH` sent to `<host>:1900` directly. Receivers must answer it; it is how iOS finds them without the multicast entitlement |
| Sweep | `GET http://<host>:47630/crp/v1/info` to each host of the sender's /24, 32 at a time, 600 ms timeout |
| mDNS | `_castle._tcp`, TXT `id=<receiverId>`, `v=1`, `name=<name>`. Optional for receivers; Roku does not advertise |
| QR / manual | The receiver's idle screen shows a QR code with a `castle://pair` URL (#3.2) and the address in text |

SSDP response and NOTIFY headers:

```
HTTP/1.1 200 OK
CACHE-CONTROL: max-age=1800
ST: urn:castle-cast:service:receiver:1
USN: uuid:<receiverId>::urn:castle-cast:service:receiver:1
LOCATION: http://192.168.1.40:47630/crp/v1/info
SERVER: Roku/14.5 UPnP/1.1 Castle/0.1.0
X-CRP-NAME: Living Room
```

### `GET /crp/v1/info`

Unauthenticated. Returns `Info`: the receiver's identity, capabilities, pairing method and clock.

```json
{
  "protocol": "crp",
  "versions": [1],
  "receiver": { "id": "rk-YJ00AB123456", "name": "Living Room", "platform": "roku", "model": "4802X", "appVersion": "0.1.0" },
  "capabilities": {
    "kinds": ["video", "audio", "image"],
    "formats": ["hls", "dash", "progressive"],
    "containers": ["mp4", "mov", "mkv", "ts", "mp3", "aac", "flac", "jpeg", "png"],
    "videoCodecs": ["h264", "hevc", "vp9"],
    "audioCodecs": ["aac", "ac3", "eac3", "mp3", "flac"],
    "textTrackFormats": ["webvtt", "srt", "ttml"],
    "maxVideoHeight": 2160,
    "queue": true,
    "seek": true,
    "volume": false,
    "requestHeaders": true
  },
  "pairing": { "required": true, "methods": ["pin", "code"] },
  "serverTime": 1793750400000
}
```

`serverTime` lets a sender compute its clock offset for signing (#4).

## 3. Pairing

Pairing gives a sender a 32-byte secret. The receiver stores `{senderId, senderName, secret}` and shows the paired sender in its settings, where it can be removed.

### 3.1 PIN

1. `POST /crp/v1/pair/start` with `PairStartRequest` `{ "senderId", "senderName", "platform" }`. The receiver shows a 4-digit PIN for 120 s and replies `PairStartResponse` `{ "pairingId", "expiresInMs", "pinLength": 4 }`.
2. The user types the PIN on the phone. `POST /crp/v1/pair/confirm` with `{ "pairingId", "pin", "senderId", "senderName", "platform" }`.
3. The receiver replies `PairConfirmResponse` `{ "receiverId", "senderId", "secret" }`, `secret` being 32 random bytes in base64url without padding.

Five wrong PINs for one `pairingId` lock it (`429 pairing_locked`). A new `pair/start` replaces any pending one.

### 3.2 Code (QR)

The receiver's idle and pairing screens show a QR code for

```
castle://pair?r=<receiverId>&h=<host>&p=<port>&c=<code>&n=<urlencoded name>
```

Values are percent-encoded per RFC 3986 (a space is `%20`, never `+`). `code` is 10 characters from the Crockford base32 alphabet, single use, and rotates every 10 minutes and after each use. The sender skips `pair/start` and sends `pair/confirm` with `{ "code", "senderId", "senderName", "platform" }`.

### 3.3 Unpair

`DELETE /crp/v1/pair`, signed. The receiver forgets the sender and replies `204`.

## 4. Request signing

Every endpoint except `info`, `pair/start` and `pair/confirm` must be signed. A receiver whose `info.pairing.required` is `false` also accepts unsigned requests; it still verifies any request that carries signing headers. The Castle Roku channel always requires pairing. Three headers:

| Header | Value |
|---|---|
| `X-CRP-Sender` | The `senderId` used at pairing |
| `X-CRP-Timestamp` | Sender time in Unix ms, corrected by the offset from `info.serverTime` |
| `X-CRP-Signature` | Lowercase hex HMAC-SHA256, keyed with the decoded 32-byte secret, of the canonical string |

Canonical string, joined with `\n` (LF), no trailing newline:

```
<METHOD>
<path including query, exactly as sent>
<X-CRP-Timestamp>
<lowercase hex SHA-256 of the raw body bytes; of the empty string when there is no body>
```

The receiver rejects a request (`401 unauthorized`) when the sender is unknown, the signature does not match, the timestamp is more than 120 s from its clock, or the same signature was already accepted in the last 120 s. Test vectors: [`fixtures/signing.json`](../../packages/contracts/fixtures/signing.json).

**Threat model.** Signing stops anyone on the network who did not see the PIN or QR code from controlling the TV, and stops replay. It does not stop an attacker who captured the pairing exchange itself, because the secret crosses the network once in clear text. That is the accepted cost of a TLS-less receiver; pairing is rare and user-initiated.

## 5. Status

### `GET /crp/v1/status?since=<seq>&waitMs=<ms>`

Signed. Returns `Status`. With `since`, the receiver holds the request until `status.seq > since` or `waitMs` passes (0–25 000, default 0), then answers with the current status either way. Senders loop this call to follow playback; there is no other event channel.

```json
{
  "seq": 42,
  "state": "playing",
  "positionMs": 61500,
  "durationMs": 1325000,
  "bufferedMs": 92000,
  "live": false,
  "index": 0,
  "itemId": "a1",
  "queue": [ { "id": "a1", "url": "http://192.168.1.20:47631/m/6f1c…/clip.mp4", "kind": "video", "format": "progressive", "container": "mp4", "title": "Beach, July" } ],
  "repeat": "off",
  "textTrackId": null,
  "audioTrackId": null,
  "controller": "and-7b2f9c",
  "error": null,
  "updatedAt": 1793750461500
}
```

`bootId` (optional, in `Info` and `Status`) changes each time the receiver starts. `seq` restarts from 0 after a restart, so a sender that sees a new `bootId` resets its `since` cursor instead of waiting for `seq` to catch up. Receivers should send it; senders must tolerate its absence.

A receiver holds at most 4 long-polls at once and answers a fifth with `429 rate_limited`; a sender keeps one long-poll per session.

`seq` increases on every change of anything except `positionMs` and `bufferedMs`, which change continuously; receivers also bump `seq` at least every 5 s while playing so a long-poll returns a fresh position.

States: `idle` (nothing loaded) · `loading` (item accepted, no media yet) · `buffering` · `playing` · `paused` · `ended` (queue finished) · `error` (see `error`).

## 6. Commands

### `POST /crp/v1/commands`

Signed. Body is one `Command`: an `id` chosen by the sender (used to deduplicate retries for 60 s) and a `type`. The receiver replies `CommandResult` `{ "id", "ok": true, "status" }` once it has applied the command, or an error.

| `type` | Fields | Effect |
|---|---|---|
| `load` | `items` (1–200), `startIndex`, `startPositionMs`, `autoplay` | Replaces the queue and starts the item at `startIndex` |
| `play` | — | Resumes; from `ended`, restarts the queue |
| `pause` | — | Pauses |
| `stop` | — | Stops and clears the queue; state becomes `idle` |
| `seek` | `positionMs` or `deltaMs` | Absolute or relative seek, clamped to the item |
| `next` · `previous` | — | Moves in the queue; `previous` restarts the item if past 5 s |
| `jump` | `itemId` | Plays that queue item from the start |
| `queueAdd` | `items`, `position`: `end` · `next` | Adds without interrupting |
| `queueRemove` | `itemIds` | Removes; removing the current item advances |
| `queueMove` | `itemId`, `toIndex` | Reorders |
| `setRepeat` | `mode`: `off` · `one` · `all` | |
| `setTextTrack` | `trackId` or `null` | Selects or hides subtitles |
| `setAudioTrack` | `trackId` | |
| `setVolume` | `level` 0–1 | Only when `capabilities.volume` |

A receiver answers a command it does not support with `400 unsupported_command`, and a media item it cannot play with `415 unsupported_media` naming the field. A rejected command changes nothing: a refused `load` leaves the old queue playing.

State rules every receiver follows (the reference receiver in [`packages/sim`](../../packages/sim/) is the executable form):

| Situation | Result |
|---|---|
| `play`, `pause`, `seek` with nothing loaded | `409 conflict` |
| `next` or `previous` with an empty queue | `409 conflict` |
| `next` on the last item, repeat `off` | State `ended` |
| An item ends, repeat `one` | The item restarts |
| `queueRemove` of the current item | The item now at that index plays; the last item if the index is past the end; `idle` if the queue is empty |
| `queueAdd` while `idle` or `ended` | The first added item plays |
| `load` or `queueAdd` with an `id` already in the queue | `409 conflict` |
| `seek` on a live item | `409 conflict` |
| `jump`, `queueMove`, `setTextTrack` with an unknown id | `404 not_found` |

### Media items

`MediaItem` is the unit of the queue:

| Field | Required | Notes |
|---|---|---|
| `id` | Yes | Sender-chosen, unique in the queue, at most 64 characters |
| `url` | Yes | `http` or `https`; at most 2048 characters |
| `kind` | Yes | `video` · `audio` · `image` |
| `format` | Yes | `hls` · `dash` · `progressive` |
| `container` | For `progressive` | `mp4` · `mov` · `mkv` · `webm` · `ts` · `mp3` · `aac` · `flac` · `wav` · `jpeg` · `png` · `gif` · `heic` |
| `mimeType` | No | The source's declared type |
| `title` | Yes | At most 200 characters |
| `subtitle`, `artworkUrl` | No | |
| `durationMs` | No | Known duration; `null` for live |
| `live` | No | Default `false` |
| `imageDurationMs` | No | For `image` in a queue: time on screen, default 6000 |
| `headers` | No | Request headers the receiver must send: only `Referer`, `User-Agent`, `Origin`, `Cookie` |
| `textTracks` | No | `{ id, url, language, label, format: webvtt · srt · ttml }` |
| `origin` | No | `local` (served by the sender) · `web` · `network`; informational |

## 7. Errors

Non-2xx responses carry `ErrorBody` `{ "error": { "code", "message", "field"? } }`.

| HTTP | `code` | When |
|---|---|---|
| 400 | `bad_request` | Body is not valid JSON or fails the schema |
| 400 | `unsupported_command` | Known version, unknown or unsupported `type` |
| 401 | `unauthorized` | Missing or invalid signature, unknown sender, stale timestamp, replay |
| 403 | `pin_mismatch` | Wrong PIN or code |
| 404 | `not_found` | Unknown path or method, `pairingId`, or `itemId` |
| 409 | `conflict` | Command not valid in the current state (e.g. `next` on an empty queue) |
| 410 | `pairing_expired` | PIN or code has expired |
| 413 | `payload_too_large` | Body over 64 KiB |
| 415 | `unsupported_media` | An item the receiver cannot play; `field` names the cause |
| 429 | `pairing_locked` · `rate_limited` | Too many attempts or requests |
| 500 | `internal` | Receiver fault |

Playback failures do not fail the command that started them. They appear in `status.error` with `code` `network` · `http_403` · `http_404` · `timeout` · `unsupported_format` · `decode` · `drm` · `unknown`, plus `itemId` and a `message` fit to show a person.

## 8. Launching a Roku receiver

When a Roku is found by ECP and no CRP receiver answers at its address, the sender may start the Castle channel:

```
POST http://<roku>:8060/launch/<castleChannelId>?contentId=castle.receiver&mediaType=shortFormVideo
```

then poll `info` for up to 15 s. `castleChannelId` is `dev` for a side-loaded build and the store channel ID for the published one. If the launch is refused (`403` or "not allowed in Limited mode"), the sender asks the user to open Castle on the TV, which works with no ECP at all.

## Versioning

- The path carries the major version. A receiver that speaks several lists them in `info.versions`.
- Within v1, fields may be added, never removed or retyped. Senders and receivers ignore fields they do not know.
- New command types and error codes may be added in v1; a receiver answers unknown ones with `unsupported_command`, and a sender treats an unknown error `code` by its HTTP status.
