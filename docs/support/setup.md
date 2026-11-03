# Set up Castle

How to get Castle onto your phone and your Roku, cast for the first time, and pair a Roku. Castle 0.1.0 is in development: there is no store release yet, so today every app is built from source.

## Before you start

- Your phone and your TV must be on the **same Wi-Fi network**. Guest networks usually stop devices from seeing each other; see [troubleshooting](troubleshooting.md#tv-not-found).
- Check that your TV is a receiver Castle supports in the [compatibility tables](compatibility.md).
- Castle needs no account and asks for no sign-in.

## Android

**Needs:** Android 8.0 or later.

1. Build and install the app from source by following the [Android guide](../guides/android.md). The [local development guide](../guides/local-development.md) lists the tools.
2. Open Castle. The device list is the first screen; TVs appear as they answer.
3. On Android 17 and later, Castle asks for access to devices on your local network the first time it looks for Roku and DLNA TVs. Allow it. Google Cast devices can appear without it.

## iPhone and iPad

**Needs:** iOS or iPadOS 17 or later.

1. Build and install the app from source by following the [iOS guide](../guides/ios.md).
2. Open Castle. When iOS asks "Castle would like to find and connect to devices on your local network", tap **Allow**. Without it Castle can only show AirPlay devices.
3. AirPlay TVs come from the system AirPlay picker. The first time you use an Apple TV, it may show a code for you to type on the phone; that step belongs to iOS, not Castle.

## Roku

**Needs:** a Roku player or Roku TV, and the Castle channel installed on it.

1. Turn on developer mode on the Roku: on the remote press Home three times, Up twice, then Right, Left, Right, Left, Right. Follow the screen, and note the password you choose.
2. Build and side-load the channel by following the [Roku guide](../guides/roku.md). `make roku` packages it.
3. Open **Castle** from the Roku home screen once. Its idle screen shows the TV's name, a QR code and the TV's IP address.

Castle on your phone also lists a Roku that does not have the channel yet, with **Get Castle for Roku**. It does not control a Roku through remote keypresses instead.

## Cast for the first time

1. Open Castle on the phone and wait for your TV under **Ready** or **Nearby**. Pull down to search again.
2. Tap the TV. Google Cast, AirPlay and DLNA TVs connect straight away. A Roku asks you to pair the first time; see the next section.
3. Choose **Photos**, **Files** or **Link**. Selecting several items builds a queue in the order you picked them.
4. The video starts on the TV. The phone shows the controls: play and pause, back 10 s, forward 30 s, previous and next, the queue, subtitles when the item has them, and **Stop**.

If the TV is not listed after 8 seconds, Castle shows the likely reasons in order. **Add by address** lets you type the TV's IP address instead.

If Castle cannot play an item on that TV, it marks the item with the reason, such as "This TV can't play HEVC 10-bit", and leaves it out of the queue.

## Pair a Roku

You pair each phone with each Roku once. The Roku keeps a list of paired phones; the phone keeps a secret in its secure storage.

### By PIN

1. Tap the Roku in Castle. If the Castle channel is not open, Castle opens it.
2. The TV shows a 4-digit PIN and "<your phone's name> wants to cast", with a 120-second countdown.
3. Type the PIN into the four boxes on the phone.

| What you see | What it means | What to do |
|---|---|---|
| "That PIN doesn't match the one on the TV" | A digit is wrong | Correct it; your entry is kept |
| A new PIN is offered | 120 seconds passed | Type the new PIN |
| Pairing locked | Five wrong PINs in a row | Start pairing again for a fresh PIN |
| The Roku does not open Castle | The Roku limits control by mobile apps | Open Castle on the TV yourself, then pair by QR code; or change the setting in [troubleshooting](troubleshooting.md#roku-is-listed-but-castle-does-not-open-on-it) |

### By QR code

1. Open the Castle channel on the Roku with the remote.
2. Point the phone's camera at the QR code on the TV and tap the link it shows. Castle opens and pairs in one step, with nothing to type.

The code changes every 10 minutes and after each use, so a photo of an old code does not pair.

### Remove a paired phone

On the Roku, open Castle, go to **Settings** and remove the phone from **Paired phones**, or choose **Forget all**. That phone has to pair again before it can cast.

## Next

- [Troubleshooting](troubleshooting.md) when a TV is missing or a video will not play.
- [FAQ](faq.md) for what Castle does and does not do.
