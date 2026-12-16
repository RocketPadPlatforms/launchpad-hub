---
name: lp-database
description: "Use when adding, configuring or troubleshooting a PostgreSQL database on Launchpad via the web-stateful Helm starter: enabling the CNPG Cluster, sealing credentials and S3 backup keys, sizing the quota, choosing a storage class, or restoring. Requires a chart from the web-stateful starter; use lp-deploy to set up the chart first. Never use for apps not based on the web-stateful starter."
---

# lp-database

Adds and manages a CloudNativePG PostgreSQL database in a Launchpad app that uses the `web-stateful` Helm starter. The database is a CNPG `Cluster` controlled by the values in `chart/values.yaml`. Secrets are sealed in the tenant repo; the human runs every `kubeseal` command themselves. Examples use the tenant `acme` and the app `web`, namespace `acme-web`.

<!-- common-rules:begin -->
## Common rules

These rules apply to every `lp-*` skill and are never optional:

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.
<!-- common-rules:end -->

## Enabling PostgreSQL

In `chart/values.yaml`, set `postgres.enabled: true` and the required fields:

```yaml
postgres:
  enabled: true
  instances: 2            # 2 for HA (longhorn-local); 1 for dev (longhorn-replicated)
  storage:
    size: 10Gi
  existingSecret: web-db  # name of the basic-auth SealedSecret — required
  database: app
  owner: app              # must equal the username in the SealedSecret
```

`postgres.existingSecret` is required: without it the chart refuses to render. The name `web-db` becomes part of the encryption when you seal it; use it exactly.

The app Deployment automatically gets `PGHOST=<fullname>-db-rw`, `PGDATABASE`, `PGUSER` and `PGPASSWORD` from the chart when `postgres.existingSecret` is set.

## Sealing the credentials Secret

The database credentials live in a `SealedSecret` of type `kubernetes.io/basic-auth` with the keys `username` and `password`. The username must equal `postgres.owner`. Seal one key at a time (Helium certificate):

```bash
# Seal username:
IFS= read -rs v && printf %s "$v" | kubeseal --raw \
  --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem \
  --namespace acme-web --name web-db; unset v

# Seal password:
IFS= read -rs v && printf %s "$v" | kubeseal --raw \
  --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem \
  --namespace acme-web --name web-db; unset v
```

Commit the ciphertext in `apps/web/manifests/web-db.yaml`:

```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata: {name: web-db, namespace: acme-web}
spec:
  encryptedData:
    username: AgBy3i4...
    password: AgCtr8s...
  template:
    type: kubernetes.io/basic-auth
```

Name and namespace are part of the encryption. If either differs from what was sealed, the Secret will not appear; see "Secrets" in `troubleshooting.md` via the `lp-platform` skill.

## Enabling backups

Backups go to an S3 bucket you own. Enable them in `chart/values.yaml`:

```yaml
postgres:
  backup:
    enabled: true
    schedule: "0 0 3 * * *"   # six-field cron: seconds minutes hours day month weekday
    retention: 30d
    destinationPath: s3://your-bucket/web
    endpointURL: https://s3.example.org
    s3Secret: web-db-s3        # required when backup.enabled
```

Both `s3Secret` and `destinationPath` are required when `backup.enabled: true`; the chart fails to render without them.

### Sealing the S3 Secret

The S3 credentials go in a `SealedSecret` with the keys `ACCESS_KEY_ID` and `ACCESS_SECRET_KEY`, sealed for name `web-db-s3` in `acme-web`:

```bash
# Seal ACCESS_KEY_ID:
IFS= read -rs v && printf %s "$v" | kubeseal --raw \
  --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem \
  --namespace acme-web --name web-db-s3; unset v

# Seal ACCESS_SECRET_KEY:
IFS= read -rs v && printf %s "$v" | kubeseal --raw \
  --cert https://sealed-secrets.helium.k8s.rpp.gmbh/v1/cert.pem \
  --namespace acme-web --name web-db-s3; unset v
```

Commit `apps/web/manifests/web-db-s3.yaml`:

```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata: {name: web-db-s3, namespace: acme-web}
spec:
  encryptedData:
    ACCESS_KEY_ID: AgBk3q9...
    ACCESS_SECRET_KEY: AgAx7m2...
```

See "Backups" in `databases.md` via the `lp-platform` skill for the full ObjectStore and ScheduledBackup structure the chart creates.

## Quota math

Each CNPG instance uses **500m CPU + 1Gi memory** for PostgreSQL. When backup is on, each instance also runs a sidecar using **100m CPU + 512Mi memory**. The quota counts limits, and memory request must equal limit.

