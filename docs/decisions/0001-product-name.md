# 0001. The product is called Castle

Status: Accepted · 2026-11-03

## Context

The brief names the product "Universal Cast". The repository the owner created for it is `Castle`. Station's content standard requires one product name everywhere a person reads it.

## Decision

The product name is **Castle**. "Universal casting" is the descriptor, used in the one-line pitch: *Castle — universal casting for phones and TVs.* The URL scheme is `castle://`, the protocol is the Castle Receiver Protocol (CRP), and SSDP uses the namespace `urn:castle-cast`.

## Consequences

- Store listings, the Roku channel, the site and the docs all say Castle.
- Changing the name later touches strings, application and bundle identifiers (`com.aidenlive.castle`) and the URL scheme; it does not touch CRP, whose identifiers are namespaced and versioned. This is an open item for the owner to confirm before store submission.
