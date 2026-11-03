# Contributors

| Who | Role |
|---|---|
| [@aidenlive](https://github.com/aidenlive) | Owner |
| Claude (Anthropic) | Foundation: research, specification, protocol, reference receiver, platform scaffolding |

## Joining

1. Read [AGENTS.md](AGENTS.md) and [docs/README.md](docs/README.md).
2. Run `make setup && make validate` and keep it green.
3. Open a pull request against `main` with a description of what changed and how you verified it. A change to the protocol changes [`packages/contracts`](packages/contracts/) first, with fixtures, and every platform's tests must pass against them.
