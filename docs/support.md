# Support

## Contact

Email: [ops@rocketpadplatforms.de](mailto:ops@rocketpadplatforms.de)

Support hours: Monday to Friday, 9:00 to 17:00 German time. Outside these hours, support is best effort only.

There is currently no service level agreement (SLA) and no availability guarantee; the platform is run on a best-effort basis. An SLA will follow in the future.

Monitoring and logs: the platform keeps no metrics or log history for your apps today, and logs are only visible while the pod exists. Monitoring for customer apps is on the roadmap.

## Requests

Everything that you cannot do yourself in Git goes through one email to the support address. Use a short, plain email with the items below. Always name your tenant.

**New user.** Tenant name, the new person's name and email address.

**Remove a user.** Tenant name, the email address of the person to remove.

**Add a repository.** Tenant name and the exact repository URL, as you want it in your tenant (same `.git` suffix, no trailing slash). For a private repository also the two sealed credential lines (username and token); see [Private repositories](secrets.md#private-repositories) for how to create them.

**Custom domain.** Tenant name and the domain, for example `www.example.com`. See [Custom domains](exposing-apps.md#custom-domains) for the DNS records you will have to create afterwards.

**Raise a quota.** Tenant name, which limit (for example CPU, memory, storage, pods), the value you need, and a short reason. See [Limits](limits.md) for the current values.

**More Applications.** Tenant name, the number you need, and a short reason.

**Change the rate limit.** Tenant name, the requests per second and burst you need. The value applies to each of your budgets: your platform names together and each custom domain.

**Delete an emptied namespace.** Tenant name and the namespace. Delete its Applications first; namespaces stay behind when an Application is deleted.

**Restore a volume.** Tenant name, namespace, PersistentVolumeClaim name, and the time you want the data restored to. The platform takes a daily backup of volumes.

## Availability and maintenance

Maintenance that can affect your apps is announced in advance by email. Pods can be restarted or moved when a node is down or being maintained; run more than one replica for anything that must stay available.

## Security reports

Report a vulnerability or a suspected incident to [ops@rocketpadplatforms.de](mailto:ops@rocketpadplatforms.de). Do not include secrets in the email.

## Your data

Your apps and data live on servers in the European Union.
