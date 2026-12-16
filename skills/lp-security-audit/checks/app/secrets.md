# Check: secrets

IDs: A04 Cryptographic Failures, CICD-SEC-6 Insufficient Credential Hygiene, F3, SEC-8.

Runs in both modes. Never open the files listed under **Never** in `SKILL.md`. You may test *whether* they exist, are ignored and are tracked (`git check-ignore -v`, `git ls-files`), never what they contain.

## Scanner

Run gitleaks over history and over the working tree, with redaction; keep only rule ID, file, line and commit in your notes:

```bash
GL=$(bash <skill-dir>/scripts/tool.sh gitleaks)
"$GL" git --redact --no-banner --report-format json --report-path <work>/gitleaks-git.json <repo>
"$GL" dir --redact --no-banner --report-format json --report-path <work>/gitleaks-dir.json <repo>
```

`gitleaks dir` also sees gitignored local files: report those as "present on the workstation" (Low unless the folder is synced or shared), not as committed. A match in git history counts as exposed even if a later commit removed it: the fix is to rotate the secret (seal a new value, change it at its source), not to delete or rewrite history.

## What to check

- **Ignore coverage:** `.env*` (except a committed `.env.example` without values), `*.key`, `*.pem`, `credentials*.json`, local config files the README names as secret. Each must be gitignored *and* untracked. `.dockerignore` must exclude them too, or they end up in the image (see `dockerfile.md`).
- **Secrets in code and config:** hard-coded API keys, passwords, connection strings with credentials, private keys, in source, tests, fixtures, CI files, Helm values, `docker-compose` files. Test credentials for local services are Info only if they never reach a deployed environment.
- **Secret delivery (F3):** secrets reach the app only as Kubernetes Secrets created from namespace-scoped SealedSecrets in the tenant repo, referenced by name (`existingSecret`, `secretKeyRef`, `envFrom`). A plain `Secret` manifest, or a value in a values file, `helm.parameters` or a ConfigMap, is a finding (`gitops` mode details: `checks/gitops/values-secrets.md`).
- **Runbooks and docs (SEC-8):** instructions that put secret values into shell history, command-line arguments, chat, tickets or CI logs. The sealing command the platform documents reads the value silently from the terminal; anything else is a finding.
- **Generated secrets:** keys or session secrets generated at build or start without persistence (every restart logs users out) or with a weak generator.

For each exposed secret, the finding says what it grants (read or write, which system) and the fix: rotate first, then remove it from the tree and add the ignore rule.
