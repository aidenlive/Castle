# Architecture

How Castle is built. Product behaviour is in the [specification](product/spec.md); the wire protocol is in [CRP v1](protocol/crp-v1.md); decisions are in [`decisions/`](decisions/).

## Boundaries

Castle is a set of native apps that share contracts, not code ([ADR 0002](decisions/0002-repository-shape.md)).

```
                ┌──────────────────────── packages/contracts ───────────────────────┐
                │  CRP v1 JSON Schema · message fixtures · signing vectors          │
                └───────┬───────────────────────┬─────────────────────────┬─────────┘
                        │ tests                 │ tests                   │ tests
             ┌──────────▼─────────┐  ┌──────────▼─────────┐   ┌───────────▼──────────┐
 Senders     │  apps/android      │  │  apps/ios          │   │  packages/sim        │
             │  Kotlin · Compose  │  │  Swift · SwiftUI   │   │  Node reference      │
             └──┬───┬───┬───┬─────┘  └──┬───┬───┬───┬─────┘   │  receiver + runner   │
                │   │   │   │           │   │   │   │         └───────────▲──────────┘
     CRP ───────┘   │   │   └── DLNA    │   │   │   └── DLNA              │ conformance
     Google Cast ───┘   └── ECP launch  │   │   └── AirPlay (AVFoundation)│
                                        │   └── Google Cast             │
                                        └── CRP, ECP launch             │
             ┌──────────────────────────────────────────────────────┐   │
 Receivers   │ apps/roku: SceneGraph channel, CRP server on :47630  ├───┘
             │ Chromecast (Default Media Receiver) · Apple TV · DLNA TVs
             └──────────────────────────────────────────────────────┘

 Shared design: packages/design/tokens.json ──tools/tokens.mjs──▶ CSS · Kotlin · Swift · BrightScript
 Public surface: public/ (static site, docs built from docs/)
```

## The sender core

Both sender apps implement the same six modules with the same names, so a reader of one can find their way in the other. Each module talks to the next only through the interfaces named here.

| Module | Owns | Interface |
|---|---|---|
| **Discovery** | Running discovery methods, merging results into receivers | `Flow<List<Receiver>>` / `AsyncStream<[Receiver]>` |
| **Adapters** | One per protocol: `CrpAdapter`, `CastAdapter`, `AirPlayAdapter` (iOS), `DlnaAdapter`, `RokuEcpLauncher` | `ReceiverAdapter` |
| **Pairing** | PIN and QR flows, secret storage (Android Keystore–wrapped DataStore; iOS Keychain) | `PairingStore` |
| **Session** | One active cast session: queue, playback state, reconnection | `CastSession` |
| **Media** | Turning photos, files, share-sheet items and URLs into `MediaItem`s; capability checks | `MediaResolver`, `CompatibilityCheck` |
| **Serve** | The local HTTP media server ([ADR 0010](decisions/0010-local-media-server.md)) | `MediaServer` |

### Data model

```
Receiver            one physical device
  id                stable: Roku serial · Cast device ID · UPnP UDN · CRP receiver id
  name, model, kind roku | chromecast | appletv | tv | other
  endpoints         [Endpoint]  one per adapter that can reach it
  bestEndpoint      by preference: crp › cast › airplay › dlna › ecp-launch

Endpoint            how to reach it with one protocol
  protocol          crp | cast | airplay | dlna | ecp
  address           host:port or SDK route ID
  capabilities      Capabilities (CRP shape, filled per protocol)
  pairing           none | required | paired

MediaItem           exactly the CRP MediaItem; adapters translate it
Status              exactly the CRP Status; adapters translate into it
```

Using the CRP shapes as the internal model means the Cast, AirPlay and DLNA adapters are translators to and from one model, and the fixtures test that model on every platform.

### Adapter interface

```
interface ReceiverAdapter
  protocol: Protocol
  capabilities(endpoint) -> Capabilities
  connect(endpoint) -> Connection                 // pairing happens before this
interface Connection
  status: stream of Status
  send(command: Command) -> Status                // CRP Command shapes
  close()
```

An adapter that cannot do a command (DLNA has no native queue) reports it in `capabilities`; `CastSession` fills the gap (app-side queue) or the UI hides the control.

## Receiver: the Roku channel

```
apps/roku/
  manifest                 supports_input_launch=1, ui_resolutions=fhd
  source/main.brs          roSGScreen, roInput, launch args → MainScene
  components/
    MainScene              screen router: Idle · Pairing · Player · Error · Settings
    CrpServerTask          Task node: roStreamSocket listener on :47630, HTTP parser, router
    SsdpTask               Task node: roDatagramSocket, NOTIFY + M-SEARCH replies
    PlayerController       Video node, queue, slideshow timer, status assembly
    screens/*              SceneGraph views, tokens from tokens.brs
  source/lib/
    http.brs               request parsing, response writing
    crp.brs                validation, command application, error bodies
    auth.brs               HMAC verification (roHMAC sha256), replay window
    store.brs              paired senders in roRegistrySection
```

Threads: SceneGraph render thread for views; `CrpServerTask` and `SsdpTask` run on their own Task threads; they communicate with `PlayerController` through observed fields only (`command` in, `status` out), never by sharing objects.

## Website

`public/` is the static site: hand-written pages using the Neue site shell, plus pages generated from `docs/` by `tools/site.mjs`. No server, no client framework, no CDN ([Station §6](https://station.center/protocol)).

## Testing strategy

| Layer | Where | What |
|---|---|---|
| Contract | `packages/contracts` | Schema accepts and rejects every fixture; signing vectors |
| Codec | Each platform | Decode every valid fixture, reject every invalid one, reproduce every signature |
| Adapter | Each platform | Against `packages/sim` (CRP), recorded Cast/DLNA exchanges |
| Receiver conformance | `packages/sim` runner | `npm run conformance -- --host <ip>` drives any CRP receiver through pairing, signing, every command and every error case |
| UI | Compose UI tests; XCUITest; Roku `brs` unit tests for pure logic | Main journeys and every empty, error and permission state |
| Hardware | [Hardware testing](guides/hardware-testing.md) | Device matrix, release gate |

## Security

- CRP: PIN/QR pairing, HMAC-SHA256 request signing, 120 s window, replay rejection, 5-attempt PIN lockout. Threat model in [CRP v1 #4](protocol/crp-v1.md#4-request-signing).
- Media server: per-session 128-bit path tokens, Wi-Fi interface only, no directory listing.
- Secrets: Android Keystore, iOS Keychain, Roku registry (the channel's sandbox).
- No credentials or keys in any package; nothing to embed, because there is no backend.

## Surfaces

| Surface | Path | Built by |
|---|---|---|
| Android app | `apps/android` | Gradle, Android Studio |
| iOS app | `apps/ios` | Xcode via XcodeGen `project.yml`; core logic as Swift package `CastleKit` |
| Roku channel | `apps/roku` | `make roku` zips the channel; BrighterScript validates it |
| Website | `public/` | `make site` |
| Reference receiver | `packages/sim` | `npm start` |
