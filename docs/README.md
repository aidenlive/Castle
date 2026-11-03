# Castle documentation

Castle is universal casting: an Android or iOS app that finds the TVs on your network and plays photos, videos and streams on them, whether they are Roku, Google Cast, AirPlay or DLNA receivers.

## You want to

| You want to | Read |
|---|---|
| Know what Castle does and does not do | [Product specification](product/spec.md) |
| Understand how it is built | [Architecture](architecture.md) |
| Implement a sender or a receiver | [CRP v1](protocol/crp-v1.md) and [`packages/contracts`](../packages/contracts/) |
| Know why a decision was made | [Decisions](decisions/) |
| See what was researched | [Protocols](research/protocols.md), [competitors](research/competitive.md), [feasibility and risks](research/feasibility.md) |
| Build and run it | [Local development](guides/local-development.md), then [Android](guides/android.md), [iOS](guides/ios.md), [Roku](guides/roku.md) |
| Test on real devices | [Hardware testing](guides/hardware-testing.md) |
| Ship it | [Release](guides/release.md) |
| Help someone use it | [Setup](support/setup.md), [troubleshooting](support/troubleshooting.md), [FAQ](support/faq.md) |

## One-minute start

```sh
make setup && make validate
make sim    # a reference receiver to cast to
```
