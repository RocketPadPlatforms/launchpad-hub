# Policies

The files under `<cluster>/` are generated from the platform configuration. Do not edit them by hand; they are replaced with every export. They are licensed under Apache-2.0 as part of this repository.

- `policies.yaml`: the admission policies (ValidatingAdmissionPolicy, MutatingAdmissionPolicy and their bindings) the cluster enforces in tenant namespaces.
- `tenant-rules.json`: the per-tenant rules `lp-check` checks against: allowed and refused kinds, destination namespaces, LimitRange, quota, priority and storage classes, Service options and the `tenant-admin` role.
