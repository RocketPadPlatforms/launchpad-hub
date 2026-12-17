# lp-check

`lp-check` checks your manifests, Helm charts and Argo CD Applications against the rules of a Launchpad cluster before you push them. It finds most of the problems that would otherwise show up as a failed sync in Argo CD. It runs on your computer or in GitHub Actions, needs no access to the cluster and sends nothing to it.

## What it checks

- **Static rules**: kinds you cannot create, Service types, priority classes, HTTPRoute hostnames and gateways, namespaces outside your tenant, Applications (project, namespace, destination, source repositories, no `operation` or `status`, number of Applications), charts that render differently on each run, and an estimate of your quota. See [Workload requirements](workload-requirements.md), [Exposing apps](exposing-apps.md) and [Deploying apps](deploying-apps.md).
- **Admission policies**: the cluster's own policies, exported into this repository, for routes, volumes, secrets and workloads.
- **Pod Security**: the `restricted` level, for Pods and for the pod template of every Deployment, StatefulSet, DaemonSet, Job and CronJob.
- **LimitRange**: the container defaults and the limit to request ratios from [Limits](limits.md#container-defaults).
- **Permissions**: what your tenant may create, with the same role it has on the cluster.
- **Schemas**: every object, including SealedSecrets, CloudNativePG Clusters and Gateway API routes, against the API versions the cluster serves.

For the last four, `lp-check` starts a throwaway Kubernetes API server inside its container, loads it with the cluster's policies, your namespaces and your role, and applies every object as your tenant in dry-run mode. Nothing leaves your computer.

## Running it locally

You need Docker. From the root of your repository:

```sh
docker run --rm -v "$PWD:/work:ro" -w /work ghcr.io/rocketpadplatforms/lp-check:vX.Y.Z .
```

Replace `vX.Y.Z` with the latest release of this repository. The repository is mounted read-only: `lp-check` never writes into it. The image is built for `linux/amd64` only. On Apple silicon Docker runs it through emulation, which is slower; on arm64 CI runners it fails with `exec format error`, so use an x86-64 runner. Arguments after the image name are passed to `lp-check`:

```
lp-check [options] PATH...
  PATH            a file (YAML, several documents allowed) or a directory; a directory with
                  Chart.yaml is a Helm chart, any other directory is searched for *.yaml and *.yml
  --config FILE   settings file (default: launchpad.yaml, if it exists)
  --tenant NAME   your tenant
  --cluster NAME  the cluster (default: helium)
  --app-domain DOMAIN   the cluster's app domain
  --domain HOST   a custom domain registered for your tenant (repeatable)
  --repo URL      a source repository registered for your tenant (repeatable)
  --namespace NS  namespace for objects that have none (default: <tenant>-lpcheck)
  --values FILE   values file for chart directories (repeatable)
  --self-repo URL URL of the repository you are checking, for $values references
                  (default: repo from launchpad.yaml)
```

Argo CD Applications in the input are followed: `lp-check` clones their sources, renders them as Argo CD would and checks the result. Objects without a namespace land in the Application's destination namespace, as in Argo CD.

What to pass depends on the repository:

- **App repository or chart**: `.`, the whole repository.
- **Tenant repository** (Applications plus their manifests, see [Repository layout](deploying-apps.md#repository-layout)): the Applications only, for example `apps/*/application.yaml`. Their manifests are read through the Applications, with the right namespace and Helm values; passing `.` would read them a second time on their own and report every finding twice. With a root Application ([App of apps](deploying-apps.md#app-of-apps)), pass it together with the Application files, for example `root.yaml apps/*/application.yaml`: an Application read through the root and passed as a file is checked once. What the Applications deploy is only rendered for the files you pass, not for Applications read through the root.

```sh
docker run --rm -v "$PWD:/work:ro" -w /work ghcr.io/rocketpadplatforms/lp-check:vX.Y.Z apps/*/application.yaml
```

To check a repository whose Applications point to private repositories, pass a read-only token (see [In GitHub Actions](#in-github-actions)):

```sh
docker run --rm -e LAUNCHPAD_REPO_TOKEN -v "$PWD:/work:ro" -w /work ghcr.io/rocketpadplatforms/lp-check:vX.Y.Z .
```

## launchpad.yaml

Put the settings in a `launchpad.yaml` at the root of your repository so you do not have to repeat them. Flags override the file. The values below are Helium's, for the tenant `acme`:

```yaml
tenant: acme
cluster: helium
appDomain: helium.app.rpp.gmbh
repo: https://github.com/acme/acme-tenant.git
repos: [https://github.com/acme/acme-tenant.git, https://github.com/acme/web.git]
domains: [shop.acme.example]
```

| Field | Meaning |
|---|---|
| `tenant` | Your tenant. |
| `cluster` | The cluster, default `helium`. |
| `appDomain` | The cluster's app domain; your apps are `<name>.<tenant>.<app-domain>`. See [clusters/helium.md](clusters/helium.md). |
| `repo` | The URL of this repository, exactly as in your Applications. Sources and `$values` files from this repository are then read from your checkout, so the changes of your pull request are checked. Without `repo`, or when `lp-check` does not run in a Git checkout, they are cloned from the remote at the Application's `targetRevision`, and uncommitted or unmerged changes to them are not checked. |
| `repos` | Source repositories registered for your tenant, exactly as registered. |
| `domains` | Custom domains registered for your tenant. |

## In GitHub Actions

```yaml
name: lp-check
on: [pull_request]
permissions:
  contents: read
jobs:
  lp-check:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: RocketPadPlatforms/launchpad-hub/lp-check@vX.Y.Z
        with:
          args: apps/*/application.yaml
          repo-token: ${{ secrets.LAUNCHPAD_REPO_TOKEN }}
```

This is a tenant repository; for an app repository or a chart, leave out `args` (default `.`). See [Running it locally](#running-it-locally) for why.

| Input | Meaning |
|---|---|
| `args` | Arguments for `lp-check`, split on whitespace (spaces and line breaks); quotes are not interpreted, so a single argument cannot contain a space. Words with `*`, `?` or `[` are expanded to the matching files in your repository; a word that matches nothing is passed as it is. Default `.`. |
| `repo-token` | Optional. A token for the private repositories your Applications use. Create a fine-grained token at GitHub that can only read the contents of those repositories, and store it as a repository secret. |
| `version` | Optional. The image tag `vX.Y.Z`. Only needed if the action's own path does not show its release tag: when you pin it by commit SHA, or use it from a local checkout. Set it to the release that commit belongs to. Calling the action by its tag from your own composite action needs no `version`. |

The action runs the image `ghcr.io/rocketpadplatforms/lp-check` with the same tag as the action, and fails the job when `lp-check` reports a FAIL or cannot run.

### The token

- The token is only sent to `https://github.com/` URLs. Other hosts get no credentials.
- While a token is set, git does not follow redirects. A repository that was renamed or moved then shows as "skipped, no access": update the `repoURL` in your Application to the new URL.
- The token is never printed.

## Reading the output

One line per finding, then a summary:

```
FAIL Deployment/web (acme-web): pod template: violates PodSecurity "restricted:latest": ... [PodSecurity] -> https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/workload-requirements.md
WARN ResourceQuota (tenant): pods: these inputs alone need about 53, the tenant quota is 50 [quota-estimate] -> https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/limits.md
lp-check: 1 FAIL, 1 WARN (estimates and limits: https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/lp-check.md)
```

Each line names the object and its namespace, the problem, the rule in brackets and the page that explains it. The rule is the name of an admission policy, `PodSecurity`, `LimitRange`, `RBAC` (not allowed for tenants), `schema`, or a static rule such as `kinds`, `service-type`, `route-host` or `app-source`.

- **FAIL**: Argo CD would not be able to apply this, or the cluster would refuse it.
- **WARN**: something to look at that is not necessarily wrong, for example a quota estimate or a source that could not be checked.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | No FAIL. WARNs are allowed. |
| 1 | At least one FAIL. |
| 2 | `lp-check` could not run: wrong arguments, unreadable YAML, or its API server did not start. |

## Limits

- **Quota is an estimate per run.** It counts what the inputs of this run need, not what is already running in your tenant or what your other repositories deploy. See [Limits](limits.md#checking-usage) for your actual usage.
- **The platform's tenant controller webhooks and network policies are not checked.** They are enforced on the cluster only.
- **Argo CD hooks and sync waves are not modelled.** Hook objects are checked like any other object.
- **Only Git directories and Helm charts in Git are rendered.** Sources that use a plugin, Kustomize, Jsonnet or a chart from a Helm repository are reported as WARN and not checked.
- **API versions are pinned.** The versions of SealedSecrets, CloudNativePG and Gateway API are updated by hand with each release of `lp-check`. Use the latest release.
- Charts that use `lookup` get a WARN: Argo CD renders them without cluster access, so `lookup` returns nothing.
