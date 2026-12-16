---
name: lp-debug
description: >-
  Use when an app deployed to Launchpad is not working as expected: pods
  missing, crashing, stuck Pending, failing to sync, or when you need to
  interpret an error message from Argo CD or Kubernetes. Walks through
  Application sync status, ReplicaSet events, namespace events and pod logs
  using the read-only MCP server, then maps messages to docs/troubleshooting.md
  via lp-platform. Use lp-deploy to fix a deployment issue, lp-database when
  the problem is a CNPG cluster.
---

# lp-debug

Diagnoses live issues on Launchpad using the read-only MCP server and the platform docs. The MCP server is read-only; shell access to the cluster is not available. Always name the namespace in every MCP query. Examples use the tenant `acme` and the app `web`.

<!-- common-rules:begin -->
## Common rules

These rules apply to every `lp-*` skill and are never optional:

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.
<!-- common-rules:end -->

## MCP walk

Work through the steps in order. Stop at the first step that shows the cause; quote the message and map it to the troubleshooting table.

### 1. Application health and sync status

Ask the MCP server for the Application in `tenants-acme`. Check:

- **Sync status.** `OutOfSync` means what is running differs from Git. A sync error message names the refused resource and reason; see [Syncing and Argo CD](references/troubleshooting.md#syncing-and-argo-cd).
- **Health status.** `Progressing` means pods are not ready yet. `Degraded` means at least one resource is unhealthy; expand the resource tree.

If the Application shows `Synced` and `Healthy`, the platform considers it running. Jump to [pod logs](#4-pod-logs) when the app misbehaves at the application level.

### 2. Newest ReplicaSet — `FailedCreate`

When a Deployment is `Progressing` or `Degraded`, open the newest ReplicaSet of that Deployment in `acme-web` through the MCP server and read its events. A `FailedCreate` event names the reason the platform refused to create pods. Common causes:

| `FailedCreate` message fragment | Cause | See |
|---|---|---|
| `exceeded quota: … limits.cpu` or `limits.memory` | Pod limits exceed the remaining quota; rolling updates need room for a second set | [troubleshooting.md — Pods](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start) |
| `memory max limit to request ratio … is 1` | Memory request ≠ limit | [troubleshooting.md — Pods](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start) |
| `violates PodSecurity "restricted"` | Missing or wrong `securityContext` | [troubleshooting.md — Pods](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start) |
| `exceeded quota: … count/jobs.batch` | Old Jobs not cleaned up | [troubleshooting.md — Pods](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start) |

The `FailedCreate` event is on the ReplicaSet, not on the Deployment. For a StatefulSet, DaemonSet or Job the event is on the resource itself.

### 3. Events in the app namespace

Ask for all events in `acme-web`. This surfaces:

- `Pending` pods with scheduling reasons (capacity, `longhorn-local` volume tied to an unavailable server, missing GPU).
- `ImagePullBackOff` or `ErrImagePull` — wrong image name, tag or missing pull secret.
- `CrashLoopBackOff` — the container exits; read the logs.

See [Reading events](references/observing-and-debugging.md#reading-events).

### 4. Pod logs

Ask for the logs of the failing pod in `acme-web`. Read the last lines before the crash. Common signals:

- `permission denied` on port 80 or a file → root image or wrong port; see [troubleshooting.md](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start).
- Kubernetes API timeouts or leader election errors → API is unreachable; see [troubleshooting.md](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start).
- Connection refused on port 25 → SMTP port blocked; see [troubleshooting.md](references/troubleshooting.md#pods-that-are-not-created-or-do-not-start).

## Known MCP quirk: "Resource not found in cluster"

Opening a resource in Argo CD can show `Resource not found in cluster: <name>` and its logs do not load. The resource exists and runs; this is a known platform-side issue. Use the MCP server to read logs, events and state instead of Argo CD's UI for the affected resource. See [Known issue](references/observing-and-debugging.md#known-issue-resource-not-found-in-cluster).

## What the MCP server cannot do

- It cannot list namespaces: always name the namespace in every query (`acme-web`, `tenants-acme`).
- It cannot read Secrets: values in Secrets are not visible. Never ask for or paste secret values.
- It cannot open a shell, forward ports or show live CPU/memory usage. Debug through logs and events only.

See [What you cannot do](references/observing-and-debugging.md#what-you-cannot-do).

## When to write a support request

Write to support (see [references/support.md#requests](references/support.md#requests)) when:

- Pods stay `Pending` and the event says the platform has no capacity (not a quota issue — the quota blocks creation before scheduling).
- You need a quota raise: include tenant name, the limit (CPU, memory, storage, pods), the value needed and a short reason.
- A namespace needs deleting after you have removed its Applications.
- The issue is not in troubleshooting.md and the MCP server shows no useful event or message.

Include in the email: tenant name, namespace, Application name, the exact error message or symptom, and what you have already tried.
