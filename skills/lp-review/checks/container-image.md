# Check: container image

Profile IDs: IMG-1, IMG-2, IMG-3, IMG-4, SA, F7, PLT-2.

- **IMG-1 Non-root user:** the final stage sets a numeric `USER` (for example `USER 10001`, ≤ 65535 for PLT-2), and the chart sets `runAsNonRoot: true` with the same `runAsUser`/`runAsGroup`/`fsGroup`. Files the app must write are owned by that user or go to `/tmp`.
- **IMG-2 Minimal base:** a multi-stage build whose final stage is distroless or minimal (`-slim`, `alpine`, `chainguard`, `scratch` for static binaries); compilers, package managers and build caches stay in the build stage. Debugging tools in the image don't help: there is no shell into containers on the platform.
- **IMG-3 Read-only root filesystem:** the chart sets `readOnlyRootFilesystem: true` and mounts an `emptyDir` at `/tmp` (and any other path the framework writes, such as a cache directory). The app writes nowhere else.
- **IMG-4 Pinned images:** every `FROM` pinned by digest (`@sha256:...`), at least by an exact version, never `latest` or no tag. The chart's image is referenced by the commit tag or a digest, never `latest` (MUST).
- **F7 Port:** the app listens with plain HTTP on a port ≥ 1024 (the starters use 8080); `EXPOSE`, the code and the chart's `containerPort` agree. TLS ends at the platform's gateway.
- **SA Service account token:** `automountServiceAccountToken: false` on the ServiceAccount and the pod: the app has no use for the Kubernetes API, so the token is only a risk.
- **Secrets not in the image:** no secrets in `ARG`, `ENV` or copied files; `.dockerignore` excludes `.git`, `.env*`, keys and local config. A secret in the image is a `[blocker]`.
- **Signals:** the JSON array form of `CMD`/`ENTRYPOINT` so the app receives SIGTERM (F9, see `process-lifecycle.md`).
