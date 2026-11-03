# Troubleshooting

Find the symptom, then work down its list. Castle names the reason for most failures on screen; the headings here use the same words.

## TV not found

Castle looks for TVs for 8 seconds, then keeps listening. Check these in order.

1. **Same Wi-Fi network.** The phone and the TV must be on the same network. Routers with separate 2.4 GHz and 5 GHz network names, or a separate network for a mesh node, can split them. Join both to the same name.
2. **Guest network isolation.** Guest networks, and some routers' "client isolation" or "AP isolation" option, stop devices from seeing each other. Move both devices to the main network, or turn isolation off in the router's settings.
3. **Local network permission.** Castle needs it to find Roku and DLNA TVs.
   - iPhone and iPad: Settings › Privacy & Security › Local Network › turn on **Castle**.
   - Android 17 and later: Settings › Apps › Castle › Permissions, and allow access to devices on the local network.
4. **VPN on the phone.** Some VPNs route all traffic away from the home network. Turn the VPN off while casting.
5. **TV is off or asleep.** Wake it with its remote. Some TVs stop answering on the network in deep standby.
6. **Still missing.** Use **Add by address** and type the TV's IP address. The Castle channel on a Roku shows its address on the idle screen; most TVs show it in their network settings.

On iPhone, DLNA TVs need a capability Castle has requested from Apple and does not have yet; until then DLNA TVs do not appear on iOS. See [compatibility](compatibility.md#known-limits).

## Roku is listed but Castle does not open on it

Since Roku OS 14.1, Rokus limit what phone apps may do on the network. Castle only asks the Roku to open the Castle channel, which is usually still allowed. If the Roku refuses:

- **Open Castle on the TV yourself** with the remote, then pair by QR code ([setup](setup.md#by-qr-code)). This needs no change to the Roku's settings.
- Or change the setting on the Roku: **Settings › System › Advanced system settings › Control by mobile apps › Network access**, and change it from **Limited** to **Enabled**. Castle works in either mode once the channel is open.

If the row says **Get Castle for Roku**, the Castle channel is not installed on that Roku. See [setup](setup.md#roku).

## Video won't play

Castle checks each item against the TV before sending it. When it cannot play, the reason is on screen.

| Reason on screen | Cause | What to do |
|---|---|---|
| Protected video (DRM) | The source is encrypted for its own app (Netflix, Disney+, most paid services) | Castle does not play DRM-protected media. Use the service's own app and its cast button |
| "This TV can't play …" (codec or format) | The TV's decoder does not support the file, for example HEVC 10-bit or WebM on some Rokus | Try another TV, or a different version of the file. Castle does not convert video |
| "Castle couldn't find a video file on this page" | The page has no direct video link; the player is built from scripts or needs sign-in | Play it in the site's own app and use its cast button |
| The server refused the video (403) | The website refused the TV's request: the link expired, needs your sign-in, or only works from the phone's browser | Get a fresh link and cast again soon after. Links that need a sign-in cannot be cast |
| Not found (404) | The video was moved or removed | Check the link in a browser |
| Timed out, or network error | The TV could not reach the source | Check the TV's internet connection; for a local file, check the phone is still on the Wi-Fi |

### Live streams

Live streams have no fixed length, so the scrubber shows the live edge instead of a remaining time, and seeking may be limited to what the stream keeps. Some DLNA TVs do not play HLS streams at all; Castle says so before sending.

## Local files stop when the phone locks

Photos and files from your phone are played from the phone itself: Castle runs a small server on the phone, and the TV fetches the file from it. Web links are different: the TV fetches them straight from the website and keep playing whatever the phone does.

- **iPhone and iPad:** the server runs while Castle is open. Locking the phone or switching apps can stop a local video. Keep Castle open on screen during a local video; local audio keeps playing in the background.
- **Android:** Castle keeps playing in the background and shows a media notification while it does. If playback still stops, the phone's battery saver may be closing Castle: in Settings › Apps › Castle › Battery, allow unrestricted use.
- Both: the phone must stay on the same Wi-Fi network. Castle says on the now-playing screen when an item depends on the phone.

## Playback continues after I leave the app

That is intended: leaving Castle without pressing **Stop** leaves the TV playing. Open Castle again and it reconnects to what the TV is playing. If someone else started something on the TV, Castle shows it and does not replace it.

## Still stuck

[Report it on GitHub](https://github.com/aidenlive/Castle/issues) with your phone model and OS version, the TV model, what the TV is (Roku, Chromecast, Apple TV, other), and the exact message Castle showed.
