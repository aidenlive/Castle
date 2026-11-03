# 0006. Roku ECP is used to find and launch the channel, not to control it

Status: Accepted · 2026-11-03

## Context

Since Roku OS 14.1 the default network access is Limited, which refuses keypresses. Roku's ECP page also says ECP commands may not be sent from third-party platforms such as mobile apps.

## Decision

Castle senders use ECP for three things only: SSDP discovery (`roku:ecp`), `query/device-info` for the name and model, and one `launch` of the Castle channel. Every playback command after that is CRP to the channel. The channel can also be opened by hand and paired by QR code with no ECP at all.

## Consequences

- Castle works in Limited mode.
- If Roku confirms that even `launch` from a mobile app breaks policy, the launch step is removed and the user opens the channel by hand; nothing else changes.
- Rokus without the Castle channel installed get a "Get Castle for Roku" path, not a degraded keypress remote.
