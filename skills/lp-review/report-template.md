# Review template

Write the review in this shape. Keep every section; an empty one says "None".

```markdown
# Review: <scope, e.g. "diff main...feat/login" or "whole repository">

- **Repository:** <name>, commit <sha>
- **Profile:** AGENTS.md Launchpad section <found | missing: default profile used>, overrides: <IDs and new tiers, or none>
- **lp-check:** <passed | n FAIL | not run: no chart or Applications in scope>

## Summary

| Blocker | Suggestion | Nit |
|---|---|---|
| n | n | n |

<One or two sentences: is this ready to merge, and what must happen first.>

## Findings

### <path>

- `[blocker]` **<ID>** `<path>:<line>`: <what is wrong>. <Why it matters on Launchpad>. Fix: <the concrete change>.
- `[suggestion]` **<ID>** `<path>:<line>`: ...
- `[nit]` **<ID>** `<path>:<line>`: ...

### <next path>

## Checked

| Check | Result |
|---|---|
| config-12factor | findings: <IDs> / no findings / not in scope |
| process-lifecycle | |
| health-probes | |
| logging | |
| chart | |
| container-image | |
```

Group findings by file, blockers first within each file. One finding per root cause: if the same problem shows in several files, list it once with every location.
