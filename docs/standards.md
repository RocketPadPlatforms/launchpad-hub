# Standards profile

Launchpad uses a default standards profile drawn from industry sources and
adapted to what the platform enforces, allows and blocks. The profile is
written into `AGENTS.md` in your project and can be adjusted per project;
see [Changing the profile for your project](#changing-the-profile-for-your-project).

## Tiers

| Tier | Meaning |
|---|---|
| `MUST` | Required. The platform enforces some of these (see "Enforced" below); others are required by the profile. |
| `SHOULD` | Strongly recommended. Deviating needs a reason. |
| `COULD` | A good idea; take it or leave it. |
| `WON'T` | Explicitly out of scope for this profile. |

**Enforced** means the platform refuses or overwrites the object. An enforced
item is always `MUST` and cannot be lowered or removed from the profile.

## Scope

`A` = app repo (Dockerfile, app source, CI).
`G` = tenant GitOps repo (Applications, charts, values).
`B` = both.

## Profile

| ID | Rule | Tier | Why on Launchpad | Scope |
|---|---|---|---|---|
| PLT-1 | PSS restricted (no privilege escalation, drop ALL, RuntimeDefault seccomp, allowed volumes) | MUST (enforced) | Pods never get created; reason only in `FailedCreate` event | B |
| PLT-2 | UID/GID/fsGroup ≤ 65535, `hostUsers:false` | MUST (enforced) | User namespaces | B |
| PLT-3 | Memory request = limit | MUST (enforced) | Memory request ≠ limit is refused | B |
| PLT-4 | Only allowed kinds; disable NetworkPolicy, ServiceMonitor, Ingress, CRDs, ClusterRoles in charts | MUST (enforced) | One refused object fails the whole sync | B |
| PLT-5 | ClusterIP; HTTPRoute on ListenerSet `<tenant>`; no regex; ≤ 16 rules; timeouts ≤ 60 s | MUST (enforced) | Only way in | G |
| PLT-6 | No Kubernetes API calls from pods | MUST (enforced) | API unreachable | A |
| PLT-7 | PDB allows ≥ 1 unavailable; PriorityClass `tenant` only | MUST (enforced) | Drains | G |
| PLT-8 | Chart renders deterministically: no `lookup`, random, `gen*`, `now` | MUST | Argo CD renders; random values cause perpetual diff | A |
| PLT-9 | Applications created by hand; no ApplicationSets / app-of-apps | MUST (enforced) | Refused | G |
| F1 | One app per repo, chart in the app repo, values in the tenant repo | SHOULD | rpp-tenant multi-source layout | B |
| F2 | Lockfiles; no runtime installs | MUST | No shell to repair | A |
| F3 | Config via env or mounted files; secrets only as namespace-scoped SealedSecrets; no plain Secret in Git | MUST | Sealed value bound to name + namespace | B |
| F4 | Backing services by URL + Secret credentials; Postgres via CNPG `-rw` | SHOULD | Failover/swap | B |
| F5 | CI builds image; release = commit; `targetRevision` pinned to SHA/tag; rollback via `git revert` | MUST | selfHeal undoes UI rollbacks | B |
| F6 | Stateless; state in CNPG or RWO PVC | MUST | No RWX; pods move during maintenance | A |
| F7 | Plain HTTP on a port ≥ 1024 | MUST | TLS ends at the gateway | A |
| F8 | Scale with replicas/HPA; ≥ 2 replicas if it must stay up; `maxReplicas` fits quota | SHOULD | Quota counts limits; rolling updates need headroom | G |
| F9 | Handle SIGTERM, fast start, clients reconnect | MUST | Maintenance restarts; 1 h connection lifetime | A |
| F10 | Promote the same image digest staging → prod | SHOULD | Shared quota | G |
| F11 | JSON logs to stdout, one event per line, fatal error before exit, no secrets/PII | MUST | Live logs are the only signal | A |
| F12 | Migrations/one-offs as Jobs from the same image; CronJob TTL + history limits | MUST | No exec; Jobs count against quota | B |
| PRB | Readiness + liveness; liveness without dependency checks | MUST | Argo CD health, rollouts | B |
| RES | Explicit CPU/memory | SHOULD | 512Mi default eats the 8Gi quota | B |
| IMG-1 | Numeric non-root `USER`, `runAsNonRoot: true` | SHOULD | Weaker default otherwise | B |
| IMG-2 | Minimal/distroless base | SHOULD | No exec anyway | A |
| IMG-3 | `readOnlyRootFilesystem: true` + emptyDir `/tmp` | SHOULD | Not part of PSS | B |
| IMG-4 | No `latest`/mutable tags; digest pin | MUST no `latest`, SHOULD digest | Change without Git change | G |
| SA | `automountServiceAccountToken: false` | SHOULD | Token useless, only risk (K01) | B |
| SEC-1 | AuthN/AuthZ/CORS in the app, per object (A01, API1, API5) | MUST | Gateway authenticates no one | A |
| SEC-2 | Parameterized queries, input validation (A05) | MUST | | A |
| SEC-3 | Validate user-supplied URLs (SSRF, API7) | MUST | Internet egress open | A |
| SEC-4 | Per-client rate limits (API4, API6) | SHOULD | Shared 100 rps budget | A |
| SEC-5 | Client IP = last `X-Forwarded-For` entry | MUST | Earlier entries forgeable | A |
| SEC-6 | Large uploads direct to object storage; long work async | MUST | 1 MiB body, 60 s timeout | A |
| SEC-7 | Fail closed, generic errors (A10) | SHOULD | | A |
| SEC-8 | Never paste secret values into an AI chat; seal locally | MUST | | B |
| SC-1 | Vulnerability scan in CI + Renovate/Dependabot (A03) | SHOULD | Platform does not scan tenant images | A |
| SC-2 | Actions pinned by SHA; branch protection | SHOULD | Release = commit to tenant repo | B |
| SC-3 | SBOM (SPDX/CycloneDX) | SHOULD | Cheap with buildx/syft | A |
| SC-4 | SLSA Build L2 provenance; cosign keyless | COULD | No admission verification (raise if that changes) | A |
| SC-5 | OpenSSF Scorecard | COULD | Signal only | A |
| OBS-1 | OpenTelemetry to an external backend; security events to own alerting (A09) | COULD | No tenant metrics; egress open | A |
| API-1 | OpenAPI spec, versioned API (API9) | SHOULD | Inventory of exposed surface | A |
| DB-1 | CNPG ScheduledBackup to ObjectStore | SHOULD (MUST for prod data) | Data lost on prune/namespace deletion | G |

## Rejected or downgraded

| Item | Status | Reason |
|---|---|---|
| 12F III "config strictly in env vars" | Outdated | Mounted files fine; K03 warns about secrets in env |
| Procfile, dynos, `PORT`, REPL admin | Rejected | Heroku-specific; no exec |
| Prometheus telemetry | WON'T | ServiceMonitor/PodMonitor refused |
| 12F Identity factor proposal | WON'T for now | No API access, no token federation |
| Docker rules #0, #1, #11 | N/A | Platform-owned |
| `runAsNonRoot` as hard rule | SHOULD | Not insisted on under user namespaces |
| K04-K10 | Platform | Tenant NetworkPolicy refused |
| HSTS/nosniff from the app | Not needed | Gateway overwrites |
| External Secrets, Vault, LoadBalancer, GRPCRoute, OCI charts, RWX, GPUs | WON'T | Refused or unavailable |
| SLSA L3, hermetic builds, admission signature checks | WON'T as default | Cost; no platform verification |

## Changing the profile for your project

The profile is written into the `AGENTS.md` file at the root of your project,
between the markers `<!-- launchpad:begin -->` and `<!-- launchpad:end -->`.
Each item is listed with its tier. That part is replaced when the section is
updated, so do not edit it. To adjust the profile for a project, add a row to
the "Project overrides" table below the end marker, with the item, its new
tier and a reason. For example, if your project intentionally has no public
API, add `| API-1 | COULD | No public API |`. See [AI agents](ai-agents.md).

Enforced items (marked "enforced" in the table above) cannot be lowered or
removed: the platform will refuse the objects regardless of what the profile
says.

## Sources

The profile draws from these sources:

| Source | Version / URL |
|---|---|
| 12-Factor App | Open-sourced Nov 2024 — https://12factor.net |
| Beyond the 12-Factor App (15 factors) | O'Reilly — https://www.oreilly.com/library/view/beyond-the-twelve-factor/9781492042631/ |
| OWASP Top 10 | 2025 — https://top10.owasp.org/2025/ |
| OWASP API Security Top 10 | 2023 — https://owasp.org/projects/api-security-project |
| OWASP Kubernetes Top 10 | 2025 — https://kubernetes-top10.owasp.org/ |
| OWASP Docker Security Cheat Sheet | https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html |
| Pod Security Standards restricted | https://kubernetes.io/docs/concepts/security/pod-security-standards/#restricted |
| SLSA | v1.2 — https://slsa.dev/blog/2025/11/announce-slsa-v1.2 |
| SBOM / cosign / OpenSSF Scorecard | https://docs.sigstore.dev — https://github.com/ossf/scorecard |
