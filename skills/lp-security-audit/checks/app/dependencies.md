# Check: dependencies (OSV)

IDs: A03 Software Supply Chain Failures, A08 Software or Data Integrity Failures, API10 Unsafe Consumption of APIs, CICD-SEC-3 Dependency Chain Abuse, F2, SC-1.

Input: the inventory from `SKILL.md` step 3 and the exported tracked files in `<work>/src`. Only package names and versions leave the machine.

## 1. Lockfiles (F2)

- Every package manager in use has a committed lockfile (`package-lock.json`, `pnpm-lock.yaml`, `yarn.lock`, `poetry.lock`, `uv.lock`, `requirements.txt` with pinned versions and hashes, `go.sum`, `Cargo.lock`, `Gemfile.lock`, `composer.lock`, ...). A manifest without a lockfile is a finding: builds pull whatever is newest.
- The Dockerfile installs from the lockfile (`npm ci`, `pnpm install --frozen-lockfile`, `pip install --require-hashes`, `uv sync --locked`), never `npm install` or an unpinned `pip install`.
- Nothing installs at runtime: no package installs in the entrypoint or start script (F2: there is no shell on the platform to repair it).
- Private registries and git dependencies: from which source, pinned how.

## 2. Advisories per package

List every package in the lockfiles with Trivy (it reads the lockfiles offline, without a vulnerability database), then map them to OSV names:

```bash
T=$(bash <skill-dir>/scripts/tool.sh trivy)
"$T" fs --quiet --offline-scan --format cyclonedx --output <work>/sbom.json <work>/src
J=$(bash <skill-dir>/scripts/tool.sh jq)
"$J" -r -f <skill-dir>/scripts/sbom-components.jq <work>/sbom.json | sort -u > <work>/components.tsv
bash <skill-dir>/scripts/advisories.sh <work>/components.tsv <work>/osv
```

`advisories.sh` takes at most 500 packages. With more, split the list (`split -l 500 <work>/components.tsv <work>/components-part-`) and run it once per part into its own directory (`<work>/osv-aa`, ...).

- `advisories.tsv`: every advisory affecting the pinned version, with aliases (CVE IDs), severity, fixed versions and the advisory's workaround text. Read it with `grep`/`awk` slices per package.
- `unknown.tsv`: OSV does not know the package. Usually the project's own module or a private package: list private ones under "Not checked" (no public advisory source). For packages named `github.com/<owner>/<repo>/...` (Go modules), the script also loads the repository's public advisory page `https://github.com/<owner>/<repo>/security/advisories` (a web page, no API, only the repository name is sent) and records the count in `github_advisories`: `0` means none published, a number means review the listed `ids`, `error` means the page did not load (list under "Not checked").
- `errors.tsv` and exit code 3 (OSV unreachable): list under "Not checked". Exit code 2 names the line OSV rejected: fix it and re-run; fetched advisories are reused.

The language runtime itself (Node.js, Python, the JVM) comes with the base image: `image-cves.md` covers it.

## 3. Impact per advisory

For each advisory that affects a pinned version:

- **Used?** Is the vulnerable function, option or code path used? Cite `path:line` of the call, or say the package is only a build or test dependency (then it is not in the image: check the Dockerfile's final stage).
- **Who can reach it?** Anyone on the internet, a signed-in user, nobody (not called with external input).
- **Mitigation:** the workaround from `advisories.tsv` (for High and Critical, read the advisory page before writing "none published").
- **Fixed in:** the first fixed version, "not available yet" or "none planned (end of life)".

Status, exactly one: `exploitable` (used and reachable), `not applicable` (not used, not reachable, or not in the image), `fixed in pinned version`. Severity follows reachability: an exploitable advisory reachable from the internet is High or Critical regardless of its score; build-only is at most Low.

## 4. Updates (SC-1)

- Renovate or Dependabot configured for every ecosystem in use, including the Dockerfile and GitHub Actions? Missing is Low: SC-1 is a SHOULD in the profile.
- Automerge on which update types: automerging major updates or unpinned sources is a finding.
