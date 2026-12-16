<!-- launchpad:begin -->
## Launchpad

This project deploys to Launchpad. Use the `lp-platform` skill for what the platform offers, forbids and expects; the customer docs are at https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/index.md. This section is generated: change the profile under "Project overrides" below, not here.

### Rules for agents

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.

### Standards profile

Tiers: `MUST` required, `SHOULD` deviate only with a reason, `COULD` optional, `WON'T` out of scope. Items marked "enforced" are refused by the platform and cannot be lowered. Why each item exists: https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/standards.md

| ID | Rule | Tier | Scope |
|---|---|---|---|
| PLT-1 | PSS restricted (no privilege escalation, drop ALL, RuntimeDefault seccomp, allowed volumes) | MUST (enforced) | B |
| PLT-2 | UID/GID/fsGroup ≤ 65535, `hostUsers:false` | MUST (enforced) | B |
| PLT-3 | Memory request = limit | MUST (enforced) | B |
| PLT-4 | Only allowed kinds; disable NetworkPolicy, ServiceMonitor, Ingress, CRDs, ClusterRoles in charts | MUST (enforced) | B |
| PLT-6 | No Kubernetes API calls from pods | MUST (enforced) | A |
| PLT-8 | Chart renders deterministically: no `lookup`, random, `gen*`, `now` | MUST | A |
| F1 | One app per repo, chart in the app repo, values in the tenant repo | SHOULD | B |
| F2 | Lockfiles; no runtime installs | MUST | A |
| F3 | Config via env or mounted files; secrets only as namespace-scoped SealedSecrets; no plain Secret in Git | MUST | B |
| F4 | Backing services by URL + Secret credentials; Postgres via CNPG `-rw` | SHOULD | B |
| F5 | CI builds image; release = commit; `targetRevision` pinned to SHA/tag; rollback via `git revert` | MUST | B |
| F6 | Stateless; state in CNPG or RWO PVC | MUST | A |
| F7 | Plain HTTP on a port ≥ 1024 | MUST | A |
| F9 | Handle SIGTERM, fast start, clients reconnect | MUST | A |
| F11 | JSON logs to stdout, one event per line, fatal error before exit, no secrets/PII | MUST | A |
| F12 | Migrations/one-offs as Jobs from the same image; CronJob TTL + history limits | MUST | B |
| PRB | Readiness + liveness; liveness without dependency checks | MUST | B |
| RES | Explicit CPU/memory | SHOULD | B |
| IMG-1 | Numeric non-root `USER`, `runAsNonRoot: true` | SHOULD | B |
| IMG-2 | Minimal/distroless base | SHOULD | A |
| IMG-3 | `readOnlyRootFilesystem: true` + emptyDir `/tmp` | SHOULD | B |
| SA | `automountServiceAccountToken: false` | SHOULD | B |
| SEC-1 | AuthN/AuthZ/CORS in the app, per object (A01, API1, API5) | MUST | A |
| SEC-2 | Parameterized queries, input validation (A05) | MUST | A |
| SEC-3 | Validate user-supplied URLs (SSRF, API7) | MUST | A |
| SEC-4 | Per-client rate limits (API4, API6) | SHOULD | A |
| SEC-5 | Client IP = last `X-Forwarded-For` entry | MUST | A |
| SEC-6 | Large uploads direct to object storage; long work async | MUST | A |
| SEC-7 | Fail closed, generic errors (A10) | SHOULD | A |
| SEC-8 | Never paste secret values into an AI chat; seal locally | MUST | B |
| SC-1 | Vulnerability scan in CI + Renovate/Dependabot (A03) | SHOULD | A |
| SC-2 | Actions pinned by SHA; branch protection | SHOULD | B |
| SC-3 | SBOM (SPDX/CycloneDX) | SHOULD | A |
| SC-4 | SLSA Build L2 provenance; cosign keyless | COULD | A |
| SC-5 | OpenSSF Scorecard | COULD | A |
| OBS-1 | OpenTelemetry to an external backend; security events to own alerting (A09) | COULD | A |
| API-1 | OpenAPI spec, versioned API (API9) | SHOULD | A |
<!-- launchpad:end -->

## Project overrides

Lower or raise an item for this project here, with a reason. Enforced items cannot be overridden.

| ID | Tier | Reason |
|---|---|---|
