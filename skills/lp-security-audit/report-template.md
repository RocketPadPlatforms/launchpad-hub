# Report template

Fill every section, in this order. Empty sections say "None"; never drop a section. Sections marked (app) or (gitops) appear only in that mode.

## Finding format

Each check writes findings to its results file in exactly this shape:

```markdown
### <ID>. <Title>

- **Severity:** Critical | High | Medium | Low | Info
- **IDs:** OWASP (A0x, APIx, CICD-SEC-x, Docker rule #x) and profile IDs (F3, IMG-4, ...), at least one
- **Evidence:** `path:line`, or the MCP call and its redacted output; one bullet each
- **Impact:** who can exploit it (internet, signed-in user, contributor, credential holder) and what they get
- **Mitigation:** (CVE findings only) what can be done before a fix is available, from the advisory's workaround, or "none published"
- **Fix:** for CVE findings "upgrade <package> to <version>", "not available yet" or "none planned (end of life)"; otherwise the concrete change and the file to change
```

IDs: `C1`, `H1`, `M1`, `L1`, `I1`, ... per severity, assigned at merge.

## Report

```markdown
# Security audit: <repo name>

- **Repository:** <path or URL>, commit <sha>
- **Date:** YYYY-MM-DD
- **Mode:** app | gitops
- **Stack:** <stack summary, one line per layer>
- **Live step:** ran | not run

## Summary

| Critical | High | Medium | Low | Info |
|---|---|---|---|---|
| n | n | n | n | n |

Top 5: one line each, ID and title.

## Findings

### Critical
### High
### Medium
### Low
### Info

## Dependencies (app)

| Package | Version | Pinned at | Advisory | Severity | Status | Mitigation | Fixed in |
|---|---|---|---|---|---|---|---|

Status is one of: exploitable, not applicable, fixed in pinned version. One row per advisory that affects a pinned version. A lockfile that was not scanned is listed under "Not checked"; a partial scan is never presented as complete.

## Container image (app)

| Image | Critical | High | Medium | Low | Fixable | Scan status |
|---|---|---|---|---|---|---|

From `summary.tsv`: the app's own image and its base images. Fixable: Critical and High findings with a fixed package version.

## Applications (gitops)

| Application | Chart source `targetRevision` | Destination | Sync policy | lp-check | Live spec = file |
|---|---|---|---|---|---|

Live spec = file: `yes`, `no (<field>)` or `not compared (live step off)`.

## Coverage

### OWASP Top 10 2025 (app)

| ID | Risk | Result |
|---|---|---|
| A01 | Broken Access Control | |
| A02 | Security Misconfiguration | |
| A03 | Software Supply Chain Failures | |
| A04 | Cryptographic Failures | |
| A05 | Injection | |
| A06 | Insecure Design | |
| A07 | Authentication Failures | |
| A08 | Software or Data Integrity Failures | |
| A09 | Security Logging and Alerting Failures | |
| A10 | Mishandling of Exceptional Conditions | |

### OWASP API Security Top 10 2023 (app, if the app serves an API)

| ID | Risk | Result |
|---|---|---|
| API1 | Broken Object Level Authorization | |
| API2 | Broken Authentication | |
| API3 | Broken Object Property Level Authorization | |
| API4 | Unrestricted Resource Consumption | |
| API5 | Broken Function Level Authorization | |
| API6 | Unrestricted Access to Sensitive Business Flows | |
| API7 | Server Side Request Forgery | |
| API8 | Security Misconfiguration | |
| API9 | Improper Inventory Management | |
| API10 | Unsafe Consumption of APIs | |

### OWASP Top 10 CI/CD Security Risks

| ID | Risk | Result |
|---|---|---|
| CICD-SEC-1 | Insufficient Flow Control Mechanisms | |
| CICD-SEC-2 | Inadequate Identity and Access Management | |
| CICD-SEC-3 | Dependency Chain Abuse | |
| CICD-SEC-4 | Poisoned Pipeline Execution | |
| CICD-SEC-5 | Insufficient PBAC (Pipeline-Based Access Controls) | |
| CICD-SEC-6 | Insufficient Credential Hygiene | |
| CICD-SEC-7 | Insecure System Configuration | |
| CICD-SEC-8 | Ungoverned Usage of 3rd Party Services | |
| CICD-SEC-9 | Improper Artifact Integrity Validation | |
| CICD-SEC-10 | Insufficient Logging and Visibility | |

### OWASP Docker Security Cheat Sheet (app)

| Rule | Topic | Result |
|---|---|---|
| #2 | Set a user | |
| #3 | Limit capabilities | |
| #4 | Prevent in-container privilege escalation | |
| #7 | Limit resources | |
| #8 | Read-only filesystem and volumes | |
| #9 | Container scanning in CI/CD | |
| #12 | Secrets not in the image | |
| #13 | Supply chain security | |

Rules #0, #1, #5, #6, #10 and #11 are the platform's (host, daemon, network, seccomp, runtime); they are not rated here.

Result: `findings: <IDs>`, `checked, none`, or `N/A (<reason>)`. A design risk the repo cannot show (A06, API6) is `N/A (needs the design; not visible in code)` unless the code shows it.

## Not checked

One bullet per item: what, and why (tool not available, live step off, settings not readable, image not pullable, ...).

Sources: https://owasp.org/Top10/2025/, https://owasp.org/API-Security/editions/2023/en/0x11-t10/, https://owasp.org/www-project-top-10-ci-cd-security-risks/, https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html

## Image CVE details (app)

<n> Critical and High findings with package, installed and fixed version: [<report name>-image-cves.md](<report name>-image-cves.md)
```

The details file is `<report name>-image-cves.md` next to the report: a heading followed by `fixes.md` unchanged (`SKILL.md` step 6), so the table is never written by hand. If the image scan failed, the section says "Not scanned: <reason>" and there is no details file.
