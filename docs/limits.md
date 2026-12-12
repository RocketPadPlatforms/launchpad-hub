# Limits

Your tenant has a quota that is shared by all of its namespaces `<tenant>-*`: what one namespace uses is not available to the others. You cannot change quotas yourself; see [Raising limits](#raising-limits). Examples use the tenant `acme`.

## Quota

The values below are Helium's defaults; see [clusters/helium.md](clusters/helium.md#quota-defaults) for the full table.

| What | Helium default |
|---|---|
| CPU limits, summed over all containers | 4 |
| Memory limits, summed over all containers | 8Gi |
| Pods | 50 |
| Storage requested by all PersistentVolumeClaims | 100Gi |
| of which on the StorageClass `longhorn-replicated` | 50Gi |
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
| Argo CD Applications (in `tenants-acme`) | 20 |

Notes:

- `longhorn-replicated` is the default StorageClass, so a claim without a class counts against its half of the storage. The cap is half of the storage quota, whatever the storage quota is. Apps that replicate their data themselves can use the other classes; see [Storage](storage.md#storage-classes).
- Jobs count until they are deleted, finished ones included. Set `ttlSecondsAfterFinished` on the `jobTemplate` of a CronJob, and `successfulJobsHistoryLimit` and `failedJobsHistoryLimit` on the CronJob, to keep the count down. For one-off Jobs that you keep in Git, see [Jobs and CronJobs](operations.md#jobs-and-cronjobs).
- CPU and memory are counted by limits, not requests. Use the numbers in [Container defaults](#container-defaults) to see what a container costs.
- Per pod, at most 32768 processes and threads, and egress of 200 Mbit/s. These are fixed.

A request that would exceed the quota is refused, and the pod or object is not created. For a Deployment the error shows up as a `FailedCreate` event on its ReplicaSet, which you can read in Argo CD or through the assistant below. See [Troubleshooting](troubleshooting.md#pods-that-are-not-created-or-do-not-start).

## Container defaults

Containers that set no resources get these values:

| | Request | Limit |
|---|---|---|
| CPU | `100m` | `500m` |
| Memory | `512Mi` | `512Mi` |
| Ephemeral storage | `100Mi` | `1Gi` |

The memory request must equal the memory limit.

On Helium, the CPU quota of 4 and the default limit of `500m` allow about 8 containers that set no CPU limit. Pods that exist at the same time all count, including the extra pods of a rolling update and Job pods. The memory quota of 8Gi allows about 16 containers at the default. [Workload requirements](workload-requirements.md#resources) explains the rules.

## Checking usage

You cannot run commands against the platform, but the assistant behind the MCP server can read your quota. Set it up as described on the [observing and debugging page](observing-and-debugging.md#assistant-through-mcp), then ask for example:

> Show the ResourceQuota in acme-web.

The answer lists, for each limit, what is used and what is allowed. Name the namespace: the assistant cannot list your namespaces. The Applications quota is in the namespace `tenants-acme`:

> Show the ResourceQuota in tenants-acme.

The assistant can also show the container defaults of a namespace: "Show the LimitRange in acme-web".

## Raising limits

Write to support with the limit, the value you need and a short reason; the template is under [Requests](support.md#requests). More Applications and a different rate limit have their own request there.
