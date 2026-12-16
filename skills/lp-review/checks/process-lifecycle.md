# Check: process lifecycle

Profile IDs: F6, F9, F12, F8.

Pods move during maintenance and restart at any time; connections through the gateway last at most an hour.

- **F6 Stateless:** the app keeps no state that matters on local disk or in memory across requests: sessions, uploads and caches that must survive a restart live in PostgreSQL (CloudNativePG), object storage or another backing service. A write outside `/tmp` or a mounted volume is a finding (the root filesystem should be read-only, IMG-3). State on a RWO volume ties the app to one replica (`strategy: Recreate`); shared files between replicas (RWX) are not available.
- **F9 SIGTERM:** the process handles SIGTERM: stops accepting new requests, finishes in-flight ones and exits within `terminationGracePeriodSeconds` (30 s by default). The app is PID 1 or runs under an init that forwards signals (the JSON array form `CMD ["node", "server.js"]`, `tini`, `dumb-init`); a shell-form `CMD`/`ENTRYPOINT` (`CMD npm start`) swallows the signal: finding.
- **F9 Fast start:** the app serves within seconds; slow warm-up is covered by a `startupProbe` rather than a long liveness delay. No blocking work (migrations, cache fills) before the server listens unless the readiness probe waits for it.
- **F9 Reconnect:** clients for databases, queues and other backing services reconnect with backoff after a dropped connection; long-lived client connections (WebSocket, SSE, gRPC streams) expect to be closed after at most an hour and reconnect.
- **F12 Migrations and one-off tasks as Jobs:** database migrations and admin tasks run as Kubernetes Jobs (or Helm hook Jobs) from the same image as the app, never by hand inside a running container (there is no shell into containers). Hook Jobs run on every sync: they must be idempotent.
- **F12 CronJobs:** `ttlSecondsAfterFinished`, `successfulJobsHistoryLimit` and `failedJobsHistoryLimit` set, `concurrencyPolicy` chosen deliberately: finished Jobs and their pods count against the tenant's quota.
- **F8 Replicas:** an app that must stay up runs at least 2 replicas (and a PodDisruptionBudget that allows one unavailable); an HPA's `maxReplicas` fits the tenant's quota.
