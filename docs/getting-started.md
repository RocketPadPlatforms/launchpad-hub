# Getting started

This page takes you from the invitation email to an app that answers on the internet. Examples use the tenant `acme`; replace it with your tenant name.

## Concepts

- **Tenant.** You and your colleagues are one tenant, `acme`. A tenant is isolated from all others.
- **Argo CD project `acme`.** Argo CD is the only way to deploy. Your project allows deployments from the repositories listed for your tenant, into your namespaces only.
- **Namespace `tenants-acme`.** It holds your Argo CD Applications and nothing else. An Application is Argo CD's record of "deploy this path of this repository there".
- **Namespaces `acme-*`.** Your workloads run here, for example `acme-web`. Every namespace of your tenant starts with `acme-`.
- **Git is the only way in.** You have no direct access to the cluster. You describe your app in Git, create an Application once, and Argo CD applies what is in Git.

## First login

Addresses below are Helium's; see [clusters/helium.md](clusters/helium.md) for the full list.

1. You receive an invitation email from the platform to set your password. The link in it is valid for 12 hours. If it has expired, write to support (see [Contact](support.md#contact)) and ask for a new one.
2. Choose a password of at least 12 characters.
3. Open `https://argocd.helium.k8s.rpp.gmbh` and choose "Customer login" on the sign-in page at `https://iam.helium.k8s.rpp.gmbh` that Argo CD sends you to. You are then sent to the account page at `https://accounts.helium.k8s.rpp.gmbh` to enter your email address and password, and then back to Argo CD.
4. If you forget your password, use "Forgot password?" on the login page at `https://accounts.helium.k8s.rpp.gmbh`.

You should see the project `acme` in Argo CD. If you sign in but see nothing, write to support.

Your tenant name and your registered repositories come in the welcome email. You can also see them in Argo CD under Settings → Projects → `acme`.

## Your first app

This walkthrough deploys a small web server from plain manifests using Helium's addresses. It follows the layout of the public example repository [rpp-tenant](https://github.com/RocketPadPlatforms/rpp-tenant), which deploys a Helm chart the same way.

You need a Git repository that is listed for your tenant. If yours is not, or is private, see [Requests](support.md#requests). In the example it is `https://github.com/acme/acme-tenant.git`, and the layout is:

```text
apps/web/application.yaml   the Argo CD Application, created by hand
apps/web/manifests/         the manifests Argo CD applies
```

### 1. Add the manifests

`apps/web/manifests/web.yaml`:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
spec:
  selector:
    matchLabels: {app: web}
  template:
    metadata:
      labels: {app: web}
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        seccompProfile: {type: RuntimeDefault}
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          ports:
            - containerPort: 8080
          securityContext:
            allowPrivilegeEscalation: false
            capabilities: {drop: [ALL]}
---
apiVersion: v1
kind: Service
metadata:
  name: web
spec:
  selector: {app: web}
  ports:
    - port: 8080
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: web
spec:
  parentRefs:
    - {group: gateway.networking.k8s.io, kind: ListenerSet, name: acme, namespace: gateway}
  hostnames: [web.acme.helium.app.rpp.gmbh]
  rules:
    - backendRefs:
        - {name: web, port: 8080}
```

The `securityContext` settings are required: your namespaces enforce the Pod Security profile `restricted`. The HTTPRoute publishes the app on a name of the form `<name>.<tenant>.<app-domain>`; see [Exposing apps](exposing-apps.md) for the rules and your own domains.

### 2. Add the Application

`apps/web/application.yaml`:

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: web
  namespace: tenants-acme
spec:
  project: acme
  source:
    repoURL: https://github.com/acme/acme-tenant.git
    targetRevision: main
    path: apps/web/manifests
  destination:
    server: https://kubernetes.default.svc
    namespace: acme-web
  syncPolicy:
    automated: {prune: true, selfHeal: true}
    syncOptions: [CreateNamespace=true]
    retry: {limit: 5, backoff: {duration: 10s, factor: 2, maxDuration: 3m}}
```

The destination namespace must start with `acme-`. `CreateNamespace=true` creates it on the first sync, and `retry` repeats the first sync if it is refused for a moment while the platform prepares the new namespace.

Commit both files and push them to `main`.

### 3. Create the Application

Argo CD does not read the Application from Git; you create it once yourself. With the `argocd` CLI:

```bash
argocd login argocd.helium.k8s.rpp.gmbh --sso --grpc-web
argocd app create -f apps/web/application.yaml
```

You can also create it in the Argo CD web UI. Both ways are described in [Creating Applications](deploying-apps.md#creating-applications).

### 4. Check the result

In Argo CD, open the Application `tenants-acme/web`. It turns "Synced" and "Healthy" within a minute or two. Then open `https://web.acme.helium.app.rpp.gmbh`: the nginx welcome page answers over HTTPS.

From now on, a change to the manifests is deployed when you push it. A change to the Application itself is not: see [Changing an Application](deploying-apps.md#changing-an-application).

## Next

- [Deploying apps](deploying-apps.md): Applications, sources and Helm charts in detail.
