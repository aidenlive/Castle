# 0007. Discovery runs several methods at once and merges by device identity

Status: Accepted · 2026-11-03

## Context

No single discovery method reaches every receiver on every sender. iOS cannot send SSDP multicast without a restricted entitlement; Roku cannot advertise mDNS; Android 17 gates LAN access behind a runtime permission.

## Decision

A discovery session runs every method the platform allows in parallel for 8 s, then keeps listening passively:

| Method | Android | iOS |
|---|---|---|
| Google Cast (SDK) | Yes | Yes |
| AirPlay (system picker) | — | Yes |
| mDNS `_castle._tcp` | Yes | Yes |
| SSDP multicast (`roku:ecp`, CRP, DLNA MediaRenderer) | Yes | Only with the entitlement |
| Unicast sweep of the /24 (ports 8060, 47630) | Yes | Yes |
| QR pairing, manual address | Yes | Yes |

Results merge into one `Receiver` per physical device, keyed by a stable identity: Roku serial, Cast device ID, UPnP UDN, CRP receiver ID. One device can expose several adapters (a Roku TV with the Castle channel, ECP and AirPlay); the app shows one row and picks the best adapter in the order CRP › Google Cast › AirPlay › DLNA › ECP-launch.

## Consequences

- The device list shows each TV once.
- The sweep sends at most 508 short TCP connections per scan; it runs only when the user opens the device picker.
