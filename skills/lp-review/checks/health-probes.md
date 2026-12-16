# Check: health probes

Profile ID: PRB.

Argo CD's health status and rolling updates depend on the probes: without readiness, a broken release takes traffic; with a bad liveness probe, a slow database restarts every pod.

- **Readiness and liveness on every serving container:** both are set in the chart (`readinessProbe`, `livenessProbe`), on HTTP endpoints the app really serves, on the container port. A missing probe is a `[blocker]` (PRB is a MUST).
- **Liveness without dependencies:** the liveness endpoint answers whether the process itself works (event loop alive, not deadlocked). It must not check the database, other services or external APIs: a dependency outage would restart every pod and make it worse. Readiness may check dependencies the app cannot serve without.
- **Cheap and unauthenticated:** probe endpoints need no login, do no heavy work and do not write to the database; they are not exposed with sensitive details (versions, config) through the public route.
- **Timing:** `initialDelaySeconds`/`periodSeconds`/`failureThreshold` fit the app's start time; a slow start uses a `startupProbe` instead of a long liveness delay. `timeoutSeconds` is above the endpoint's normal latency.
- **Code and chart agree:** the paths and port in the chart match the routes in the code; a renamed route or port without the chart change is a `[blocker]`.
- **Workers:** containers that serve no HTTP (queue workers) still need probes: give the worker a small HTTP health endpoint that reports whether its loop is alive.
