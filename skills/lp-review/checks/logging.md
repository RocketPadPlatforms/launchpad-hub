# Check: logging and telemetry

Profile IDs: F11, OBS-1, SEC-7.

Live logs are the only signal the platform gives: they are readable while the pod exists (Argo CD, or the read-only MCP server), and the platform keeps no log history and no metrics for tenant apps.

- **F11 JSON to stdout:** the app logs to stdout/stderr, not to files, one JSON object per line (timestamp, level, message, and fields such as request ID, route, status, duration). Multi-line output (stack traces, pretty-printed objects) is folded into one event. Plain-text logs are a finding.
- **F11 Fatal error before exit:** every path that ends the process (unhandled exception, failed config, failed migration, lost database at start) logs one clear error line, with the cause, before it exits. A crash loop with an empty log is the hardest thing to debug without a shell.
- **F11 No secrets or personal data:** logs never contain secret values (passwords, tokens, API keys, session IDs, `Authorization` and `Cookie` headers, connection strings with credentials) or personal data beyond what is needed (full request bodies, email addresses, IP addresses kept longer than needed). Check request logging middleware, error handlers that dump the request, ORM query logging and debug flags. A secret in a log line is a `[blocker]`.
- **SEC-7 Errors:** an error is logged in full on the server; the client gets a generic message without stack traces or internals.
- **Levels:** production runs at `info`; debug logging is off by default and switchable by configuration, not by a code change.
- **OBS-1 Telemetry (COULD):** OpenTelemetry traces, metrics and logs to an external backend the tenant chooses (internet egress is open), with credentials from a Secret; security events (failed logins, permission denials, admin actions) go to the tenant's own alerting. Prometheus scraping is not available: a `ServiceMonitor` or `PodMonitor` in the chart is refused (`chart.md`).

What the tenant has to provide: the platform shows a tenant's pods, events and live logs, and nothing about the app's own behaviour. Application metrics, alerts, SLOs, runbooks and log retention are the tenant's job; an external backend for them is optional. A review flags missing telemetry only as a `[nit]` (OBS-1 is a COULD), unless the project's overrides raise it.
