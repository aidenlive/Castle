# 0009. Google Cast uses the Default Media Receiver in v1

Status: Accepted · 2026-11-03

## Context

The Default Media Receiver needs no registration. A Styled Media Receiver adds branding with a stylesheet but needs a registered application ID.

## Decision

v1 uses the Default Media Receiver (`CC1AD845`). The application ID is a build setting (`CASTLE_CAST_APP_ID`) so a Styled Media Receiver can replace it without code changes.

## Consequences

- The TV shows Google's default player chrome during a Cast session.
- Registering a Styled receiver is a v1.1 task that needs the owner's Cast developer account.
