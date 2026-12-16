# Check: SealedSecrets

IDs: A04 Cryptographic Failures, CICD-SEC-6 Insufficient Credential Hygiene, F3, SEC-8.

Read every `SealedSecret` in the tenant repo (`git grep -n 'kind: SealedSecret'`). Read only `metadata`, the key names under `spec.encryptedData` and `spec.template`; never copy ciphertext into notes or the report (it is safe to commit, but adds nothing as evidence).

## What to check

- **Scope:** strict (no scope annotation) or namespace-wide (`sealedsecrets.bitnami.com/namespace-wide: "true"`), never cluster-wide. `sealedsecrets.bitnami.com/cluster-wide: "true"` is refused by the platform: the object fails to sync (finding, Medium: the app runs without its secret, or with an old one). Namespace-wide lets anyone with write access to the namespace's manifests re-use the ciphertext under another name: Low unless the repo needs it, with the reason.
- **Name and namespace match the target:** with strict scope, a value decrypts only under the name and namespace it was sealed for. `metadata.namespace` must be the destination namespace of the Application that deploys the file (`<tenant>-<app>`), and `metadata.name` the Secret name the chart expects (`existingSecret`, `secretKeyRef`, `envFrom`, `imagePullSecrets` in the values). A mismatch means "no key could decrypt secret" at runtime: finding, Medium.
- **Keys match:** the keys under `encryptedData` are the keys the app reads (environment variable names, file names). A missing key is a crash at start.
- **Same ciphertext twice:** two SealedSecrets with identical ciphertext for different names or namespaces are a copy-paste that cannot decrypt (strict scope), or a value shared across environments (namespace-wide): finding.
- **Type and template:** pull secrets have `spec.template.type: kubernetes.io/dockerconfigjson` and the key `.dockerconfigjson`. No `spec.template` annotations beyond what the app needs.
- **Service account tokens:** a SealedSecret of type `kubernetes.io/service-account-token` yields no Secret on the platform: remove it (Info).
- **Rotation (SEC-8):** a value that was ever committed in plain text (see `checks/app/secrets.md` and `values-secrets.md`) is compromised even if it is sealed now: finding until the secret itself is changed. The fix is a new value sealed by the human with the command the `lp-deploy` skill gives.
- **Sealing instructions:** the repo's README or runbooks seal values in the human's own terminal, without the value on the command line or in shell history, and never through a chat.
