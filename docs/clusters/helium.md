# Helium cluster

Helium is the first Launchpad cluster. The values on this page are specific to it.
Rules and instructions that apply to all Launchpad clusters are on the main doc pages.

## Addresses

| What | Address | See |
|---|---|---|
| Argo CD | `https://argocd.helium.k8s.rpp.gmbh` | [Getting started](../getting-started.md) |
| Sign-in (IAM) | `https://iam.helium.k8s.rpp.gmbh` | [Getting started](../getting-started.md) |
| Account (login, password) | `https://accounts.helium.k8s.rpp.gmbh` | [Getting started](../getting-started.md) |
| MCP server | `https://mcp.helium.k8s.rpp.gmbh/mcp` | [Observing and debugging](../observing-and-debugging.md) |
| Sealing certificate | `https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem` | [Secrets](../secrets.md) |
| App domain | `helium.app.rpp.gmbh` → `<name>.<tenant>.helium.app.rpp.gmbh` | [Exposing apps](../exposing-apps.md) |
| Custom domain CNAME target | `gw.helium.app.rpp.gmbh` | [Custom domains](../exposing-apps.md#custom-domains) |

## Storage classes

| Class | Copies | Use it for | See |
|---|---|---|---|
| `longhorn-replicated` (default) | 2, on different servers | Any app that keeps its data only on this volume | [Storage classes](../storage.md#storage-classes) |
| `longhorn-local` | 1, local disk | Databases with their own replicas (CloudNativePG ≥ 2 instances) | [Storage classes](../storage.md#storage-classes) |
| `longhorn-single` | 1, follows the pod | Apps that replicate but should not be pinned to one server | [Storage classes](../storage.md#storage-classes) |

## Quota defaults

| What | Default |
|---|---|
| CPU limits | 4 |
| Memory limits | 8Gi |
| Pods | 50 |
| Storage (all classes) | 100Gi |
| of which `longhorn-replicated` | 50Gi |
| Ephemeral storage requests | 10Gi |
| Ephemeral storage limits | 20Gi |
| ConfigMaps | 200 |
| Secrets | 200 |
| Services | 50 |
| PersistentVolumeClaims | 30 |
| Jobs | 100 |
| CronJobs | 30 |
| CloudNativePG Clusters | 5 |
| HTTPRoutes | 30 |
| Argo CD Applications | 20 |

See [Limits](../limits.md) for the rules that follow from these values.

## Container defaults

| | Request | Limit |
|---|---|---|
| CPU | `100m` | `500m` |
| Memory | `512Mi` | `512Mi` |
| Ephemeral storage | `100Mi` | `1Gi` |

See [Limits](../limits.md#container-defaults).

## Rate limit

The default gateway rate limit is **100 requests per second** with a burst of **200**, shared across
all names under `*.<tenant>.helium.app.rpp.gmbh`. Each custom domain has its own separate budget.
To request a different limit, see [Requests](../support.md#requests).

See [Gateway limits](../exposing-apps.md#gateway-limits).
