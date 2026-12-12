# Secrets

Never commit a password, token or key to Git in plain text. You encrypt each value with `kubeseal` on your own computer and commit the result as a `SealedSecret`. The platform decrypts it into a normal `Secret` in your namespace. Only the platform can decrypt it, so the encrypted file is safe in Git. Examples use the tenant `acme`.

## Sealing a value

1. Install `kubeseal` once (<https://github.com/bitnami-labs/sealed-secrets/releases>, or your package manager).
2. Encrypt each value in your own terminal, never in a chat. The sealing certificate is public and never changes. On Helium it is at `https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem` (see [clusters/helium.md](clusters/helium.md)); save a copy once with `curl -o helium.pem https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem` and use `--cert helium.pem` if that address is ever unreachable. Run this once per key, with the namespace and the Secret name the app will use:

   ```bash
   IFS= read -rs v && printf %s "$v" | kubeseal --raw --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem --namespace acme-web --name db-credentials; unset v
   ```

   The terminal shows nothing while you type: type or paste the value and press Enter. The output is one long line of ciphertext. Note which key it is for, and run the command again for the next key.

3. Commit a `SealedSecret` in your repository with the same name and namespace, one `encryptedData` entry per key, and no other annotations:

   ```yaml
   apiVersion: bitnami.com/v1alpha1
   kind: SealedSecret
   metadata: {name: db-credentials, namespace: acme-web}
   spec:
     encryptedData:
       username: AgBy3i4...
       password: AgCtr8s...
   ```

Use the Secret as usual in your app (`secretKeyRef`, `envFrom`, a mounted volume), by the name `db-credentials`.

Things to know:

- **Name and namespace are part of the encryption.** A value sealed for `acme-web/db-credentials` only decrypts there, under that name. Renaming the Secret or moving it to another namespace means sealing the values again. The same goes for a copy of the ciphertext under another name.
- **Cluster-wide `SealedSecret`s are refused.** A `SealedSecret` that would create a ServiceAccount token is accepted but yields no Secret. Pods get short-lived tokens automatically. See [Kinds you can create](workload-requirements.md#kinds-you-can-create).
- **To change a value**, seal the new one and replace its line; the Secret updates. Deleting the `SealedSecret` deletes the Secret.
- **A value that was ever committed in plain text is compromised.** Seal a new one and change the real secret.
- **Never paste a secret value into an AI chat**, not even to ask for the `SealedSecret`. An assistant only needs the ciphertext; run the command above yourself.
- You can read a `SealedSecret` and its status, but never the `Secret` it creates.

## If the Secret does not appear

Look at the status conditions of the `SealedSecret` in Argo CD, or ask the assistant to read them. "no key could decrypt secret" means the name or namespace differs from what was sealed, or the value was sealed with another certificate. Seal the value again with the exact name and namespace from the `SealedSecret`'s `metadata`.

If Argo CD refuses the `SealedSecret` itself, it has cluster-wide scope; see above. A `SealedSecret` that would create a ServiceAccount token is accepted but yields no Secret. [Troubleshooting](troubleshooting.md#secrets) lists the messages.

## Private images

To pull an image from a private registry, create a Secret of type `kubernetes.io/dockerconfigjson` with the key `.dockerconfigjson`, and name it in `imagePullSecrets`. Seal the whole JSON document as one value. For the registry `ghcr.io` and an access token that can read packages:

```bash
IFS= read -rs t && printf '{"auths":{"ghcr.io":{"username":"acme-bot","password":"%s"}}}' "$t" | kubeseal --raw --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem --namespace acme-web --name registry; unset t
```

The `SealedSecret` sets the type in `spec.template`:

```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata: {name: registry, namespace: acme-web}
spec:
  encryptedData:
    .dockerconfigjson: AgDk2p1...
  template:
    type: kubernetes.io/dockerconfigjson
```

Then reference it from the pod template of your Deployment:

```yaml
spec:
  template:
    spec:
      imagePullSecrets:
        - name: registry
```

The Secret must be in the same namespace as the pods that use it. An image that cannot be pulled shows as `ErrImagePull` or `ImagePullBackOff`; see [Troubleshooting](troubleshooting.md#pods-that-are-not-created-or-do-not-start).

## Other typed secrets

A `SealedSecret` creates an `Opaque` Secret unless `spec.template.type` says otherwise. The usual types and their keys:

| Type | Keys |
|---|---|
| `kubernetes.io/basic-auth` | `username`, `password` |
| `kubernetes.io/tls` | `tls.crt`, `tls.key` |

Seal each key under the name and namespace of the Secret, as in [Sealing a value](#sealing-a-value). A certificate or key file has several lines, so pass it on standard input instead of typing it:

```bash
kubeseal --raw --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem --namespace acme-web --name web-tls < tls.key
```

Delete the plain file afterwards, and do not commit it.

## Private repositories

Argo CD reads a private Git repository with a read-only token over HTTPS. The credential below is for Git repositories; for a private Helm chart repository, ask support. SSH keys are not supported. Create a token at your Git host that can only read this repository, then seal the username and the token for the namespace `argocd` under a name that the platform derives from the repository URL:

```text
repo-<tenant>-<hash>
```

where `<hash>` is the first 10 characters of the MD5 hash of the URL. The URL must be exactly the one registered for your tenant: the same `.git` suffix, no trailing slash. For `https://github.com/acme/web.git` the name is `repo-acme-4dbf7396bf`. The script below computes it, then seals the username and the token (on macOS use `md5 -q` instead of `md5sum`):

```bash
url='https://github.com/acme/web.git'
name=repo-acme-$(printf %s "$url" | md5sum | cut -c1-10)
cert=https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem
IFS= read -r u && printf %s "$u" | kubeseal --raw --cert "$cert" --namespace argocd --name "$name"
IFS= read -rs t && printf %s "$t" | kubeseal --raw --cert "$cert" --namespace argocd --name "$name"; unset t
```

Type the username and press Enter, then paste the token and press Enter (nothing is shown for the token). Each command prints one line of ciphertext.

Do not commit these lines. Email them to support together with the exact repository URL, as described in [Requests](support.md#requests). The platform operators add them to your tenant. A new repository and its credential can be requested in the same email: the credential is only accepted for a URL that is registered for your tenant. If the repository still fails after the operators confirm they added the lines, the URL or the name usually differs from what was sealed: seal again and resend. To change the token, seal it again and send the new lines. A public repository needs no credential.
