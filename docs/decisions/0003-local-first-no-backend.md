# 0003. Local-first, with no backend in v1

Status: Accepted · 2026-11-03

## Context

The brief allows optional cloud services "for capabilities that genuinely require them" and asks to avoid accounts and subscriptions.

## Decision

Castle v1 has no backend. Discovery, pairing, control and media delivery all happen on the local network. Pairing secrets stay on the two devices. Nothing is sent to a Castle server: no analytics, no accounts, no remote config.

## Consequences

- The privacy policy can state that Castle collects nothing. Crash reports go only through the platform stores' own opt-in reporting.
- Casting across networks (phone on cellular, TV at home) is out of scope.
- Anything that later needs a server (a hosted Cast Styled Receiver stylesheet, a compatibility database feed) is static hosting, decided in its own ADR.
