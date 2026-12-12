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

## Skills

Seven Agent Skills teach coding agents such as OpenCode and Claude Code
how to build and run apps on Launchpad. Install them into a repository:

```bash
npx skills add RocketPadPlatforms/launchpad-hub@vX.Y.Z -a opencode -a claude-code -y
```

- `lp-platform`: what the platform offers, forbids and expects.
- `lp-deploy`: Dockerfile, chart, CI, Application, secrets, releases, domains.
- `lp-review`: review a change against the standards profile.
- `lp-security-audit`: security audit of an app or tenant repository.
- `lp-debug`: why a deployed app misbehaves, through the MCP server.
- `lp-database`: PostgreSQL with CloudNativePG.
- `lp-migrate`: move an existing app to Launchpad.

→ [docs/ai-agents.md](docs/ai-agents.md)

## Starters

Helm starters for new app charts that pass `lp-check` as they are:
`starters/web` (stateless) and `starters/web-stateful` (with an optional volume and
a PostgreSQL database). Snippets for the Dockerfile and CI are in
`snippets/`.

→ [docs/app-repo.md](docs/app-repo.md)

## Standards

The default standards profile for tenant app repos.

→ [docs/standards.md](docs/standards.md)

## License

Copyright 2026 RocketPad Platforms GmbH, licensed under Apache-2.0.
