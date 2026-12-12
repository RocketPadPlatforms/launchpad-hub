# Does my app fit?

Launchpad is a good fit for stateless HTTP apps and services that store their
state in a managed database or a volume. Some limits differ from a general
Kubernetes cluster. This page lists them so you can decide before you start.

## Checklist

If any item is a hard "no" for your app today, follow the alternative. All
limits and their sources are on the linked pages.

| Limit | Alternative | See |
|---|---|---|
| **No Kubernetes API calls from pods.** The API is unreachable from your workloads. Apps or chart dependencies that call the API for leader election, service discovery or anything else do not work. | Use a database or Redis for leader election; expose service endpoints as environment variables. | [Network access from your pods](operations.md#network-access-from-your-pods) |
| **Request bodies at most 1 MiB.** Larger requests receive `413`. Upload forms and REST endpoints that accept files are affected. | Accept a pre-signed URL from your app and have clients upload directly to object storage (S3-compatible). | [Gateway limits](exposing-apps.md#gateway-limits) |
| **Requests time out after 60 s.** Long-polling, slow downloads and synchronous heavy work are cut off. | Offload the work to a background Job or queue; return a job ID immediately and let the client poll. | [Gateway limits](exposing-apps.md#gateway-limits) |
| **Connections close after 1 h.** Long-lived connections such as SSE, WebSockets or streaming APIs are closed by the gateway after one hour. | Build in reconnect logic on the client; re-send any state the client needs after a reconnect. | [Gateway limits](exposing-apps.md#gateway-limits) |
| **HTTP(S) only — no TCP/UDP/gRPC routes.** Only `HTTPRoute` is accepted. gRPC works over HTTP/2, but `GRPCRoute`, `TCPRoute` and `TLSRoute` are refused. UDP is not routable at all. | gRPC-web (HTTP/1.1 tunnelling) works through `HTTPRoute`. For plain gRPC, use HTTP/2 with an `HTTPRoute` and ensure your gateway supports it. For UDP or raw TCP, the platform is not a fit today. | [Exposing apps](exposing-apps.md#publishing-an-app) |
| **No ReadWriteMany volumes.** Shared volumes across pods are not available. `ReadWriteMany` claims and block-mode claims are refused. | Store shared state in a database (CloudNativePG) or object storage. Each pod gets its own `ReadWriteOnce` volume if needed. | [Volumes](storage.md#volumes) |
| **No OCI chart sources.** `oci://` as an Argo CD Application source is not possible. | Use a plain `https://` Helm chart repository or a Git repository. | [Sources](deploying-apps.md#sources) |
| **At most 20 Argo CD Applications per tenant.** Each Application maps to roughly one service. | Combine smaller services into one Application, or request more via support. On Helium the default is 20 (see [clusters/helium.md](clusters/helium.md#quota-defaults)). | [Limits](deploying-apps.md#limits) |
| **No persistent metrics or log history.** The platform provides live logs only. There are no stored metrics, no traces and no log archives for your apps. | Ship an OpenTelemetry exporter and send telemetry to your own backend (Grafana Cloud, Datadog, etc.); egress is open. | [What you cannot do](observing-and-debugging.md#what-you-cannot-do) |
| **SMTP port 25 is blocked.** Outbound email on port 25 is refused. | Use a transactional email provider on port 587 or 465 (Mailgun, Postmark, AWS SES, etc.). | [Network access from your pods](operations.md#network-access-from-your-pods) |

## FAQ

**Can I use gRPC?**

gRPC over HTTP/2 (`Content-Type: application/grpc`) works with an `HTTPRoute` if
your gateway supports HTTP/2 — which the platform gateway does. Use an
`HTTPRoute`, not a `GRPCRoute` (which is refused). gRPC-web also works. If you
need bidirectional streaming, keep in mind the 60 s request timeout and the
1 h connection lifetime above.

**My app does large file uploads. Can I work around the 1 MiB limit?**

Yes. Have your app generate a pre-signed upload URL for an S3-compatible
object store (such as Cloudflare R2, AWS S3 or Backblaze B2) and return it to
the client. The client uploads directly to the object store, bypassing your
app and the gateway entirely. Your app then reads the file from the object
store. See SEC-6 in the [standards profile](standards.md#profile).

**My app uses WebSockets or server-sent events. Will the 1 h limit break it?**

It will close the connection after one hour. Build reconnect logic into your
client and re-subscribe or re-establish the connection after it drops. This is
standard practice for long-lived connections behind load balancers.

**Can I run a background worker that takes longer than 60 s?**

Yes. The 60 s limit is on HTTP requests coming in through the gateway.
Background workers, CronJobs and Jobs are not affected. Keep them in your
quota (see [Limits](limits.md#quota)).

**My chart uses a Helm dependency from an OCI registry. What can I do?**

Pull the chart from the OCI registry in your CI pipeline and push it to a
plain HTTPS Helm chart repository or directly to a Git path that Argo CD can
read. OCI chart sources in Argo CD Applications are not supported.

**Can I use a database?**

Yes. CloudNativePG (PostgreSQL) is built into the platform. See
[Databases](databases.md). For other engines, run them in a StatefulSet with a
`longhorn-local` volume, or point your app at an external service over the
internet.

**Can I run a stateful app?**

Yes, with a `ReadWriteOnce` volume. No `ReadWriteMany` is available, and pods
move during node maintenance, so design for reconnect and use `Recreate`
strategy for single-replica stateful workloads. See [Storage](storage.md).

**Can my pods call each other?**

Yes. Pods can call other pods in your tenant's namespaces
(`<tenant>-*`) by Service name. They cannot reach other tenants or the
platform's own services. See [Network access from your pods](operations.md#network-access-from-your-pods).

**What if my app is not a fit today?**

Write to [support](support.md#contact) and describe what you need. Limits
change over time, and knowing what customers need helps us prioritise.
