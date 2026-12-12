# Databases

For PostgreSQL you create a CloudNativePG `Cluster` in your repository. It runs PostgreSQL with one or more instances and stores its data on volumes you pick. You can create the kinds `Cluster`, `Backup`, `ScheduledBackup`, `Pooler`, `Database`, `DatabaseRole`, `ImageCatalog`, `Publication` and `Subscription` (`postgresql.cnpg.io`) and `ObjectStore` (`barmancloud.cnpg.io`). Your quota allows 5 Clusters; their pods and volumes count as well. The [CloudNativePG documentation](https://cloudnative-pg.io/docs/current/) describes every field.

Everything below goes in your repository, in the namespace of the app. Examples use the tenant `acme`.

## Credentials

Create the database user's password as a `SealedSecret` of type `kubernetes.io/basic-auth`, with the keys `username` and `password`. The username must be the `owner` of the database. [Other typed secrets](secrets.md#other-typed-secrets) shows how to seal the keys and set the type; the name and namespace used for sealing are those of the Secret, here `db-app` in `acme-web`:

```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata: {name: db-app, namespace: acme-web}
spec:
  encryptedData:
    username: AgBy3i4...
    password: AgCtr8s...
  template:
    type: kubernetes.io/basic-auth
```

If you do not give a Secret, CloudNativePG creates one. You cannot read Secrets, so you could not look up that password. Giving your own credentials means you know them.

## The Cluster

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata: {name: db, namespace: acme-web}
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
    initdb:
      database: app
      owner: app
      secret: {name: db-app}
  plugins:
    - name: barman-cloud.cloudnative-pg.io
      isWALArchiver: true
      parameters: {barmanObjectName: backup}
```

- `storage` and `affinity` follow the recommendations in [Storage](#storage).
- `bootstrap.initdb` runs once, when the Cluster is created. Changing it later changes nothing.
- The `plugins` block archives the write-ahead log to your backup target; it needs the `ObjectStore` named `backup` from [Backups](#backups).
- `resources` is for the PostgreSQL container of each instance. The memory request must equal the memory limit, or the pod is refused, and your quota counts limits, not requests. Without `resources` PostgreSQL gets the container defaults of 500m CPU and 512Mi memory. See [Resources](workload-requirements.md#resources).
- Each instance also runs a backup sidecar next to PostgreSQL, which has its own resources: see [Backups](#backups). The example needs 600m CPU and 1.5Gi memory per instance, 1.2 CPU and 3Gi for both, out of your quota of 4 CPU and 8Gi.
- See [Deleting a database](#deleting-a-database) for `stopDelay`.

## Storage

CloudNativePG's [storage recommendations](https://cloudnative-pg.io/docs/current/storage) apply on Helium as follows:

- **One copy per instance, on the local disk.** PostgreSQL already keeps a copy of the data on every instance. Extra copies at the storage level only add write load and use more space. CloudNativePG recommends one storage replica with strict-local data locality, which is `longhorn-local` on Helium (see [Storage classes](storage.md#storage-classes)). Use it with 2 or more instances.
- **Instances on different servers.** `affinity: {podAntiAffinityType: required}` makes sure no two instances share a server, so a single server never holds all copies. CloudNativePG's default, `preferred`, allows them on the same server when it is short of room. With `required`, an instance that finds no free server stays `Pending`.
- **A single instance has no copies.** For a Cluster with 1 instance use `longhorn-replicated`, which keeps two copies of the volume on different servers.
- **Maintenance.** A `longhorn-local` volume is tied to its server, so the instance on a server under maintenance is down for that time. With 2 or more instances CloudNativePG switches the primary to another instance, and your app keeps working through `db-rw` after a short interruption.
- **Separate volume for the write-ahead log (optional).** `walStorage: {storageClass: longhorn-local, size: 2Gi}` puts the log on its own volume, so a full data volume cannot stop it from being written. It counts against your storage quota, and it cannot be removed from a Cluster once added.
- **Growing.** Raise `storage.size` (and `walStorage.size`) and sync. CloudNativePG resizes the volumes of all instances. Volumes cannot be made smaller.
- **Benchmark before production.** CloudNativePG recommends measuring the database with `pgbench` before you rely on it. Run it as a Job in your namespace against `db-rw`.
- **Encryption at rest** is done by the platform: volumes are encrypted on the servers.

## Connecting from your app

The database is reachable only from pods of your own tenant, inside the platform. There is no access from outside: no port-forward, no shell in the database pod, no load balancer and no public port. Run changes to the schema from an app or a Job in your namespace.

CloudNativePG creates the Services `db-rw` (the primary, for reads and writes) and `db-ro` (the replicas, read only), on port 5432. From the same namespace use `db-rw`; from another namespace of yours use `db-rw.acme-web`. Pass the credentials with `secretKeyRef`; pods can use a Secret you cannot read:

```yaml
env:
  - {name: PGHOST, value: db-rw}
  - {name: PGDATABASE, value: app}
  - name: PGUSER
    valueFrom: {secretKeyRef: {name: db-app, key: username}}
  - name: PGPASSWORD
    valueFrom: {secretKeyRef: {name: db-app, key: password}}
```

## Backups

You own the backups of your databases, and the platform does not know about them. The daily [platform backups](storage.md#platform-backups) of volumes are crash-consistent copies; a backup of the database itself is the better way to restore it. Back up to an S3 bucket of your own, with its own access keys. Add three more objects next to the Cluster.

A `SealedSecret` with the keys of the bucket, sealed for the namespace and the name `backup-s3`, one run of `kubeseal` per key as described in [Sealing a value](secrets.md#sealing-a-value):

```yaml
apiVersion: bitnami.com/v1alpha1
kind: SealedSecret
metadata: {name: backup-s3, namespace: acme-web}
spec:
  encryptedData: {ACCESS_KEY_ID: AgBk3q9..., ACCESS_SECRET_KEY: AgAx7m2...}
```

An `ObjectStore` that points at it. The endpoint is a public address or a Service in your own namespace; other private addresses are blocked. The `instanceSidecarConfiguration` sets the resources of the backup sidecar that runs in every database pod; without it the sidecar gets the container defaults, and as everywhere the memory request must equal the memory limit:

```yaml
apiVersion: barmancloud.cnpg.io/v1
kind: ObjectStore
metadata: {name: backup, namespace: acme-web}
spec:
  retentionPolicy: 30d
  instanceSidecarConfiguration:
    resources:
      requests: {cpu: 100m, memory: 512Mi}
      limits: {cpu: 100m, memory: 512Mi}
  configuration:
    destinationPath: s3://<your-bucket>/db
    endpointURL: <your-s3-endpoint>
    s3Credentials:
      accessKeyId: {name: backup-s3, key: ACCESS_KEY_ID}
      secretAccessKey: {name: backup-s3, key: ACCESS_SECRET_KEY}
```

A `ScheduledBackup` for a base backup every day (the schedule has six fields, the first one is seconds; this one runs at 03:00:00):

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: ScheduledBackup
metadata: {name: db-daily, namespace: acme-web}
spec:
  schedule: "0 0 3 * * *"
  backupOwnerReference: self
  cluster: {name: db}
  method: plugin
  pluginConfiguration: {name: barman-cloud.cloudnative-pg.io}
```

The log archive and the base backups together allow restoring to a point in time within the retention period.

## Restoring

CloudNativePG restores into a new Cluster; you cannot restore into an existing one. Add a second Cluster, here `db-restored`, that starts from the backups of `db`:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata: {name: db-restored, namespace: acme-web}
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
      secret: {name: db-app}
      # recoveryTarget: {targetTime: "2026-12-11T09:30:00Z"}
  externalClusters:
    - name: origin
      plugin:
        name: barman-cloud.cloudnative-pg.io
        parameters: {barmanObjectName: backup, serverName: db}
  plugins:
    - name: barman-cloud.cloudnative-pg.io
      isWALArchiver: true
      parameters: {barmanObjectName: backup, serverName: db-restored}
```

- Without `recoveryTarget` it recovers everything that was archived. To stop at a point in time, uncomment `recoveryTarget` and set `targetTime` to an RFC 3339 time.
- `serverName: db` is the name the old Cluster archived under, which is the name of that Cluster. The `serverName` under `plugins` is the new place for the new Cluster's archive: always a different name, so the old backups are not overwritten.
- Point your app at `db-restored-rw`. When it works, remove the old Cluster from Git.
- Both Clusters count against your quota while they exist: the number of Clusters, and the CPU, memory, pods and storage of their instances. Two Clusters as in the examples need 2.4 CPU and 6Gi memory together, which fits the default quota of 4 CPU and 8Gi.
- With `podAntiAffinityType: required`, instances of different Clusters may share a server; only the instances of one Cluster are kept apart.
- Leave `bootstrap.recovery` in the new Cluster: it runs only at creation.
- Add the `ScheduledBackup` for the new Cluster with `cluster: {name: db-restored}`.

## Deleting a database

A Cluster has a grace period of 30 minutes by default (`stopDelay: 1800`). A namespace that held one can take up to about 15 minutes to disappear after it was deleted, although its content is gone after a minute. `stopDelay: 60` with `smartShutdownTimeout: 30`, as in the examples, makes it fast: PostgreSQL gets 30 seconds to stop gracefully, then 30 seconds for a fast shutdown. For a large or busy database you may prefer the defaults, so that PostgreSQL has more time to stop cleanly. You cannot delete a namespace yourself; see [Requests](support.md#requests).
