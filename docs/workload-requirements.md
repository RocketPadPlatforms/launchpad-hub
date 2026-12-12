# Workload requirements

Every pod in your namespaces has to meet the rules below, or it is refused. For a Deployment, StatefulSet, DaemonSet, Job or CronJob the sync itself succeeds: the controller cannot create the pods, the app stays `Progressing` or turns `Degraded`, and the reason is in the `FailedCreate` event of the ReplicaSet, StatefulSet, DaemonSet or Job. Any other object that breaks a rule fails the sync with the reason in its message, for example a bare `Pod` that breaks a pod rule, a ReadWriteMany PersistentVolumeClaim, a `LoadBalancer` Service, a ServiceAccount token Secret or an HTTPRoute with a regex match. See [Troubleshooting](troubleshooting.md). Examples use the tenant `acme`.

## Security context

Your namespaces enforce the Pod Security profile `restricted`. You cannot change the profile or its labels. In short, a pod must:

- not be privileged and not use the host's network, PID or IPC namespaces, host ports or `hostPath` volumes;
- set `allowPrivilegeEscalation: false` on every container;
- drop all capabilities (`capabilities.drop: [ALL]`); only `NET_BIND_SERVICE` may be added back;
- set a seccomp profile (`RuntimeDefault` is the usual choice);
- use only the volume types that `restricted` allows, such as `configMap`, `secret`, `emptyDir`, `persistentVolumeClaim`, `projected` and `downwardAPI`.

The full list is in the [Kubernetes documentation](https://kubernetes.io/docs/concepts/security/pod-security-standards/#restricted).

A complete example, with the Resources from the [next section](#resources):

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  namespace: acme-web
spec:
  replicas: 2
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      securityContext:
        runAsNonRoot: true
        runAsUser: 101
        runAsGroup: 101
        fsGroup: 101
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: web
          image: nginxinc/nginx-unprivileged:1.27-alpine
          ports:
            - containerPort: 8080
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: [ALL]
          resources:
            requests:
              cpu: 100m
              memory: 256Mi
            limits:
              cpu: 500m
              memory: 256Mi
```

### User namespaces

Your pods run in user namespaces: the platform sets `hostUsers: false` on every pod you create, and a different value is overwritten. A user namespace has 65536 IDs, so:

- `runAsUser`, `runAsGroup`, `fsGroup` and every entry of `supplementalGroups` must be at most 65535, in the pod and in each container. A pod above that is refused with "User and group IDs in tenant pods must be at most 65535".
- Volumes that cannot be mapped into a user namespace are not available: no `ReadWriteMany` and no block volumes (`volumeMode: Block`). A claim with one of these, or with `spec.volumeName`, is refused. See [Storage](storage.md#storage-classes).

### Root and non-root images

Root (user ID 0) inside a container works: it is an unprivileged ID outside the container, and Pod Security does not insist on `runAsNonRoot` for pods in a user namespace. Still, use images that run as a non-root user and set `runAsNonRoot: true`, as in the example. Such images are the safer default. If an image insists on a port below 1024, either configure a higher port or add back only `NET_BIND_SERVICE`.

## Resources

Set CPU and memory for every container. A container that sets nothing gets these defaults:

| | Request | Limit |
|---|---|---|
| CPU | `100m` | `500m` |
| Memory | `512Mi` | `512Mi` |
| Ephemeral storage | `100Mi` | `1Gi` |

Ephemeral storage is a container's writable layer, `emptyDir` volumes and logs.

Rules that follow from this:

- **The memory request must equal the memory limit.** A container with different values is refused, with a message that may read like "memory max limit to request ratio per Container is 1, but provided ratio is ...". Set both to the same value.
- **Your quota counts limits, not requests**, for CPU and memory. The CPU budget of 4 CPUs together with the default CPU limit of `500m` is room for about 8 containers that set no CPU limit of their own. Every pod that exists at the same time counts: replicas, the extra pods of a rolling update while the old ones are still running, init containers and Jobs. Set explicit, smaller limits where an app needs less, and watch for rolling updates that need room for a second set of pods.
- The values for the whole tenant, and how to see how much you have used, are on the [limits page](limits.md#checking-usage).

### Other per-pod limits

- **No GPUs or other hardware accelerators are available.** A pod that requests one, for example `nvidia.com/gpu`, cannot be scheduled and stays `Pending`.
- At most 32768 processes and threads (PIDs) per pod.
- Egress from a pod is limited to 200 Mbit/s. The platform sets this on every pod, and a different value is overwritten.
- Pods run with the priority class `tenant`, which is the only one allowed and the default. It ranks below the platform's own pods and never evicts other pods. When a node is down and capacity is short, some of your pods can stay `Pending` until the node is back. Run more than one replica of anything that must stay up, and see [Availability and maintenance](support.md#availability-and-maintenance).

## Kinds you can create

You deploy through Argo CD, and only these kinds are accepted in your namespaces `acme-*`:

| Kind | Notes |
|---|---|
| `Namespace` | The name must start with `acme-`. You cannot delete a namespace yourself; see [Requests](support.md#requests). |
| `Deployment`, `StatefulSet`, `DaemonSet`, `ReplicaSet`, `ReplicationController`, `Pod` | Subject to the rules above. |
| `Job`, `CronJob` | Count against your quota, finished Jobs included. |
| `Service` | Type `ClusterIP` only: no `LoadBalancer`, `NodePort` or `ExternalName`, and no external IPs. |
| `HTTPRoute` | The only way to publish an app; see [Exposing apps](exposing-apps.md). |
| `ConfigMap`, `ServiceAccount` | |
| `Secret` | Accepted, but never commit plain values to Git: create it from a `SealedSecret` (see [Secrets](secrets.md)). ServiceAccount token Secrets are refused. |
| `SealedSecret` | Creates the `Secret`. A SealedSecret with cluster-wide scope is refused; see [Secrets](secrets.md). |
| `PersistentVolumeClaim` | `longhorn-replicated`, `longhorn-single` or `longhorn-local`, without `ReadWriteMany`, block mode or `spec.volumeName`. |
| `HorizontalPodAutoscaler` | |
| `PodDisruptionBudget` | Must allow at least one pod to be unavailable: no `maxUnavailable: 0` or `minAvailable: 100%`. |
| `Role`, `RoleBinding` | A binding can only grant what your own deployment role holds. |
| `Lease` | Accepted, but your pods cannot use it themselves: they cannot reach the Kubernetes API, see [Network access from your pods](operations.md#network-access-from-your-pods). |
| CloudNativePG: `Cluster`, `Backup`, `ScheduledBackup`, `Pooler`, `Database`, `DatabaseRole`, `ImageCatalog`, `Publication`, `Subscription` | See [Databases](databases.md). |
| Barman Cloud: `ObjectStore` | Backup target for CloudNativePG. |

Everything else is refused, in particular `Ingress`, `NetworkPolicy`, `ResourceQuota`, `LimitRange`, `Gateway`, `ListenerSet`, `Endpoints`, certificates and cluster-wide kinds. [Deploying apps](deploying-apps.md#helm-charts) lists the Helm chart defaults that run into these rules and what to do about each.
