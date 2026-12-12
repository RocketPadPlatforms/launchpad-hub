# Storage

Apps keep data on PersistentVolumeClaims (volumes). Volumes count against your [quota](limits.md#quota). For PostgreSQL, see [Databases](databases.md). Examples use the tenant `acme`.

## Storage classes

You choose the class with `storageClassName` in the claim. A claim without a class gets `longhorn-replicated`. Other classes are refused.

| Class | Copies of the data | Use it for |
|---|---|---|
| `longhorn-replicated` (default) | 2, on different servers | Anything that keeps its data only on this volume. |
| `longhorn-local` | 1, on the local disk of one server | Databases and other apps that keep their own copies on several instances, for example a CloudNativePG Cluster with 2 or more instances. |
| `longhorn-single` | 1, kept on the same server as the pod when possible | Apps that keep their own copies but should not be tied to one server. |

### longhorn-replicated

The default and the safe choice. Every volume has two copies on different servers. If a server fails, the pod starts on another server and uses the other copy. Use it for every app that keeps its data only on this volume: uploads, files, a single database instance.

`longhorn-replicated` is limited to half of your storage quota; see [Limits](limits.md#quota).

### longhorn-local

One copy, on the local disk of the server the pod runs on, without a network hop. This is the fastest class, and it is what CloudNativePG recommends for PostgreSQL (see [Databases](databases.md#storage)). Use it only for apps that keep their own copies on several instances:

- If the server that holds the volume is lost, so is the data on it, back to the last daily backup (see [Platform backups](#platform-backups)).
- The volume is tied to its server. The pod that uses it cannot start elsewhere, so it is unavailable while that server is under maintenance or down. An app with instances on other servers keeps running there. Maintenance is announced as described under [Availability and maintenance](support.md#availability-and-maintenance).

### longhorn-single

One copy, kept on the same server as the pod when possible, so the pod can still move to another server. If the server that holds the copy is lost, the data on it is lost too, back to the last daily backup. Prefer `longhorn-local` for databases.

## Volumes

Things to know:

- Only `ReadWriteOnce` volumes in `Filesystem` mode work: no `ReadWriteMany`, no block volumes (`volumeMode: Block`) and no `spec.volumeName`. Your pods run in user namespaces, which cannot map shared or block volumes; see [User namespaces](workload-requirements.md#user-namespaces).
- You cannot create volume snapshots. Use backups of your own for data that matters.
- Volumes are encrypted at rest on the servers.

Example claim, mounted into a Deployment:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata: {name: data, namespace: acme-web}
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: longhorn-replicated
  resources:
    requests: {storage: 1Gi}
```

```yaml
spec:
  template:
    spec:
      volumes:
        - name: data
          persistentVolumeClaim: {claimName: data}
```

### Resizing a volume

All three classes allow growing a volume. Raise `resources.requests.storage` of the claim in Git and sync. The new size counts against your quota and has to fit in it. A volume cannot be made smaller. If the pod does not show the new size after a few minutes, restart it.

## Platform backups

The platform backs up every volume daily and keeps the last 14 backups. These backups are crash-consistent: they are a copy of the disk at one moment, as if the power had been cut. For files that is fine. A database can usually start from such a copy, but a backup of its own (see [Backups](databases.md#backups)) is the better way to restore it.

To restore a volume from a platform backup, write to support: see [Restore a volume](support.md#requests).
