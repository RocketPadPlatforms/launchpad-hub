# Launchpad customer documentation

Launchpad is a managed Kubernetes platform. Apps are deployed only from Git: you describe them in your own repositories and Argo CD applies them. Every customer (tenant) is isolated from the others, and the data is kept in the European Union.

You are on **Helium**, the first Launchpad cluster. Its addresses and cluster-specific values are on the [Helium cluster page](clusters/helium.md).

## Addresses

These are Helium's addresses. For the full list, see [clusters/helium.md](clusters/helium.md).

| What | Address |
|---|---|
| Argo CD | `https://argocd.helium.k8s.rpp.gmbh` |
| Account (login, password) | `https://accounts.helium.k8s.rpp.gmbh` |
| MCP server | `https://mcp.helium.k8s.rpp.gmbh/mcp` |
| Sealing certificate | `https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem` |
| Your apps | `https://<name>.<tenant>.helium.app.rpp.gmbh` |

## Tools

- A web browser (Argo CD and your account).
- `argocd` CLI (optional): an alternative to the Argo CD web UI; [install it](https://argo-cd.readthedocs.io/en/stable/cli_installation/).
- `kubeseal`: encrypts secrets so they can be committed to Git.
- An MCP client (optional): lets an AI assistant read the state of your apps.

## Pages

Read them in this order, or jump to the one you need.

- [Getting started](getting-started.md): concepts, first login, your first app.
- [Does my app fit?](fit.md): limits and alternatives before you start.
- [Deploying apps](deploying-apps.md): Applications, sources, Helm chart checklist.
- [Standards profile](standards.md): the default rules your project is held to and how to adjust them.
- [Workload requirements](workload-requirements.md): Pod Security, resources, kinds you can create.
- [Exposing apps](exposing-apps.md): HTTPRoute, gateway limits, custom domains.
- [Secrets](secrets.md): SealedSecrets, private images, private repositories.
- [Storage](storage.md): storage classes, volumes, platform backups.
- [Databases](databases.md): PostgreSQL with CloudNativePG, storage recommendations, backups.
- [Observing and debugging](observing-and-debugging.md): Argo CD UI, MCP assistant, reading events.
- [Operations](operations.md): scaling, Jobs, releasing from CI, rollback, deleting apps, network access.
- [Limits](limits.md): quota, container defaults, checking usage.
- [lp-check](lp-check.md): check your manifests and charts before you push, locally or in GitHub Actions.
- [App repositories](app-repo.md): Dockerfile, chart from a starter, CI and `AGENTS.md` for an app.
- [AI agents](ai-agents.md): the Launchpad skills for coding agents, MCP setup, the profile in `AGENTS.md`.
- [Troubleshooting](troubleshooting.md): error messages and symptoms, with causes and fixes.
- [Support](support.md): contact, request templates, maintenance, your data.
- [Helium cluster](clusters/helium.md): Helium-specific addresses, quota defaults and storage classes.
