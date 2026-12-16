---
name: lp-security-audit
description: Use when asked for a security audit of a Launchpad app repository (secrets, dependencies, source code, Dockerfile, container image, CI) or of a tenant GitOps repository (SealedSecrets, Applications, values, repository protection), or to check such a repo for leaked secrets, open CVEs or OWASP Top 10, API Top 10 or CI/CD Top 10 risks. Writes one report file with evidence for every finding; changes nothing else. Use lp-review for a standards review of a change, lp-debug for a deployed app that misbehaves.
---

# lp-security-audit

Audits one repository, an app repo or a tenant repo, and writes one report. The audit reads; it changes nothing except writing that report. The scope is what the customer owns: the app, its data, its image, its CI and its namespaces. The platform (cluster, other tenants, Argo CD itself) is out of scope.

<!-- common-rules:begin -->
## Common rules

These rules apply to every `lp-*` skill and are never optional:

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.
<!-- common-rules:end -->

## Never

- Read, print or send secret values. Do not open `.env*`, `*.key`, `*.pem`, `credentials*.json`, `.netrc`, `.npmrc` or `.pypirc` with tokens, Kubernetes Secret `data`, or any file a secret scanner flagged. Report *that* and *where* a secret is exposed (path, line, type), never the value. Redact anything secret-like in tool output before it reaches the report.
- Run any command whose path arguments or globs can reach those files. Enumerate files with `git ls-files` and search content with `git grep` (tracked files only); the redacting scanner in `checks/app/secrets.md` is the only tool that looks at untracked files.
- Guess a version. A version you cannot find pinned in the repo goes under "Not checked".
- Change anything: no commits, pushes or tags, no `npm install`, `pip install` or other commands that rewrite lockfiles, no `docker push`, no `argocd` commands.
- Log in anywhere: no `docker login`, `podman login`, `trivy registry login`. Existing registry logins are used only by `scripts/scan-images.sh`.
- Install tools system-wide or with a package manager. Get every tool through `scripts/tool.sh`; if it is not available, list it under "Not checked" and tell the human how to install it.
- Read live state other than through the read-only MCP server, and only in step 5 when the human enabled it.
- Call GitHub or GitLab APIs, except the read-only repository settings in `checks/gitops/repo-protection.md` and `checks/app/ci.md` when the human allowed it in step 1. Advisory data comes from the sources in `checks/app/dependencies.md` only.
- Put repo content into web searches or advisory queries. Only package names and versions leave the machine.
- Probe or test anything outside the customer's own app and namespaces. Something that looks like it reaches other tenants or the platform goes to the human, to report privately to support; it is not rated here.
- Work around a permission denial or an HTTP 401/403. List the item under "Not checked" with the reason.
- Report a finding without evidence: `path:line` for repo findings, the MCP call and its redacted output for live findings.

## Workflow

1. **Scope.** Confirm the repo root. Read `AGENTS.md` (the standards profile and the "Project overrides" table) and `launchpad.yaml` (tenant, app, repos). Ask the human, in one question each:
   - **Mode:** `app` (app source, Dockerfile, image, CI) or `gitops` (tenant repo: Applications, values, SealedSecrets). Suggest the one that fits the layout: a `Dockerfile` or `chart/` means `app`, `apps/*/application.yaml` means `gitops`.
   - **Live step** through the read-only MCP server (default: no).
   - **Repository settings** read with read-only GitHub or GitLab API calls, if the agent has such a connection (default: no).

   Create the work dir for all audit output: `work=$(mktemp -d "${TMPDIR:-/tmp}/lp-security-audit.XXXXXX")`. Below, `<work>` is that path and `<skill-dir>` the absolute base directory of this skill.
2. **Stack.** Record a short stack summary: languages, frameworks, package managers and lockfiles, Dockerfile and base images, chart, CI system, the image name (`ghcr.io/<owner>/<repo>` from CI or values), and for `gitops` the apps in `apps/`. Read README and docs: every security assumption they state ("only admins can reach /admin", "uploads are scanned") goes into an **assumptions list** for the checks to verify.
3. **Inventory.** List every component with its exact pinned version and where it is pinned (`path:line`): lockfiles, base images (`FROM`), GitHub Actions refs, chart sources and `targetRevision`s. Export the tracked files once; the checks scan this copy, never the working tree:

   ```bash
   mkdir -p <work>/src && git archive HEAD | tar -x -C <work>/src
   ```

