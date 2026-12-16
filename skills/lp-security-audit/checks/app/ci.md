# Check: CI

IDs: CICD-SEC-1 Insufficient Flow Control Mechanisms, CICD-SEC-2 Inadequate Identity and Access Management, CICD-SEC-4 Poisoned Pipeline Execution, CICD-SEC-5 Insufficient PBAC, CICD-SEC-6 Insufficient Credential Hygiene, CICD-SEC-7 Insecure System Configuration, CICD-SEC-8 Ungoverned Usage of 3rd Party Services, CICD-SEC-9 Improper Artifact Integrity Validation, CICD-SEC-10 Insufficient Logging and Visibility, SC-1, SC-2, SC-3, SC-4, SC-5, F5, F10.

## 1. zizmor (GitHub Actions)

```bash
"$(bash <skill-dir>/scripts/tool.sh zizmor)" --offline --format plain <work>/src/.github/workflows
```

If `tool.sh` exits 1, list zizmor under "Not checked" with its install hint and check by hand. Report each zizmor finding you confirm with its rule and `path:line`.

## 2. By hand

- **Pinning (SC-2, CICD-SEC-3, -8):** every `uses:` pinned by full 40-character commit SHA with a version comment (`@<sha> # v4.2.0`). A tag or branch is a finding: a moved tag runs new code with the job's token and secrets. Docker images in `container:`/`services:` by digest.
- **Token permissions (CICD-SEC-5):** a top-level `permissions:` that is read-only (`contents: read`) or empty, and write scopes only on the job that needs them (`packages: write` only on the job that pushes). No `permissions: write-all`, and no missing `permissions:` block (the default may be write).
- **Untrusted triggers (CICD-SEC-4):** `pull_request_target` and `workflow_run` that check out or run the PR's code are findings (fork code with the base repo's secrets). `${{ github.event.* }}` (titles, branch names, bodies) inside `run:` is script injection: pass it through `env:` instead.
- **Secrets in CI (CICD-SEC-6):** only the secrets each job needs; no secrets in jobs that run for PRs from forks; no secret values in workflow files or printed in logs. Long-lived registry passwords where `GITHUB_TOKEN` would do are a finding. CI holds no Argo CD or cluster credentials: deployment is a tenant-repo commit (F5).
- **Self-hosted runners (CICD-SEC-7):** on a public repository, a finding.
- **Artifact integrity (CICD-SEC-9, SC-3, SC-4):** the image that is pushed is the one that was scanned and tested; it is tagged with the commit (never only `latest`), carries an SBOM, and is signed or has provenance if the team uses it. The same image digest is promoted from staging to production, not rebuilt (F10).
- **Vulnerability scan (SC-1):** the image and the dependencies are scanned in CI before push, and the job fails on fixable High and Critical findings.
- **Flow control (CICD-SEC-1, CICD-SEC-2):** see `checks/gitops/repo-protection.md` for the branch rules; here only whether CI can push to protected branches or create releases without review (bots with bypass rights).
- **Visibility (CICD-SEC-10):** CI run logs are kept long enough to trace a release back (GitHub keeps them 90 days by default); a release can be traced from the tenant-repo commit to the app commit, the CI run and the image digest.
- **OpenSSF Scorecard (SC-5):** Info only, if present.

GitLab CI: the same questions for `.gitlab-ci.yml` (`include:` refs pinned, protected variables and branches, `rules` for merge requests from forks, runner tags).

## 3. Repository settings (only if allowed in step 1)

If the human allowed read-only API calls, read the default branch's protection or rulesets, the Actions settings (default workflow permissions, allowed actions, fork PR approval) and Dependabot alerts status. Otherwise list them under "Not checked" ("repository settings not read").
