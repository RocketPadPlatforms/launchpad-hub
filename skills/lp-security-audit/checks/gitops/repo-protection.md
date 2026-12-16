# Check: who can change what is deployed

IDs: CICD-SEC-1 Insufficient Flow Control Mechanisms, CICD-SEC-2 Inadequate Identity and Access Management, CICD-SEC-4 Poisoned Pipeline Execution, SC-2, F5.

On Launchpad, a merge to the tenant repo's `main` is a deployment for values and manifests: only those sync on their own. A change to an `application.yaml` (a release that changes `targetRevision`, a new parameter or source) takes effect only when a human applies it with `argocd app create -f ... --upsert`, so the file and the live Application can differ (`applications.md`). Whoever can write to `main` of the tenant repo, or to the branch an Application tracks in the app repo, can change what runs.

## What to check

- **Branch protection on the tenant repo's `main` (SC-2, CICD-SEC-1):** pull requests required, at least one approving review, status checks (`lp-check`) required, no force pushes, no deletion. Committed rulesets (`.github/rulesets/*.json`) or setup scripts are evidence; with the human's permission from step 1, read the live settings with read-only API calls. Without either, list it under "Not checked".
- **Bypass:** who may bypass the rules (admins, bots, apps). A bypass that is the normal path for every merge is a finding.
- **The app repo:** the same rules on its default branch, and on any branch an Application's `targetRevision` names (`applications.md`).
- **Who can write (CICD-SEC-2):** `CODEOWNERS` for `apps/` and `.github/`; the number of people and bots with write or admin access (only with API permission). Personal access tokens or deploy keys with write access used by automation are a finding unless scoped to one repository.
- **Pipelines on pull requests (CICD-SEC-4):** CI in the tenant repo that runs for pull requests from forks with secrets, or that can push to `main`.
- **Argo CD repository credentials:** for private repositories, read-only credentials (a fine-grained token with contents read, or a read-only deploy key) sealed for Argo CD as the `lp-deploy` skill describes. A credential with write access is a finding (Medium): if Argo CD's copy leaks, it can push.
