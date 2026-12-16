---
name: lp-review
description: >-
  Use when asked to review a change, a branch, a pull request or a whole
  Launchpad app or tenant repository against the project's standards profile in
  AGENTS.md: configuration and secrets, process lifecycle and shutdown, health
  probes, logging, the Helm chart and the container image. Gives findings tagged
  [blocker], [suggestion] or [nit] with the profile ID, file and line. Use
  lp-security-audit for a full security audit, lp-deploy to set up or fix the
  deployment itself.
---

# lp-review

Reviews code, chart, Dockerfile and Applications against the standards profile of the project. The profile is the Launchpad section of `AGENTS.md` plus its "Project overrides" table; the review checks against that, not against general taste. The review reads; it changes nothing unless the human asks for fixes afterwards.

<!-- common-rules:begin -->
## Common rules

These rules apply to every `lp-*` skill and are never optional:

- Read `AGENTS.md` and `launchpad.yaml` first; follow the standards profile; enforced items are never optional.
- Live state only through the read-only MCP server; never suggest kubectl, exec or port-forward.
- Never ask for, print or store secret values; produce `kubeseal` commands the human runs.
- Run `lp-check` before declaring work done when the repo has a chart or Applications.
<!-- common-rules:end -->

## Workflow

1. **Scope.** If the human did not say what to review, ask: staged changes, all uncommitted changes, the diff against a base branch, a pull request, specific files or commits, or the whole repository. Do not guess.
2. **Profile.** Read the Launchpad section of `AGENTS.md` (each item with its tier) and the "Project overrides" table below it. An override changes an item's tier for this project, except for enforced items, which stay `MUST`. Without a Launchpad section, use the profile from the `lp-platform` skill and say so in the report.
3. **Checks.** Pick the check files the scope touches, and read the files in scope plus the code they connect to (callers, the chart values a template uses, the Dockerfile stage that builds the code):

   | Check file | When the scope touches |
   |---|---|
   | `checks/config-12factor.md` | config loading, environment variables, values files, secrets, backing services, CI release steps |
   | `checks/process-lifecycle.md` | the entrypoint, server start and shutdown, background workers, migrations, Jobs and CronJobs, file writes |
   | `checks/health-probes.md` | health endpoints, probes in the chart |
   | `checks/logging.md` | logging setup, error handling at the top level, telemetry |
   | `checks/chart.md` | anything under the chart, values files, Applications |
   | `checks/container-image.md` | Dockerfile, `.dockerignore`, `securityContext`, service account |

   For a whole-repository review, run all of them.
4. **Run `lp-check`** when the scope touches the chart or Applications, and turn every FAIL into a `[blocker]` with its message as evidence.
5. **Report.** Write the findings in the chat following `report-template.md`. Write a file only if the human asks for one.

## Severity tags

| Tag | Use for |
|---|---|
| `[blocker]` | A `MUST` item is violated (enforced items always), an `lp-check` FAIL, or a bug that breaks the deploy, loses data or exposes a secret. Must be fixed before merge. |
| `[suggestion]` | A `SHOULD` item is not met, or a real but non-blocking risk. Should be fixed; a deviation needs a reason (a "Project overrides" row). |
| `[nit]` | A `COULD` item, or polish. Optional. |

Tiers come from the project's profile after overrides. Every finding names the profile ID (`F11`, `IMG-3`, ...) or, for a plain bug, says "bug".

## Rules for findings

- Evidence is `path:line`. A finding without a line in the scope or the code it connects to is not a finding.
- Say what to change, in which file, and why it matters on Launchpad (the "Why on Launchpad" column of the profile).
- If a category has no findings, say so; do not invent minor ones to fill it.
- Security issues beyond the profile (injection, broken access checks) are `[blocker]` or `[suggestion]` with "bug"; for a full audit, point to the `lp-security-audit` skill.
- Never quote a secret value, even one you find in the diff: name the file, line and kind of secret, and say it must be rotated.
