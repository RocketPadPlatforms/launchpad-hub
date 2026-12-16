# Check: Helm chart and Applications

Profile IDs: PLT-1 to PLT-9, RES, F5, F8, SA.

Run `lp-check` first (on `.` for an app repo, which renders `chart/`, and on `apps/*/application.yaml` for a tenant repo). Every FAIL is a `[blocker]`; WARN lines are `[suggestion]`s. Then review what `lp-check` cannot see.

- **PLT-1, PLT-2 Security context:** pod and container `securityContext` meet the Pod Security profile `restricted` (`allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `seccompProfile.type: RuntimeDefault`, `runAsNonRoot: true`), with UID, GID and `fsGroup` ≤ 65535. Pods that miss this are never created; the reason shows only in a `FailedCreate` event.
- **PLT-3, RES Resources:** every container (including init containers and Job containers) sets CPU and memory requests and a memory limit, with memory request = limit. Missing resources get a large default that eats the tenant's quota.
- **PLT-4 Kinds:** the chart creates only allowed kinds. `NetworkPolicy`, `ServiceMonitor`, `PodMonitor`, `PrometheusRule`, `Ingress`, CRDs, `ClusterRole`, `ClusterRoleBinding` and other cluster-scoped objects are disabled by default in `values.yaml` or removed. One refused object fails the whole sync.
- **PLT-5 Exposure:** Services are `ClusterIP`; the app is published through an `HTTPRoute` whose parent is the tenant's ListenerSet, with hostnames under the tenant's app domain or confirmed custom domains, no regex path matches, at most 16 rules, timeouts at most 60 s.
- **PLT-6 No Kubernetes API:** the app and the chart do not call the Kubernetes API (no client libraries, no `Role`s for the app's service account); `automountServiceAccountToken: false` (SA).
- **PLT-7 Disruption and priority:** a PodDisruptionBudget allows at least one pod to be unavailable (`maxUnavailable: 1`; never `maxUnavailable: 0` or `minAvailable: 100%`); no `priorityClassName` other than `tenant`.
- **PLT-8 Deterministic rendering:** no `lookup`, `randAlpha*`, `randAlphaNum`, `uuidv4`, `now`, `genCA`/`genPrivateKey`/`genSelfSignedCert` in templates: Argo CD renders the chart on every refresh, so random values cause a permanent diff and secrets that change on every sync. Checksum annotations over ConfigMaps are fine. No `templates/tests/` and no `NOTES.txt`: Argo CD never runs or shows them. No chart dependencies from OCI registries; no `.Capabilities` checks that differ between `helm template` and the cluster.
- **PLT-9 Applications by hand:** the chart contains no `Application` or `ApplicationSet`.
- **Secrets in the chart:** values take a Secret name (`existingSecret`), never a secret value; no `Secret` template that renders values from `values.yaml`.
- **F5 Pinning:** in Applications, the chart source's `targetRevision` is a full commit SHA or a tag, `image.tag` the matching commit hash; never a branch or `latest`.
- **F8 Scaling:** HPA `maxReplicas` sized to the quota, `minReplicas` ≥ 2 if the app must stay up; a RWO volume means one replica, `strategy: Recreate`, and no HPA.
