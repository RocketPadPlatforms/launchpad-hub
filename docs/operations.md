# Operations

Everyday tasks once your apps run: scaling, Jobs, releasing, rolling back, environments, deleting and network access. Examples use the tenant `acme`.

## Scaling

Set `replicas` in the manifest in Git. With automated sync and `selfHeal`, a count changed by hand in Argo CD is put back to the value in Git.

A `HorizontalPodAutoscaler` is accepted and the platform runs a metrics server, so scaling on CPU or memory works. A CPU target is a percentage of the container's CPU request, so set a request. Every pod counts against your quota by its limits, also the ones the autoscaler adds: set `maxReplicas` so that the pods fit into [your quota](limits.md#quota), or the extra pods are refused (`FailedCreate`, see [Reading events](observing-and-debugging.md#reading-events)).

For a Deployment with an autoscaler, leave `replicas` out of the manifest: Argo CD would otherwise reset the count that the autoscaler chose.

For anything that must stay available, run at least two replicas, see [Availability and maintenance](support.md#availability-and-maintenance). A `PodDisruptionBudget` must allow at least one pod to be unavailable; see [Kinds you can create](workload-requirements.md#kinds-you-can-create).

## Jobs and CronJobs

Jobs and CronJobs count against your quota, and a finished Job counts until it is deleted. Let the Jobs of a CronJob clean up:

- Set `ttlSecondsAfterFinished` on the `jobTemplate` of the CronJob.
- Set `successfulJobsHistoryLimit` and `failedJobsHistoryLimit` on the CronJob to a small number.

A Job that you keep in Git yourself is different: if `ttlSecondsAfterFinished` deletes it, it is missing from the cluster but still in Git, so the Application turns `OutOfSync` and automated sync can create it again, which runs it again. For a one-off Job in Git, remove it from Git once it is done, or check that it does not run again.

Job pods need room in the CPU and memory quota like any other pod; see [Limits](limits.md#container-defaults).

## Releasing from CI

Argo CD deploys what is in Git, so a release is a commit. Let your pipeline build and push the image, then commit the new image tag (or chart version) to the repository that the Application reads. Argo CD picks the commit up on its own within a few minutes; see [Changing an Application](deploying-apps.md#changing-an-application) for what is not read from Git.

Your pipeline needs write access to your repository and nothing else: there are no Argo CD API tokens for pipelines.

## Rolling back

Revert the commit in Git (`git revert <commit>`) and push. Argo CD deploys the reverted state like any other change. Do not roll back in the Argo CD UI: with automated sync, the next sync deploys what is in Git again.

## Staging and production

A namespace is a separate place to deploy to, so staging and production can be two namespaces of your tenant, for example `acme-staging` and `acme-prod`, each with its own Application. Both are under the one quota that is shared by all your namespaces (see [Limits](limits.md)): a staging that uses a lot leaves less for production.

## Deleting apps

Delete an Application in Argo CD, and choose the cascading delete so that the resources it created are removed as well. What stays behind:

- The namespace. You cannot delete a namespace yourself: write to support, see [Requests](support.md#requests).
- The volumes that a StatefulSet created from its `volumeClaimTemplates`. Unless the StatefulSet sets a different `persistentVolumeClaimRetentionPolicy`, they keep their data and keep counting against your storage quota until the namespace is deleted, which you ask support for.

A PersistentVolumeClaim that is in your manifests is removed with the Application, or earlier by `prune` when you remove it from Git: its data goes with it. See [Deleting a database](databases.md#deleting-a-database) for the delay of a namespace with a database.

## Network access from your pods

Pods can reach the internet, the other pods of your tenant, and the platform's name service. The platform blocks the rest:

- **Blocked addresses:** private and special ranges (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`, `100.64.0.0/10`, `169.254.0.0/16`, multicast and reserved ranges). Other tenants cannot be reached either.
- **Blocked ports to the internet:** 23 (telnet), 25 (SMTP), 53 and 853 (DNS and DNS over TLS), 135 to 139 and 445 (Windows file sharing). Use the name service of the cluster, not an external resolver.
- **Mail:** send mail through a provider on port 587 or 465, not 25.
- **Speed:** at most 200 Mbit/s of outgoing traffic per pod.
- **The Kubernetes API:** pods cannot reach it. An app or a chart that needs the API, for example for leader election through a client library, does not work. The PostgreSQL pods of [CloudNativePG](databases.md) are the one exception.

Incoming traffic comes only through the gateway, see [Exposing apps](exposing-apps.md).

## Maintenance

Maintenance that can affect your apps is announced in advance by email; see [Availability and maintenance](support.md#availability-and-maintenance). During maintenance your pods can be restarted or moved.
