---
name: lp-platform
description: >-
  Use when working on an app or tenant repo for the Launchpad platform and you
  need to know what the platform offers, forbids or expects: quota limits,
  staging vs production setup, how to delete an app safely, or how to raise a
  limit. Covers quota sizing, namespace lifecycle, PVC retention, and support
  requests. Pair with lp-deploy when making changes and lp-debug when
  investigating a live issue.
---

# lp-platform

Launchpad is a managed Kubernetes platform where apps deploy from Git via Argo CD.
Tenants are isolated; every namespace `<tenant>-*` shares one quota.

<!-- common-rules:begin -->
## Common rules

These rules apply to every `lp-*` skill and are never optional:

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.
<!-- common-rules:end -->

## Using `references/`

Start with [references/index.md](references/index.md) to find the right page, then open the topic page you need. For cluster-specific values (addresses, quota defaults, storage classes) use [references/clusters/helium.md](references/clusters/helium.md). For live state — current quota usage, pod events, resource status — query through the MCP server instead of reading a doc page.

## Quota sizing

The quota is shared across all namespaces of a tenant (`<tenant>-staging`, `<tenant>-prod`, etc.).
Sum **limits** (not requests) across every running container, including:

- Rolling-update surge pods (a Deployment rolling update runs both old and new pods briefly).
- HPA `maxReplicas` — the autoscaler can scale up to that count; size the quota for `maxReplicas`, not the current count.
- CNPG `instances` and their sidecars (barman-cloud sidecar adds ~100m CPU / 512Mi memory per instance when backup is on).
- Staging and production namespaces together — both draw from the same pool.

**Reading the ResourceQuota through MCP:** ask the assistant for the ResourceQuota in the target namespace, for example: "Show the ResourceQuota in acme-web." For Applications quota check `tenants-acme`. The answer shows each limit, what is used, and what remains.

**When to write a support request:** if the sum of `maxReplicas × limits` plus database sidecars exceeds the quota, write a support request (see [Support requests](#support-requests)) before deploying. Include the tenant name, the limit, the value needed, and a short reason.

See [references/limits.md](references/limits.md) and [references/clusters/helium.md](references/clusters/helium.md) for the default values.

## Staging/prod split

Staging and production are separate namespaces (`<tenant>-staging`, `<tenant>-prod`) under one tenant quota. Each has its own Argo CD Application. Because both namespaces share the quota, a heavily loaded staging environment reduces what production can use. Size the combined workload to fit within the quota, or request a raise.

## Deleting apps

Delete the Application in Argo CD with cascading delete to remove its resources. What stays behind:

- **The namespace.** Namespace deletion is a support request — write to ops with the tenant name and the namespace. See [Support requests](#support-requests).
- **PVC retention.** PersistentVolumeClaims created by a StatefulSet's `volumeClaimTemplates` survive Application deletion and keep counting against storage quota until the namespace is deleted. PVCs in Git manifests are removed when the Application is deleted or when pruned.

See [references/operations.md](references/operations.md) for the full procedure.

## Support requests

Send a plain email to ops with your tenant name and the request. Templates for common requests (quota raise, namespace deletion, custom domain, new user) are at [references/support.md#requests](references/support.md#requests). Reference that page for the exact fields each request needs.
