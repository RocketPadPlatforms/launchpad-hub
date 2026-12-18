# Troubleshooting

Find your message or symptom, then follow the link for the full rule. Messages are quoted as the platform words them. A message marked "may read like" has not been seen on the live platform and comes from the rule or from Kubernetes and Argo CD in general, so the exact text can differ. Examples use the tenant `acme`.

Where to look first:

- **A sync fails.** Open the Application in Argo CD. The failed resource and its message are shown in the sync result. Pages: [Deploying apps](deploying-apps.md), [Workload requirements](workload-requirements.md).
- **The sync succeeds but pods are missing, `Pending` or crashing.** Open the Events of the resource. The cause for missing pods is the `FailedCreate` event on the newest ReplicaSet of a Deployment (on the StatefulSet, DaemonSet or Job for those). See [Reading events](observing-and-debugging.md#reading-events).

## Syncing and Argo CD

| Message or symptom | Cause | Fix |
|---|---|---|
| The first sync of a new namespace fails with a message that may read like `... is forbidden: ... cannot create resource ...` | The platform grants you your rights in a new namespace a moment after it exists. | Sync again. With `retry` in the Application the first sync repeats by itself. See [Application YAML](deploying-apps.md#application-yaml). |
| You changed the Application file in Git (chart revision, Helm parameter, path), but nothing changes | Argo CD does not read the Application itself from Git. | Apply it again with `argocd app create -f <file> --upsert`, or change the field with `argocd app set`, or let a root Application sync it ([App of apps](deploying-apps.md#app-of-apps)). See [Changing an Application](deploying-apps.md#changing-an-application). |
| A push is not deployed right away | Argo CD checks the repositories on a schedule and there are no webhooks. | Wait a few minutes, or press "Sync". See [Deploying apps: Limits](deploying-apps.md#limits). |
| An object fails with a message that may read like `resource networking.k8s.io:NetworkPolicy is not permitted in project acme` | The kind is not allowed in your namespaces: for example `NetworkPolicy`, `Ingress`, `ResourceQuota`, `LimitRange`, `Gateway`, certificates, custom resource definitions. | Remove it from your manifests, or turn it off in the Helm values. See [Helm charts](deploying-apps.md#helm-charts) and [Kinds you can create](workload-requirements.md#kinds-you-can-create). |
| A chart fails on `ServiceMonitor`, `PodMonitor` or `PrometheusRule` | These kinds are refused: there is no metrics collection for your apps. | Turn them off in the values. See [Helm charts](deploying-apps.md#helm-charts). |
| A chart fails on `ClusterRole`, `ClusterRoleBinding` or custom resource definitions | You can create no cluster-wide objects apart from your namespaces. | Turn them off, or use a `Role` and `RoleBinding` of your own. See [Helm charts](deploying-apps.md#helm-charts). |
| A `RoleBinding` to `view`, `edit` or `admin` fails with a message that may read like `... is forbidden: ... attempting to grant RBAC permissions not currently held` | A binding can only grant what your own deployment role holds. Roles that need exec or writes to Endpoints fail the same way. | Bind a `Role` of your own with just the rules the app needs. See [Helm charts](deploying-apps.md#helm-charts). |
| A `Service` of type `LoadBalancer`, `NodePort` or `ExternalName`, or one with external IPs, is refused | Only `ClusterIP` Services are allowed. | Use `ClusterIP` and an `HTTPRoute`. See [Kinds you can create](workload-requirements.md#kinds-you-can-create). |
| `priorityClassName` of a chart is refused | Only the class `tenant` is allowed, and it is the default. | Remove the value. See [Helm charts](deploying-apps.md#helm-charts). |
| `PodDisruptionBudgets in tenant namespaces must allow at least one disruption: maxUnavailable 0/0% or minAvailable 100% blocks node drains.` | A budget that allows no disruption would block maintenance. | Allow at least one pod to be unavailable. See [Helm charts](deploying-apps.md#helm-charts). |
| `application destination ... is not permitted in project 'acme'` (may read like) | The destination namespace does not start with `acme-`, or the destination is not this cluster. | Use `https://kubernetes.default.svc` and a namespace `acme-<something>`. See [Creating Applications](deploying-apps.md#creating-applications). |
| `application repo ... is not permitted in project 'acme'` (may read like), or a chart cannot be fetched | The repository is not listed for your tenant, or its URL differs from the listed one (`.git` suffix, trailing slash). `oci://` chart sources are not possible at all. | Use the listed URL exactly, or ask for the repository. See [Which repositories](deploying-apps.md#which-repositories). |
| A private repository fails to load after the operators confirmed it | The URL or the name that was sealed differs from the one registered. | Seal again with the exact URL and resend. See [Private repositories](secrets.md#private-repositories). |
| An ApplicationSet is not accepted | ApplicationSets cannot be used. | Create the Applications through a root Application. See [Deploying apps: App of apps](deploying-apps.md#app-of-apps). |
| A root Application fails to sync one of its Application files ("forbidden", or denied by `tenant-applications`) | The Application is in another namespace than `tenants-acme`, names another project than `acme`, or sets `operation` or `status`. | Set `metadata.namespace: tenants-acme` and `spec.project: acme`, and remove `operation` and `status`. See [Deploying apps: App of apps](deploying-apps.md#app-of-apps). |
| Creating an Application fails with a message that may read like `exceeded quota: ... count/applications.argoproj.io` | At most 20 Applications per tenant. | Delete one you no longer use, or ask for more. See [Deploying apps: Limits](deploying-apps.md#limits). |
| Opening a resource in Argo CD shows `Resource not found in cluster: <name>`, and its logs do not load | A known issue on the platform side; the resource exists. | Read logs, events and the state of the resource through the MCP assistant. See [Known issue](observing-and-debugging.md#known-issue-resource-not-found-in-cluster). |

## Pods that are not created or do not start

| Message or symptom | Cause | Fix |
|---|---|---|
| `FailedCreate` with a message that may read like `exceeded quota: ..., requested: limits.cpu=500m, used: limits.cpu=4, limited: limits.cpu=4`. After a scale-up or a rolling update some pods are missing | Quota counts limits of all pods that exist at the same time. A container without limits counts with the default `500m` CPU, so the CPU quota of 4 holds about 8 of them, and a rolling update needs room for a second set. | Set smaller limits where the app needs less, lower the replicas, or ask for a higher quota. See [Resources](workload-requirements.md#resources), [Container defaults](limits.md#container-defaults) and [Checking usage](limits.md#checking-usage). |
| `FailedCreate` with a message that may read like `memory max limit to request ratio per Container is 1, but provided ratio is ...` | The memory request must equal the memory limit. | Set both to the same value. See [Resources](workload-requirements.md#resources). |
| `FailedCreate` with a message that may read like `violates PodSecurity "restricted:latest": allowPrivilegeEscalation != false ...` | Your namespaces enforce the Pod Security profile `restricted`. | Add the missing `securityContext` settings listed in the message. See [Security context](workload-requirements.md#security-context). |
| The container starts and exits, with an error such as `permission denied` when it binds port 80 or writes a file | The image expects to run as root or to use a port below 1024. | Use an image for non-root users, configure a higher port, or add back only `NET_BIND_SERVICE`. See [Root and non-root images](workload-requirements.md#root-and-non-root-images). |
| `User and group IDs in tenant pods must be at most 65535: user namespaces map 65536 IDs.` | `runAsUser`, `runAsGroup`, `fsGroup` or a `supplementalGroups` entry is above 65535. | Use IDs up to 65535. See [User namespaces](workload-requirements.md#user-namespaces). |
| `FailedCreate` for a Job, or a Job missing, while many finished Jobs exist (may read like `exceeded quota: ... count/jobs.batch`) | Finished Jobs count against the quota until they are deleted. | Set `ttlSecondsAfterFinished` and the history limits on the CronJob. See [Jobs and CronJobs](operations.md#jobs-and-cronjobs). |
| A pod stays `Pending` | Capacity is short while a server is down, a `longhorn-local` volume is tied to an unavailable server, or the pod asks for something the platform does not have, such as a GPU (`nvidia.com/gpu`). No GPUs are available. | Read the event of the pod. Run more than one replica of anything that must stay up. See [Reading events](observing-and-debugging.md#reading-events) and [Other per-pod limits](workload-requirements.md#other-per-pod-limits). |
| `ImagePullBackOff` or `ErrImagePull` | The image name or tag is wrong, or the registry needs credentials. | Check the name and tag. For a private registry create a pull secret. See [Private images](secrets.md#private-images). |
| `CrashLoopBackOff` | The app exits again and again. | Read the logs of the container before it exits. See [Reading events](observing-and-debugging.md#reading-events). |
| The app logs timeouts to the Kubernetes API, or leader election fails | Pods cannot reach the Kubernetes API. | Turn leader election off (run one replica), or use an app that does not need the API. See [Network access from your pods](operations.md#network-access-from-your-pods). |
| Connections to port 25, 23, 53 or 853 time out; a connection to a private address fails | The platform blocks these ports and the private address ranges. | Send mail through port 587 or 465, and use the cluster's name service. See [Network access from your pods](operations.md#network-access-from-your-pods). |

## Storage and databases

| Message or symptom | Cause | Fix |
|---|---|---|
| A claim is refused with a message that may read like `exceeded quota: ... longhorn-replicated.storageclass.storage.k8s.io/requests.storage` | `longhorn-replicated` is capped at half of your storage quota, and it is the class of a claim without `storageClassName`. | Use a smaller size, or `longhorn-single` or `longhorn-local` for apps that replicate themselves, or ask for more storage. See [Storage classes](storage.md#storage-classes) and [Quota](limits.md#quota). |
| `Tenant claims must use StorageClass longhorn-replicated, longhorn-single or longhorn-local, without ReadWriteMany, volumeMode Block or spec.volumeName (user namespaces cannot map shared or block volumes).` | The claim asks for another class, shared access, block mode or a fixed volume. | Use `ReadWriteOnce`, `Filesystem` mode and one of the three classes. See [Storage classes](storage.md#storage-classes). |
| You cannot connect to the database from your computer | A database is reachable only from pods of your own tenant. | Connect from an app or a Job in your namespace. See [Connecting from your app](databases.md#connecting-from-your-app). |
| A namespace that held a database takes up to about 15 minutes to disappear after deletion | The database pods have a long grace period. | Set `stopDelay: 60` and `smartShutdownTimeout: 30` on the Cluster. See [Deleting a database](databases.md#deleting-a-database). |
| After deleting an Application the namespace and the volumes of a StatefulSet are still there | Deleting an Application keeps its namespaces, and StatefulSet volumes stay until the namespace is deleted. | Ask support to delete an emptied namespace. See [Deleting apps](operations.md#deleting-apps). |

## Secrets

| Message or symptom | Cause | Fix |
|---|---|---|
| The `SealedSecret` has the condition `no key could decrypt secret`, and no Secret appears | The name or namespace differs from what was sealed, or the value was sealed with another certificate. A value sealed for one name and namespace works only there (strict scope). | Seal again with the exact name and namespace of the `SealedSecret`. See [If the Secret does not appear](secrets.md#if-the-secret-does-not-appear). |
| `Cluster-wide SealedSecrets are not allowed in tenant namespaces: they unseal in any namespace. Seal for this namespace and name (kubeseal's default strict scope).` | The `SealedSecret` has the cluster-wide scope annotation. | Seal again with the default strict scope and no scope annotation. See [Sealing a value](secrets.md#sealing-a-value). |
| `ServiceAccount token Secrets are not allowed in tenant namespaces: their tokens never expire. Pods get short-lived tokens automatically.` | The Secret has the type `kubernetes.io/service-account-token`. A `SealedSecret` that would create one is accepted but yields no Secret. | Remove it. Pods get short-lived tokens on their own. See [Kinds you can create](workload-requirements.md#kinds-you-can-create). |

## Exposing apps

| Message or symptom | Cause | Fix |
|---|---|---|
| `RegularExpression matches are not allowed on tenant HTTPRoutes: a regex the gateway rejects blocks route updates for every tenant. Use PathPrefix or Exact.` | A path, header or query match of type `RegularExpression`. | Use `PathPrefix` or `Exact`. See [Route rules](exposing-apps.md#route-rules). |
| `Tenant HTTPRoutes load the shared gateway: at most 16 rules, retry.attempts <= 3, request and backendRequest timeouts above 0s and at most 60s, no RequestMirror filters.` | The route breaks one of the listed limits. `0s` disables a timeout and is refused too. | Split the route, or set values within the limits. See [Route rules](exposing-apps.md#route-rules). |
| A route is refused or not served for its hostname | The host is not `<name>.<tenant>.<app-domain>` with exactly one label in front of `.<tenant>.`, or not a custom domain listed for you. | Use a single-label name, or ask for the custom domain. See [Publishing an app](exposing-apps.md#publishing-an-app). |
| A custom domain gets no certificate or does not answer | The DNS records are missing or not yet visible, a `CAA` record does not allow `letsencrypt.org`, or the host is not yet confirmed. An apex domain cannot be a `CNAME`. | Check the two records, `CAA` and the confirmation. See [Custom domains](exposing-apps.md#custom-domains). |
| Clients get `413` | Request bodies are limited to 1 MiB and are buffered, so streaming uploads do not work. | Send large files to object storage, not through your app. See [Gateway limits](exposing-apps.md#gateway-limits). |
| Clients get `429` | The request rate of all your names under `*.<tenant>.<app-domain>` together is over its budget. Each custom domain has its own budget. On Helium the default is 100 requests per second, burst 200. | Lower the rate, or ask for a different limit. See [Gateway limits](exposing-apps.md#gateway-limits). |
| Long-lived connections or streams end after 1 hour, or after 5 minutes without traffic | The gateway closes them. | Reconnect in the client, and send data or keep-alives on idle streams. See [Gateway limits](exposing-apps.md#gateway-limits). |
| The `Strict-Transport-Security` or `X-Content-Type-Options` header of your app is not what you set | The platform sets both on every response and replaces yours. | Nothing to change in your app. See [Gateway limits](exposing-apps.md#gateway-limits). |

## Access and debugging

| Message or symptom | Cause | Fix |
|---|---|---|
| You sign in but see nothing in Argo CD | Your user is not in your tenant's group yet. | Write to support. See [First login](getting-started.md#first-login) and [Requests](support.md#requests). |
| The invitation link does not work | It is valid for 12 hours. | Ask support for a new one. See [First login](getting-started.md#first-login). |
| The assistant says it may not list namespaces, or a request for all namespaces is refused | The assistant cannot list namespaces. | Name the namespace in your question, for example `acme-web`. Your Applications are in `tenants-acme`. See [Assistant through MCP](observing-and-debugging.md#assistant-through-mcp). |
| The sign-in to the MCP server is refused in OpenCode | The entry was written by `opencode mcp add`, without the `oauth` block. | Put the entry from the documentation in `opencode.json`. See [Assistant through MCP](observing-and-debugging.md#assistant-through-mcp). |
| You cannot open a shell, forward a port or see CPU and memory usage | These are not available. | Debug through logs and events. See [What you cannot do](observing-and-debugging.md#what-you-cannot-do). |
| The logs of a pod are gone | Logs are live only and go with the pod. | Ship log lines you need elsewhere, or reproduce while the pod exists. See [What you cannot do](observing-and-debugging.md#what-you-cannot-do). |

Not listed here? Write to support with the message, the Application and the namespace; see [Requests](support.md#requests).
