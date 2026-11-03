# Platform feasibility and risks

What each platform permits, what Castle does about it, and what still needs a real device to confirm. Every risk here has a row in the Open table of [STATUS.md](../../.station/STATUS.md).

## Platform capabilities

| Capability | Android | iOS / iPadOS | Roku |
|---|---|---|---|
| mDNS browse | `NsdManager` | `NWBrowser` (Bonjour, needs `NSBonjourServices`) | Not available |
| SSDP send/receive | Raw `MulticastSocket` with `WifiManager.MulticastLock` | Requires the restricted `com.apple.developer.networking.multicast` entitlement | `roDatagramSocket` multicast |
| Local network permission | `ACCESS_LOCAL_NETWORK` at target SDK 37 (Android 17); opt-in at 36 | Local Network prompt, `NSLocalNetworkUsageDescription` | None |
| Serve local files over HTTP | Foreground service + socket server | Foreground only; background limited | Not needed |
| Google Cast sender | Cast SDK | Google Cast iOS SDK | — |
| AirPlay sender | None | AVFoundation | — |
| Run a TCP server | Yes | Yes | `roStreamSocket.listen` |
| Video playback | — | — | `Video` node: HLS, DASH, MP4, MKV (model dependent) |

Sources: [Android local network permission](https://developer.android.com/privacy-and-security/local-network-permission), [Apple DTS on SSDP without the entitlement](https://developer.apple.com/forums/thread/838025), [roStreamSocket](https://developer.roku.com/dev/docs/rostreamsocket), [ifSocketCastOption](https://developer.roku.com/dev/docs/ifsocketcastoption).

## Risks

### R1. Roku ECP policy

The ECP page says ECP commands "may not be sent from 3rd-party platforms (for example, mobile applications)". Many store apps do exactly this today, and the sentence sits under the in-app ECP sunset note, so it may be a channel-store policy rather than device enforcement.

- **Mitigation built in:** ECP is used only to launch the Castle channel. Every later command is CRP to the channel. A user can also open the Castle channel by hand; it then announces itself over SSDP and shows a pairing QR code, with no ECP involved.
- **To confirm:** ask Roku partner support before channel certification. Owner: release lead.

### R2. Roku "Limited" network access (Roku OS 14.1+)

Launch works in Limited mode; keypresses do not.

- **Mitigation built in:** Castle sends no keypresses. If a launch is refused, the app names the setting and the path: Settings › System › Advanced system settings › Control by mobile apps › Network access.

### R3. iOS multicast entitlement

Apple DTS confirms there is no supported way to send SSDP multicast on iOS without `com.apple.developer.networking.multicast`, and some requests are denied in favour of Bonjour.

- **Mitigation built in:** iOS discovery does not depend on SSDP. In order: Bonjour for Google Cast and Castle receivers that advertise `_castle._tcp`; the system AirPlay picker; a unicast sweep of the local /24 on ports 8060 (Roku) and 47630 (CRP); QR pairing from the TV screen; manual address entry. The entitlement request is filed in parallel, citing DLNA renderers that support SSDP only. With it granted, iOS also gets DLNA.

### R4. Roku multicast join

Community reports describe `joinGroup` failing on some Roku models.

- **Mitigation built in:** the Castle channel answers unicast M-SEARCH and is found by the senders' unicast sweep, so multicast is a speed-up, not a requirement. QR pairing is always available.
- **To confirm:** hardware matrix in [hardware testing](../guides/hardware-testing.md).

### R5. Android local network permission (target SDK 37)

- **Mitigation built in:** Google Cast devices are chosen through the Output Switcher where available, which needs no permission. SSDP, the CRP sweep and the local media server request `ACCESS_LOCAL_NETWORK` with a plain explanation at the moment the user first scans for non-Cast devices.

### R6. Serving local media from a phone

The phone must stay awake and reachable while a local file plays.

- **Android:** a foreground service of type `mediaPlayback` holds the server and a Wi-Fi lock while a session is active.
- **iOS:** the server runs while the app is active. The `audio` background mode does not help: during a Roku, Cast or DLNA session the phone itself plays nothing, so iOS suspends Castle after the roughly 30 s background-task grace. Castle requests that grace, and the now-playing screen says plainly that local files stop if Castle is closed or the phone locks. Web URLs are unaffected: receivers fetch them directly. AirPlay is the exception, because `AVPlayer` keeps the session.

### R7. DRM and protected sources

Castle never extracts, decrypts, or proxies protected streams. Sources that carry DRM (Widevine, FairPlay, PlayReady) or that a page marks as protected are refused with a named reason. Photos-library items marked as iCloud-only are downloaded with the user's consent first. This is a product rule, not only a technical limit.

### R8. Format support varies by receiver

Each receiver adapter publishes a capability set (containers, video and audio codecs, HLS/DASH, subtitles). The sender checks an item against it before sending and explains a mismatch. Roku capabilities come from `roDeviceInfo.CanDecodeVideo` reported in CRP `info`; DLNA capabilities from `GetProtocolInfo`; Cast from the Default Media Receiver's documented formats.