| Config | CPU limits | Memory limits |
|---|---|---|
| 2 instances, no backup | 1.0 CPU | 2Gi |
| 2 instances + backup | **1.2 CPU** | **3Gi** |
| 1 instance, no backup | 500m | 1Gi |
| 1 instance + backup | 600m | 1.5Gi |

These are in addition to the app pod and any other workloads in all `acme-*` namespaces — all share one quota. Check the remaining quota through the MCP server: "Show the ResourceQuota in acme-web." If the sum of `maxReplicas × limits` plus database sidecars exceeds the quota, write a support request before deploying; see "Requests" in `support.md` via the `lp-platform` skill.

## Storage class: `longhorn-local` vs `longhorn-replicated`

| Instances | Storage class | Why |
|---|---|---|
| 2 or more | `longhorn-local` | PostgreSQL keeps a copy on every instance; local disk has lower write overhead |
| 1 | `longhorn-replicated` | No second PostgreSQL copy; the volume needs its own replica |

The chart sets the storage class automatically based on `postgres.instances`. See "Storage" in `databases.md` via the `lp-platform` skill.

## Restoring

CloudNativePG restores into a **new** Cluster; you cannot restore into an existing one. Add a second Cluster with `bootstrap.recovery` in a new manifest. For app `web` with `existingSecret: web-db`:

- The ObjectStore's name (`barmanObjectName`) in the chart is `<fullname>-backup` (e.g. `web-backup` for app `web`).
- The original Cluster is named `<fullname>-db` (e.g. `web-db`), which is also the `serverName` it archived under.

Add `apps/web/manifests/db-restore.yaml`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata: {name: web-db-restored, namespace: acme-web}
spec:
  instances: 2
  stopDelay: 60
  smartShutdownTimeout: 30
  storage: {storageClass: longhorn-local, size: 10Gi}
  affinity: {podAntiAffinityType: required}
  resources:
    requests: {cpu: 500m, memory: 1Gi}
    limits: {cpu: 500m, memory: 1Gi}
  bootstrap:
    recovery:
      source: origin
      database: app
      owner: app
      secret: {name: web-db}        # same existingSecret as the original Cluster
      # recoveryTarget: {targetTime: "2026-12-11T09:30:00Z"}
  externalClusters:
    - name: origin
      plugin:
        name: barman-cloud.cloudnative-pg.io
        parameters: {barmanObjectName: web-backup, serverName: web-db}
  plugins:
    - name: barman-cloud.cloudnative-pg.io
      isWALArchiver: true
      parameters: {barmanObjectName: web-backup, serverName: web-db-restored}
```

- Without `recoveryTarget` it recovers everything archived. To stop at a point in time, uncomment `recoveryTarget` and set an RFC 3339 `targetTime`.
- `serverName: web-db` is what the old Cluster archived under. The `serverName` under `plugins` (`web-db-restored`) is a different name so the old backups are not overwritten.
- Leave `bootstrap.recovery` in the restored Cluster: it runs only at creation.
- Add a `ScheduledBackup` for the restored Cluster with `cluster: {name: web-db-restored}` right after it is healthy.

**Switch-over:** the chart defaults `PGHOST` to `<fullname>-db-rw`. To point the app at the restored Cluster set `postgres.host` in `chart/values.yaml`:

```yaml
postgres:
  host: web-db-restored-rw
```

Verify the app works, then keep `postgres.host` set for as long as you use the restored Cluster. Never clear it again: the app would go back to `web-db-rw`, the old or an empty database. The original Cluster `web-db` stays in the chart: `postgres.enabled: false` would also remove the ObjectStore `web-backup` that the restored Cluster archives to, and the app's PG variables. Both Clusters count against your quota (2.4 CPU / 6Gi together; see "Restoring" in `databases.md` via the `lp-platform` skill). If that is too much, ask support before removing anything.

For a **volume restore** (platform daily snapshots, not database-level), write to support: tenant name, namespace, PVC name, and the point in time you need. See "Requests" in `support.md` via the `lp-platform` skill.

## Connecting from your app

The chart wires the connection automatically when `postgres.existingSecret` is set. If you need to connect from a Job or another namespace in your tenant:

```yaml
env:
  - {name: PGHOST, value: web-db-rw.acme-web}  # from another namespace
  - {name: PGDATABASE, value: app}
  - name: PGUSER
    valueFrom: {secretKeyRef: {name: web-db, key: username}}
  - name: PGPASSWORD
    valueFrom: {secretKeyRef: {name: web-db, key: password}}
```

There is no access from outside the platform; run schema changes from a Job in your namespace.
