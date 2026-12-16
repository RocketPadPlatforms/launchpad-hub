# Check: secrets in values and manifests

IDs: A04 Cryptographic Failures, A02 Security Misconfiguration, CICD-SEC-6 Insufficient Credential Hygiene, F3, SEC-8.

Secrets in values end up in Argo CD's stored Application, in its UI and in the rendered manifests that every project member can read. Use `git grep -n` over tracked files only; report path, line and key name, never the value.

## What to check

- **No plain `Secret`:** no `kind: Secret` in the repo (`git grep -nE "^[[:space:]]*kind:[[:space:]]*[\"']?Secret[\"']?[[:space:]]*(#.*)?\$"`, which also matches quoted values, trailing comments and CRLF line ends). Every Secret is a `SealedSecret` (`sealed-secrets.md`). A plain Secret is a finding, High if its data is a real credential: the value is exposed in Git history and must be rotated.
- **No secret values in values files:** keys named like `password`, `token`, `secret`, `apiKey`, `key`, `credentials`, `dsn`, `connectionString`, `url` with userinfo (`://user:pass@`), or base64 blobs, in `apps/*/values.yaml` and every values file an Application uses. The chart must take a Secret name (`existingSecret`) instead. Check the gitleaks results from `checks/app/secrets.md` for these files.
- **No secret values in `helm.parameters`, `helm.values` or `helm.valuesObject`** of an Application: same rule. These are stored in the Application object itself.
- **No secrets in ConfigMaps or plain manifests** under `apps/*/manifests/`.
- **Generated secrets:** no chart value that makes the chart generate a password at render time (`randAlphaNum`, `genPrivateKey`): it changes on every render, and Argo CD keeps re-syncing it (PLT-8).
- **Rotation:** for every hit, the finding says what the value grants and that the fix is to change the secret at its source and seal the new value, not only to remove it from Git.