4. **Checks.** Choose the check files for the mode:

   | Mode | Check files |
   |---|---|
   | `app` | `checks/app/secrets.md`, `checks/app/dependencies.md`, `checks/app/sast.md`, `checks/app/dockerfile.md`, `checks/app/image-cves.md`, `checks/app/ci.md` |
   | `gitops` | `checks/app/secrets.md`, `checks/gitops/sealed-secrets.md`, `checks/gitops/applications.md`, `checks/gitops/values-secrets.md`, `checks/gitops/repo-protection.md` |

   If your agent can run subagents, dispatch one per check file, all in one batch. Give each: the repo root, `<work>` and `<skill-dir>` as absolute paths, the stack summary, the assumptions list, the inventory, the absolute path of its check file and of `report-template.md`, and the **Never** list above verbatim. Each writes everything it found to `<work>/results/<check>.md` (`<check>` = the check file's name without `.md`; create `<work>/results/` if missing): findings in the template's finding format, its "Not checked" items and any table rows it owns. Its reply is at most about 15 lines: the path of that file, the count of findings per severity and of "Not checked" items, and its top 3 findings, one line each. Without subagents, work through the same check files yourself, one after another, writing the same files.
5. **Live step** (only if enabled): through the read-only MCP server, read the Application's sync and health status and its live spec in `tenants-<tenant>`, and the events and recent logs in each app namespace, naming it explicitly (`<tenant>-<app>`, from the Applications' destinations): the MCP server cannot list namespaces. Use them only to confirm or refute repo findings (a refused object, a crash on a missing secret, a stack trace returned to clients, a secret or personal data printed in logs). Quote only the lines you need, redacted.
6. **Report.** Read the files in `<work>/results/` and the live findings, and merge them. A check without its results file goes under "Not checked" (`<check>`: no result) and its coverage rows say so, never "checked, none". Merge: one finding per root cause (keep all evidence), severity by what an attacker gets (see [Severity](#severity)), at least one OWASP or profile ID on every finding, coverage tables complete, "Not checked" complete. Write it following `report-template.md` to `docs/security/YYYY-MM-DD-security-audit.md` in the audited repo. In `app` mode, the image CVE details go to a second file with the same name plus `-image-cves`. Use the first suffix (none, `-2`, `-3`, ...) for which both files are free; never overwrite either. Write the details file unread; `set -C` makes the shell refuse to overwrite:

   ```bash
   (set -C; { echo "# Image CVE details: <repo name>, YYYY-MM-DD, commit <sha>"; echo; cat <work>/trivy/fixes.md; } > <details file>)
   ```

   If the image scan failed (no `fixes.md`), the report says "Not scanned: <reason>" and there is no second file. Do not commit.
7. **Clean up.** `rm -r <work>`. Keep the state dir `${XDG_CACHE_HOME:-$HOME/.cache}/lp-security-audit/` (downloaded tools and the Trivy cache, reused by later audits). If a script refuses that dir (exit 2: not owned by the user, or writable by others), tell the human; never loosen or work around the check. Reply with the report path, the details file path and the top 5 findings.

## Scripts

Call them as `bash <skill-dir>/scripts/<name>`, in the foreground; `--help` shows the interface.

| Script | Purpose | Output |
|---|---|---|
| `tool.sh <name>` | Path of `trivy`, `gitleaks`, `jq`, `hadolint`, `semgrep`, `zizmor`, `helm`, `yq`: from PATH, Nix if installed, or (trivy, gitleaks, jq, hadolint) a release download checked against its checksums file, kept in the state dir and re-checked against its hash on every use | path on stdout; exit 1 means not available: list it under "Not checked" with the install hint from stderr; exit 2 means the state dir is unsafe |
| `advisories.sh <components.tsv> <out-dir>` | OSV advisories for a list of packages in one batch, with fixed versions and workaround text | `advisories.tsv`, `unknown.tsv`, `errors.tsv`; see `checks/app/dependencies.md` |
| `scan-images.sh <list> <out-dir>` | Vulnerability scan of images through one local Trivy server; uses existing Docker/Podman logins; one scan at a time | `summary.tsv`, `fixes.tsv`, `fixes.md`; set the shell timeout to `0`, it may wait for another scan |

`trivy-vulns.tpl` and `trivy-misconfig.tpl` are Trivy output templates that keep only IDs, packages, versions, files and lines, never code.

## Severity

Rate by what an attacker gets inside the customer's own app, data or namespaces. State in each finding's Impact who the attacker is: anyone on the internet, a signed-in user of the app, a contributor to the repo, or someone who already holds a credential.

| Severity | Meaning |
|---|---|
| Critical | Anyone on the internet, without an account, gets the app's data, its secrets, or code execution in the app |
| High | A signed-in user reaches other users' data or admin functions; a reachable pre-auth CVE; a secret that grants write access to the app's data, repos or images is exposed |
| Medium | Needs a stolen credential, a contributor's access or another precondition; exposure that widens the attack surface |
| Low | Defense-in-depth gap with no known path today |
| Info | Hygiene, notes, things the platform already blocks |

## Common mistakes

- Only reading config and skipping the inventory and the CVE lookup.
- Trusting a README that says something is protected without checking the code that does it.
- Citing a file without a line.
- Reporting a secret's value, or a fix that "deletes it from Git": a committed secret is exposed until it is rotated.
- Running Trivy for images yourself, several at once: they block each other on the cache lock. Use `scan-images.sh`.
- Reading raw scanner JSON or all of `fixes.tsv`: read the summaries and `grep`/`awk` slices.
- Calling a script with a short shell timeout: the scan gets cancelled midway.
- Writing audit output anywhere but `<work>` and the report, or leaving `<work>` behind.
