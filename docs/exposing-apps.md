# Exposing apps

You publish an app with an `HTTPRoute` in your repository. The platform's gateway answers on `https://<name>.<tenant>.<app-domain>`, with a certificate that the platform issues and renews for you. On Helium, `<app-domain>` is `helium.app.rpp.gmbh` (see [clusters/helium.md](clusters/helium.md)). To use your own domain, see [Custom domains](#custom-domains). Examples use the tenant `acme`.

## Publishing an app

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: web
  namespace: acme-web
spec:
  parentRefs:
    - {group: gateway.networking.k8s.io, kind: ListenerSet, name: acme, namespace: gateway}
  hostnames: [web.acme.helium.app.rpp.gmbh]
  rules:
    - matches:
        - path: {type: PathPrefix, value: /}
      backendRefs:
        - {name: web, port: 8080}
```

- **Parent.** Every route points at the `ListenerSet` named after your tenant (`acme`) in the namespace `gateway`, exactly as above. The `ListenerSet` is created for you; you cannot create one yourself.
- **Hostname.** `<name>.<tenant>.<app-domain>`, with exactly one label in front of `.<tenant>.`: on Helium, `web.acme.helium.app.rpp.gmbh` is accepted, `a.b.acme.helium.app.rpp.gmbh` is not. Hosts of your own domains are listed in [Custom domains](#custom-domains). Any other host is refused.
- **Namespace.** The route lives in one of your `acme-*` namespaces, in the same namespace as the Service it sends traffic to. There is no way to point a route at a Service in another namespace.
- **Kind.** Only `HTTPRoute` is supported. `GRPCRoute`, `TCPRoute` and `TLSRoute` are refused, and `LoadBalancer` and `NodePort` Services are refused; see [Kinds you can create](workload-requirements.md#kinds-you-can-create).
- **HTTPS.** TLS is terminated at the gateway with TLS 1.2 or newer. Plain HTTP requests on port 80 are redirected to HTTPS with a `301`. Your Service receives plain HTTP.

## Route rules

Allowed:

- Matches on `PathPrefix` or `Exact` paths, and `Exact` header and query parameter matches.

Refused, with an error message when Argo CD applies the route (the platform refuses only what is listed here; other standard filters are not blocked):

| Refused | Why |
|---|---|
| `RegularExpression` matches on a path, header or query parameter | A regular expression the gateway cannot compile would block route updates for every customer. Use `PathPrefix` or `Exact`. |
| More than 16 rules in one `HTTPRoute` | Every route loads the shared gateway. Split large routes. |
| `retry.attempts` above 3 | |
| `timeouts.request` or `timeouts.backendRequest` of `0s`, or above `60s` | `0s` disables the timeout. Set a value up to `60s`, or leave the field unset. |
| `RequestMirror` filters, on a rule or on a `backendRef` | |

## Gateway limits

These apply to every request that enters through the gateway.

| Limit | Value |
|---|---|
| Request rate | One budget for all your names under `*.<tenant>.<app-domain>` together (`web.acme…` and `api.acme…` share it on Helium), shared by all clients. Each custom domain has a separate budget of its own. On Helium the default is 100 requests per second with a burst of 200 (see [clusters/helium.md](clusters/helium.md#rate-limit)). Requests above the budget get `429`. To change it, see [Requests](support.md#requests). |
| Request body | At most 1 MiB; larger requests get `413`. Request bodies are buffered, so streaming uploads do not work: send large files to object storage, not through your app. |
| Request headers | At most 32 KiB in total and 100 headers. |
| Connection lifetime | A connection is closed after 1 hour. Clients with long-lived connections must reconnect. |
| Idle streams | A request or stream with no traffic for 5 minutes is closed. |
| TLS | 1.2 or newer. |

Some response headers are set by the platform: `Strict-Transport-Security: max-age=31536000` (1 year, without subdomains) and `X-Content-Type-Options: nosniff`. They are set on every response and replace the same headers from your app.

## Client IP address

The gateway adds the address it saw the client connect from to the end of `X-Forwarded-For`. Read the last entry. Entries before it come from the client and can be forged.

## Authentication and CORS

The gateway does not authenticate visitors and does not handle CORS for you. Login, sessions and CORS belong in your app.

## Custom domains

You can serve an app on your own domain, for example `www.example.com`, in addition to the name under the platform app domain (on Helium: `helium.app.rpp.gmbh`).

1. **Request it.** Email the domain to the support address; see [Requests](support.md#requests). Each host is entered exactly as you name it: no wildcards. Platform-reserved hostnames (the cluster's API and app domains) cannot be used. A host belongs to one tenant at a time.
2. **Create two DNS records** at your DNS provider. You receive the exact values by email, with your own token. On Helium:

   ```text
   _acme-challenge.www.example.com  CNAME  <token>.acme-dns.helium.app.rpp.gmbh.
   www.example.com                  CNAME  gw.helium.app.rpp.gmbh.
   ```

   The first record lets the platform obtain the certificate for your host. The second sends visitors to the platform.

   An apex domain such as `example.com` cannot be a `CNAME`. Use an `ALIAS`, `ANAME` or CNAME flattening record to the platform gateway address instead. If your DNS provider offers none of these, contact support.

3. **Check CAA.** If your domain (or a parent of it) has a `CAA` record, it must allow `letsencrypt.org`. Without that, no certificate can be issued.
4. **Wait for the confirmation** by email. Tell support when both records are in place; the platform checks them before it enables the host. Do not use the host in a route before the confirmation.
5. **Add the host to your route.** Add it to `hostnames` next to the platform name, then commit:

   ```yaml
   hostnames:
     - web.acme.helium.app.rpp.gmbh
     - www.example.com
   ```

   Both names serve the same app. The route rules and gateway limits above apply to your own hosts as well; a custom domain has its own request budget, separate from the one shared by your platform names.

To remove a domain or move it to another tenant, remove it from your routes first, then email support.
