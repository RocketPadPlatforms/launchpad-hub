# Check: source code (SAST)

IDs: A01 Broken Access Control, A02 Security Misconfiguration, A04 Cryptographic Failures, A05 Injection, A06 Insecure Design, A07 Authentication Failures, A09 Security Logging and Alerting Failures, A10 Mishandling of Exceptional Conditions, API1-API9, SEC-1 to SEC-7, API-1.

## 1. Semgrep

Run Semgrep over the exported tracked files with metrics off, and keep only rule, file, line and severity (the JSON also holds code lines, which can contain secrets):

```bash
SG=$(bash <skill-dir>/scripts/tool.sh semgrep)
"$SG" scan --metrics=off --config p/default --json --output <work>/semgrep.json --quiet <work>/src
J=$(bash <skill-dir>/scripts/tool.sh jq)
"$J" -r '.results[] | [.extra.severity, .check_id, .path, .start.line] | @tsv' <work>/semgrep.json > <work>/semgrep.tsv
```

`--config p/default` downloads the rules; no code leaves the machine. If `tool.sh` exits 1, list Semgrep under "Not checked" with its install hint and do section 2 by hand only. Each Semgrep result is a lead: read the code at that line and confirm it before it becomes a finding.

## 2. By hand

Read the routing, the auth middleware and the data access layer. For each item, cite the code that does it, or report its absence:

- **Authentication and authorization in the app (SEC-1, A01, A07, API1, API2, API5):** the platform's gateway authenticates no one, every route is public unless the app checks. Every route that reads or changes data checks the caller, and checks that the object belongs to the caller (object-level, not only "is logged in"). Admin routes check a role. CORS: no `*` with credentials, no reflected `Origin`.
- **Property-level access (API3):** responses do not return fields the caller may not see (password hashes, other users' emails, internal flags); updates do not accept fields the caller may not set (mass assignment of `role`, `isAdmin`, `ownerId`).
- **Injection (SEC-2, A05):** SQL only with parameters or a query builder; no string-built queries, shell commands, template rendering or file paths from user input. Input validated at the boundary (schema, type, length).
- **SSRF (SEC-3, API7):** every request to a URL the user supplies (webhooks, image fetch, import) is checked against an allowlist or blocks private, link-local and loopback addresses after DNS resolution. Internet egress is open on the platform, and the cluster network is reachable.
- **Rate limits (SEC-4, API4, API6):** login, sign-up, password reset, expensive endpoints and business flows that can be abused (vouchers, invitations, messages) have per-client limits. The tenant's share of the gateway's requests per second is shared by all its apps.
- **Client IP (SEC-5):** the app takes the client IP from the last `X-Forwarded-For` entry (or trusts exactly one proxy hop). Taking the first entry lets a client forge its IP in rate limits, audit logs and allowlists.
- **Large requests and long work (SEC-6):** request bodies are limited to 1 MiB and requests to 60 s at the gateway. Uploads above that go directly to object storage (pre-signed URLs) and long work runs asynchronously; code that expects big bodies or long requests fails in production.
- **Errors (SEC-7, A10):** errors fail closed (an exception in an auth check denies), clients get generic messages, no stack traces, SQL errors or internal paths in responses. Debug modes and framework error pages are off in production config.
- **Crypto and sessions (A04, A07):** passwords hashed with bcrypt, scrypt or Argon2; no home-made crypto, no MD5 or SHA-1 for security; session cookies `Secure`, `HttpOnly`, `SameSite`; tokens with expiry; secrets from the environment or mounted files, not from code.
- **Security events (A09, OBS-1):** failed logins, permission denials and admin actions are logged as structured events, without secrets or personal data beyond what is needed. Whether they reach an alert is the tenant's job (the platform keeps no log history): no such path is Low.
- **API inventory (API-1, API9):** an OpenAPI spec or equivalent exists and matches the routes; old API versions and debug or test endpoints are removed or protected.
- **Third-party APIs (API10):** responses from external APIs are validated like user input; TLS verification is not turned off.
