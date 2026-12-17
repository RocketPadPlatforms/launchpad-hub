# Deploying apps

You deploy by creating Argo CD Applications in your project. This page covers how to create and change them, where they can read from, and what to check in a Helm chart before you use it. Examples use the tenant `acme`.

## Repository layout

Keep everything you deploy in one tenant repository, with one folder per app. The public example repository [rpp-tenant](https://github.com/RocketPadPlatforms/rpp-tenant) uses this layout:

```text
apps/<app>/application.yaml   the Argo CD Application, created by hand
apps/<app>/values.yaml        values for the app's Helm chart
apps/<app>/manifests/         optional plain manifests, for example SealedSecrets
opencode.json                 optional: the MCP server for OpenCode
```

- Each app gets its own namespace `acme-<app>` and its own Application in `tenants-acme`.
- The chart stays in the app's own repository. The Application takes the chart from there, and the values and manifests from the tenant repository ([Several sources](#several-sources)).
- `application.yaml` is not synced from Git unless you use a root Application ([App of apps](#app-of-apps)): you create or update the Application from it by hand ([Changing an Application](#changing-an-application)). Changes to `values.yaml` and `manifests/` sync on their own once merged.
- A `manifests/` folder needs its own source in the Application.
- `opencode.json` (OpenCode) and `.mcp.json` (Claude Code) connect your AI assistant to the MCP server for everyone who works in the repository; see [Assistant through MCP](observing-and-debugging.md#assistant-through-mcp).

## Creating Applications

Your Applications live in the namespace `tenants-acme` and are named `tenants-acme/<name>`. Each one belongs to the project `acme`, and deploys into a namespace that starts with `acme-`.

### In the web UI

1. Open the Argo CD address for your cluster (on Helium: `https://argocd.helium.k8s.rpp.gmbh`) and sign in with "Customer login".
2. Choose "New App". Set "Project Name" to `acme` and "Application Namespace" to `tenants-acme`.
3. Fill in the repository, revision and path, set the cluster URL to `https://kubernetes.default.svc` and the namespace to `acme-<something>`.
4. Create it. "Edit as YAML" in the same dialog takes an Application like the one below.

### With the CLI

```bash
argocd login argocd.helium.k8s.rpp.gmbh --sso --grpc-web  # Helium address
argocd app create tenants-acme/web --project acme \
  --repo https://github.com/acme/acme-tenant.git --revision main --path apps/web/manifests \
  --dest-server https://kubernetes.default.svc --dest-namespace acme-web \
  --sync-policy automated --auto-prune --self-heal \
  --sync-option CreateNamespace=true \
  --sync-retry-limit 5 --sync-retry-backoff-duration 10s --sync-retry-backoff-max-duration 3m
```

Or from a file, which is easier to keep in Git: `argocd app create -f apps/web/application.yaml`.

### Application YAML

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

- `automated` syncs on every change in Git. `prune` deletes what you removed from Git, `selfHeal` undoes manual changes.
- `CreateNamespace=true` creates the namespace of the destination.
- `retry` matters on the first sync: it can be refused ("forbidden") for a moment until the platform has set up the new namespace. Syncing again, or the retry, completes it.

## Changing an Application

Argo CD keeps an Application as you created it, not as the file in your repository. A change to the Application's own spec, such as a chart revision, a Helm parameter or the path, takes effect only when you apply it again:

```bash
argocd app create -f apps/web/application.yaml --upsert
```

or for a single field:

```bash
argocd app set tenants-acme/web --revision main
```

The manifests, values files and charts that the Application reads from Git sync on their own.

## App of apps

To keep your Applications themselves in Git, create one root Application by hand that deploys a folder of Application files into `tenants-acme`. From then on, adding, changing or removing an Application file in that folder takes effect on its own, without `argocd app create`.

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: root
  namespace: tenants-acme
spec:
  project: acme
  source:
    repoURL: https://github.com/acme/acme-tenant.git
    targetRevision: main
    path: apps
    directory: {recurse: true, include: '*/application.yaml'}
  destination:
    server: https://kubernetes.default.svc
    namespace: tenants-acme
  syncPolicy:
    automated: {prune: true, selfHeal: true}
```

- The root Application and every Application it creates must be in the namespace `tenants-acme` and the project `acme`; the same rules for repositories and namespaces apply as for Applications you create by hand. An Application file that breaks this fails the root's sync.
- Application files may not contain `operation` or `status`: start syncs with `automated` or through Argo CD.
- The root Application can only create Applications in `tenants-acme`, no other objects there. ApplicationSets and AppProjects are refused.
- Applications created this way count towards the limit of 20 ([Limits](#limits)), including the root.
- Deleting the root Application, or removing an Application file while `prune` is on, deletes those Applications. An Application with the finalizer `resources-finalizer.argocd.argoproj.io` then also deletes everything it deployed, including volumes and their data. Leave the finalizer out of the Application files if that must not happen.

## Sources

An Application reads from Git (or a Helm chart repository) and can use any of:

- **Plain YAML** in a directory (`path`). Argo CD reads one level; set `directory: {recurse: true}` in the source for subdirectories.
- **Helm**, from a chart in a repository, with values from the same or another repository.
- **Kustomize**, a directory with a `kustomization.yaml`.
- **Jsonnet**, a directory of Jsonnet files.

### Several sources

Use `sources` instead of `source` to take a chart from one repository and its values from another. This is the layout of [rpp-tenant](https://github.com/RocketPadPlatforms/rpp-tenant):

```yaml
spec:
  sources:
    - repoURL: https://github.com/acme/web.git
      targetRevision: 2e918a0d6446c5782a4af0c4226d5b2069ac8e6b
      path: chart
      helm:
        releaseName: web
        valueFiles: [$values/apps/web/values.yaml]
    - repoURL: https://github.com/acme/acme-tenant.git
      targetRevision: main
      ref: values
```

Pinning `targetRevision` to a commit makes a release an explicit change of the Application ([Changing an Application](#changing-an-application)).

### Which repositories

- Only repositories listed for your tenant can be used, and the URL must be the listed one exactly (same `.git` suffix, no trailing slash). Every source of a multi-source Application counts. To add one, see [Requests](support.md#requests).
- Helm chart repositories over `https://` work like Git repositories: they are usable when they are listed for your tenant.
- OCI registries (`oci://`) as chart sources are not possible.

## Limits

- At most 20 Applications per tenant. To get more, see [Requests](support.md#requests).
- No ApplicationSets. Applications from Git work through one root Application ([App of apps](#app-of-apps)).
- Argo CD checks your repositories on a schedule, and there are no webhooks. A push is picked up within a few minutes; "Sync" in the UI or `argocd app sync tenants-acme/<name>` starts it at once.

## Helm charts

Many charts ship with defaults that the platform refuses, and one refused object fails the whole sync. Before you use a chart, render it (`helm template`) and check the kinds against this list. Most items are a value to switch off.

| In the chart | What happens | What to do |
|---|---|---|
| `NetworkPolicy` | Refused. The platform sets the network rules of your namespaces. | Turn it off in the values. |
| `ServiceMonitor`, `PodMonitor`, `PrometheusRule` | Refused. There is no metrics collection for your apps today. | Turn it off in the values. |
| `Ingress` | Refused. | Publish with an `HTTPRoute` instead; see [Exposing apps](exposing-apps.md). |
| Custom resource definitions (CRDs) | Refused: you can create no cluster-wide objects, apart from your namespaces. A chart that brings CRDs cannot be used as it is. | Disable or remove the CRDs in the chart, or use a chart without them. |
| `ClusterRole`, `ClusterRoleBinding` | Refused for the same reason. | Turn it off, or use a namespaced `Role` and `RoleBinding`. |
| `priorityClassName` | Only the class `tenant` is allowed, and it is the default. | Remove the value. |
| Services of type `LoadBalancer`, `NodePort` or `ExternalName`, or external IPs | Refused. | Use `ClusterIP` and an `HTTPRoute`. |
| `RoleBinding` to the built-in `view`, `edit` or `admin` role | Does not sync: a binding can only grant what your own deployment role holds. | Bind a `Role` of your own with just the rules the app needs. A role that needs exec or writes to Endpoints does not sync either. |
| `PodDisruptionBudget` with `maxUnavailable: 0` or `minAvailable: 100%` | Refused: it would block node maintenance. | Allow at least one pod to be unavailable. |
| Resources and `securityContext` | Pods that do not meet the Pod Security profile `restricted` are refused, and the memory request must equal the memory limit. | See [Workload requirements](workload-requirements.md#security-context). |
