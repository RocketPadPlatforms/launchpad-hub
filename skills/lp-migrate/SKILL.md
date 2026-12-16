---
name: lp-migrate
description: >-
  Use when moving an app from Docker Compose, Heroku, Render or a similar
  platform to Launchpad: pick the right starter, map each service to a
  Kubernetes resource, wire the database through lp-database, check what does
  not fit the platform, and hand the result to lp-deploy. Use lp-deploy for
  apps already on Launchpad that need deployment changes.
---

# lp-migrate

Guides moving an app from Docker Compose, Heroku or Render to Launchpad. The process is: check what fits, map the parts, build the chart, hand over to `lp-deploy`. Examples use the tenant `acme` and the app `web`.

<!-- common-rules:begin -->
## Common rules

These rules apply to every `lp-*` skill and are never optional:

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.
<!-- common-rules:end -->

## Step 1: Check what fits

Before mapping anything, flag items that the platform does not support. Read `fixtures/compose.yaml` for a worked example; for a real app read its `compose.yaml` or the Heroku/Render config.

| Flag if you see | Reason | Alternative |
|---|---|---|
| Image runs as root (no `USER` directive, or `USER root`) | Pod Security `restricted` refuses root pods | Rebuild with a non-root user; see "Root and non-root images" in `workload-requirements.md` via `lp-platform` |
| File upload endpoint accepting > 1 MiB | Gateway returns `413` | Accept pre-signed S3 URLs; upload directly to object storage |
| Code that calls the Kubernetes API | API is unreachable from pods | Use a database or Redis for leader election; expose endpoints as env vars |
| SMTP on port 25 | Port 25 is blocked outbound | Use a transactional email provider on port 587 or 465 |
| `ReadWriteMany` volumes, shared mounts across pods | Not available | Store shared state in PostgreSQL or object storage |
| TCP or UDP routes, `GRPCRoute`, `TCPRoute`, `TLSRoute` | Only `HTTPRoute` is accepted | gRPC works over HTTP/2 with an `HTTPRoute`; raw TCP/UDP is not a fit |

See `fit.md` via the `lp-platform` skill for the full checklist and alternatives. Stop and tell the human if any hard limit applies before continuing.

## Step 2: Pick the starter

| App type | Starter |
|---|---|
| Stateless HTTP service, no local state | `web` |
| HTTP service with a volume or a PostgreSQL database | `web-stateful` |

A service with **both** a volume and a database uses `web-stateful`. A service with neither uses `web`. The `lp-deploy` skill has both starters; use it to create the chart.

## Step 3: Map services

### Services → Deployment / Service / HTTPRoute

Each Docker Compose service (or Heroku/Render process type `web`) that exposes HTTP becomes one Deployment in one chart. The chart from the starters already includes a Service (ClusterIP) and an HTTPRoute.

- **Multiple HTTP services:** create one chart per service with `helm create <name> --starter …`. Each is a separate Argo CD Application.
- **Background workers** (Heroku `worker` or Compose services with no exposed port): add a second Deployment in the same chart under a separate `deployment-worker.yaml` template, sharing the same image.
- **Port:** the app must listen on a port ≥ 1024. The starter default is 8080.

### Database → CNPG via `lp-database`

A `postgres` or `db` Compose service becomes a CNPG `Cluster` through `postgres.enabled: true` in `chart/values.yaml`. Use `lp-database` to seal credentials and set up the values. The connection variables (`PGHOST`, `PGDATABASE`, `PGUSER`, `PGPASSWORD`) are injected by the chart automatically.

### Volumes → PVC (RWO only)

A named volume in Compose with no driver (local disk) maps to `persistence.enabled: true` in the `web-stateful` chart. Set `persistence.size` and `persistence.mountPath` to match the original mount.

- Only `ReadWriteOnce` volumes are available; no `ReadWriteMany`.
- Keep `replicaCount: 1` (the chart enforces this when persistence is on).

### Environment variables → values or SealedSecret

| Source | Destination |
|---|---|
| Non-secret config (`NODE_ENV`, `LOG_LEVEL`, …) | `env` list in `chart/values.yaml` |
| Secrets (`DATABASE_URL`, API keys, …) | `existingSecret` in values + a `SealedSecret` in the tenant repo; use `lp-deploy` to seal |

Never put secret values in a values file or in the chart. See `lp-deploy` → Secrets.

## Step 4: Hand over to `lp-deploy`

Once the mapping is clear and no hard limits block the migration:

1. Create the chart with `lp-deploy`, using the chosen starter.
2. Enable `postgres` with `lp-database` if the app has a database.
3. Build the Dockerfile (from `snippets/Dockerfile.example` in the `lp-deploy` skill).
4. Add the Argo CD Application and tenant-repo layout per `lp-deploy` → Workflow.
5. Run `lp-check`.

For database migrations: either run them at app start (before the server binds), or add a Job in `apps/web/manifests/` that connects to `<fullname>-db-rw` (e.g. `web-db-rw` for app `web`) using the same `existingSecret` credentials. A Job that must run before the Deployment rolls out needs an Argo CD sync wave (`argocd.argoproj.io/sync-wave: "-1"` on the Job) or a `PreSync` hook (`argocd.argoproj.io/hook: PreSync`); without one, Job and Deployment start in the same wave. Running migrations at app start is simpler and avoids the hook entirely.
