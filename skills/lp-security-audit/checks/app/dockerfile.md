# Check: Dockerfile

IDs: Docker Security Cheat Sheet rules #2, #3, #4, #7, #8, #12, #13; A02 Security Misconfiguration, A08 Software or Data Integrity Failures; IMG-1, IMG-2, IMG-3, IMG-4, PLT-1, PLT-2, F7, SA.

## 1. Scanners

Run hadolint on every Dockerfile, and Trivy's misconfiguration scan over the Dockerfiles and the chart; the template keeps only ID, severity, title, file and line:

```bash
HL=$(bash <skill-dir>/scripts/tool.sh hadolint)
git -C <repo> ls-files '*Dockerfile*' '*Containerfile*' | while IFS= read -r f; do "$HL" --no-color "<work>/src/$f"; done > <work>/hadolint.txt
T=$(bash <skill-dir>/scripts/tool.sh trivy)
"$T" config --cache-dir <work>/trivy-config-cache --quiet --format template --template "@<skill-dir>/scripts/trivy-misconfig.tpl" --output <work>/trivy-config.tsv <work>/src
```

hadolint exits non-zero when it finds something; that is not a failure. Drop leads about a missing `HEALTHCHECK`: Kubernetes ignores it and uses the chart's probes. Each result is a lead: confirm it in the file before it becomes a finding. A missing tool goes under "Not checked" and you check by hand.

## 2. What to check

- **User (IMG-1, rule #2):** a numeric non-root `USER` (for example `USER 10001`) in the final stage, with IDs ≤ 65535 (PLT-2), and the chart sets `runAsNonRoot: true` and the same `runAsUser`/`runAsGroup`/`fsGroup`. A name instead of a number can't be checked by `runAsNonRoot`.
- **Base images (IMG-2, IMG-4, rule #13):** every `FROM` pinned by digest (`@sha256:`), at least by an exact version tag, never `latest` or no tag. The final stage is minimal or distroless; build tools, compilers and package managers stay in the build stage.
- **Secrets in the image (rule #12):** no secrets in `ARG`, `ENV`, `COPY`ed files or layers (a file deleted in a later layer is still in the image). Build secrets only with `RUN --mount=type=secret`. `.dockerignore` excludes `.git`, `.env*`, keys and local config.
- **Privileges (rules #3, #4, PLT-1):** nothing needs root at runtime, extra capabilities, setuid binaries or privilege escalation; the chart drops `ALL` capabilities, sets `allowPrivilegeEscalation: false` and `seccompProfile: RuntimeDefault`. The platform refuses pods without these; the Dockerfile must not depend on them.
- **Resources (rule #7, PLT-3, RES):** limits are set in the chart, not the Dockerfile: every container has CPU and memory requests and a memory limit equal to its request. Run `lp-check` on the repo; a FAIL on resources is a finding with its message as evidence.
- **Read-only root filesystem (IMG-3, rule #8):** the app writes only to `/tmp` or a mounted volume, so the chart can set `readOnlyRootFilesystem: true` with an `emptyDir` at `/tmp`.
- **Port (F7):** `EXPOSE` and the app's listen port ≥ 1024, plain HTTP; TLS ends at the platform's gateway.
- **Integrity (A08):** no `curl | sh`, no `ADD <url>` without a checksum; downloaded binaries are checked against a checksum.
- **Service account token (SA):** the chart sets `automountServiceAccountToken: false`; the app makes no Kubernetes API calls (PLT-6), so the token is only a risk.
