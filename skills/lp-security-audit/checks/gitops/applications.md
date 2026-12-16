# Check: Applications

IDs: A08 Software or Data Integrity Failures, CICD-SEC-1 Insufficient Flow Control Mechanisms, CICD-SEC-3 Dependency Chain Abuse, CICD-SEC-9 Improper Artifact Integrity Validation, F5, F10, IMG-4, PLT-4, PLT-9.

Read every `apps/*/application.yaml` (and any other Argo CD `Application` in the repo) and the values files it uses. Fill the report's Applications table, one row per Application.

## What to check

- **Chart source pinned (F5, CICD-SEC-9):** the source that holds the chart (the app repo, `path: chart`) has `targetRevision` set to a full 40-character commit SHA or a release tag, never a branch (`main`, `HEAD`) or a range. A branch means every push to the app repo deploys without a tenant-repo change: anyone who can push there deploys to production. Finding, Medium; High if the app repo has no branch protection (`repo-protection.md`). The tenant repo's own `ref: values` and manifests sources track `main` by design.
- **Image pinned (IMG-4, F10):** `image.tag` (in `helm.parameters` or the values) is the commit hash or a digest that matches the chart's `targetRevision`, never `latest` or a moving tag. Staging and production use the same image when they run the same release.
- **`repoURL` expected:** every source's `repoURL` is the app repo or the tenant repo from `launchpad.yaml` (`repo`, `repos`), written exactly as registered (same `.git` suffix, no trailing slash). An unknown repository, a fork or a personal repo is a finding (CICD-SEC-3): whoever controls it controls what runs.
- **Destination:** `server: https://kubernetes.default.svc`, `namespace` a namespace starting with `<tenant>-` (by convention `<tenant>-<app>`); `metadata.namespace` `tenants-<tenant>`; `spec.project` `<tenant>`. Anything else is refused by the platform.
- **Sync policy deliberate:** `automated` with `prune` and `selfHeal` is the documented default. `prune: false` or `Prune=false` on stateful resources (volumes, databases) is deliberate data protection; say so as Info. `selfHeal: false` lets changes made in the UI survive and drift from Git: Low unless documented. `allowEmpty: true` lets an empty render delete everything: Medium unless documented.
- **Kinds (PLT-4):** the rendered chart and manifests create only allowed kinds; no `Ingress`, `NetworkPolicy`, `ServiceMonitor`, CRDs or cluster-scoped objects. One refused object fails the whole sync.
- **Applications by hand (PLT-9):** no `ApplicationSet`, and no Application that deploys other Applications (app of apps): both are refused.
- **Run `lp-check`** on every `application.yaml` and record the result per Application in the table. Every FAIL is a finding with the `lp-check` message as evidence.
- **File against live Application:** the file is not synced; Argo CD keeps the Application as it was created or last updated with `argocd app create -f ... --upsert`, and `argocd app set` or the UI can change it without a Git change. With the live step (`SKILL.md` step 5), read each Application in `tenants-<tenant>` through the read-only MCP server and compare every `sources[]` (or `source`) `repoURL`, `targetRevision` and `path`, the `helm.parameters` and the destination with the file. A difference is a finding (Medium if the live chart source tracks a branch or an unknown repository, otherwise Low: the file no longer documents what runs). Without the live step, list "live Application spec not compared" under "Not checked".

Info, one line: the project's AppProject (operator-owned, not in this repo) refuses sources outside the registered repositories, destinations outside `<tenant>-*`, cluster-scoped kinds and the platform's blocked kinds; its settings are not audited here, `lp-check` checks Applications against them.
