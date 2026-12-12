# launchpad-hub

Launchpad is the developer platform built on top of Kubernetes that gives
tenants self-service application deployments with built-in guardrails.
This repository is your starting point: it contains the customer docs,
platform standards, exported admission policies, `lp-check` (a local
pre-flight validator), and the GitHub Action that wraps it.

📖 **[Start here → docs/index.md](docs/index.md)**

## lp-check

`lp-check` checks the Helm charts, manifests and Argo CD Applications of
your app and tenant repositories against the same rules and policies the
cluster enforces, before you open a pull request. It ships as the image
`ghcr.io/rocketpadplatforms/lp-check` and as the GitHub Action
`RocketPadPlatforms/launchpad-hub/lp-check`.

→ [docs/lp-check.md](docs/lp-check.md)

## Standards

The default standards profile for tenant app repos.

→ [docs/standards.md](docs/standards.md)

## License

Copyright 2026 RocketPad Platforms GmbH, licensed under Apache-2.0.
