# App repositories

An app repository holds the source of one app, the Dockerfile that builds its image, the Helm chart that deploys it, and the CI that checks and publishes both (F1). The values per environment, the SealedSecrets and the Argo CD Application live in your tenant repository; see [Repository layout](deploying-apps.md#repository-layout). The IDs below refer to the [standards profile](standards.md). The `lp-deploy` skill sets all of this up for you; see [AI agents](ai-agents.md).

The files named here are in the `snippets/` and `starters/` folders of this repository.

## Dockerfile

Start from `snippets/Dockerfile.example` and copy `snippets/dockerignore` to `.dockerignore`.

- Multi-stage: build tools stay in the build stage, the final stage is a minimal base without a shell (IMG-2).
- Every base image pinned by digest (IMG-4), dependencies installed from lockfiles at build time, never at runtime (F2).
- A numeric non-root `USER`, at most 65535 (IMG-1, PLT-2); see [User namespaces](workload-requirements.md#user-namespaces).
- No secrets in `ARG` or `ENV`: both end up in the image (F3). Use build secrets for credentials the build needs.
- The app serves plain HTTP on a port ≥ 1024 (F7); TLS ends at the gateway, see [Exposing apps](exposing-apps.md).

## Helm chart

Create the chart in `chart/` from a starter, under the app's name (`helm create` writes the name into the chart), with a checkout of this repository at `<hub>`:

```bash
helm create web --starter "$(realpath <hub>/starters/web)" && mv web chart
```

`starters/web` is a stateless web app; `starters/web-stateful` adds an optional volume and an optional CloudNativePG database (see [Databases](databases.md)). Both meet [Workload requirements](workload-requirements.md) as they are: restricted security context (PLT-1, IMG-3), memory request = limit (PLT-3, RES), no kinds the platform refuses (PLT-4), an `HTTPRoute` on your tenant's `ListenerSet` (PLT-5), a disabled service account token (SA), readiness and liveness probes (PRB), and a deterministic render (PLT-8).

Set `tenant` and `appDomain` in `chart/values.yaml`. Set `podSecurityContext.runAsUser`, `runAsGroup` and `fsGroup` to the numeric user of your image (the snippet uses `10001`). Secrets are referenced by name only, through `existingSecret` (F3); see [Secrets](secrets.md).

## CI

Copy `snippets/github-workflow.yml` to `.github/workflows/ci.yml`. It builds the image, scans it for vulnerabilities (SC-1), checks the chart with [lp-check](lp-check.md), and on `main` pushes `ghcr.io/<owner>/<repo>:<7-character commit hash>` with an SBOM and provenance (SC-3, SC-4). Its actions are pinned by commit SHA (SC-2); set the `lp-check` action to the release of this repository you use. Add a `launchpad.yaml` with your tenant and repositories; see [launchpad.yaml](lp-check.md#launchpadyaml).

CI does not deploy. A release is a commit to your tenant repository that pins the Application to the app's commit and image tag, and a rollback is `git revert` of that commit (F5); see [Releasing from CI](operations.md#releasing-from-ci) and [Rolling back](operations.md#rolling-back).

## AGENTS.md

`AGENTS.md` at the root carries the Launchpad section: rules for AI agents and the [standards profile](standards.md) for app repositories. It is the text between `<!-- launchpad:begin -->` and `<!-- launchpad:end -->`, followed by a "Project overrides" table for your changes to the profile. `CLAUDE.md` contains the line `@AGENTS.md`, so Claude Code reads the same file. The section is `snippets/agents-section.md`; [AI agents](ai-agents.md) explains how it is updated.
