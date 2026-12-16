# AI agents

This repository ships seven Agent Skills for coding agents such as OpenCode and Claude Code. They teach an agent what Launchpad offers, forbids and expects, so it writes charts, Applications and CI that the platform accepts. Together with the MCP server, which lets the agent read the live state of your apps, they cover building, deploying and debugging.

## Installing and upgrading

Install the skills into a repository, from its root, with a release tag of this repository. The `skills` CLI needs Node.js 22.20 or later.

```bash
npx skills add RocketPadPlatforms/launchpad-hub@vX.Y.Z -a opencode -a claude-code -y
```

It writes:

- `.agents/skills/lp-*/`: the skills, read by OpenCode.
- `.claude/skills/lp-*/`: links to the same skills, read by Claude Code.
- `skills-lock.json`: the source, commit and a hash of every installed skill.

Commit all three, so everyone who works in the repository gets the same skills. `npx skills install` restores them from `skills-lock.json` on another computer.

To upgrade, run the same command with the new tag and commit the result. Read the release notes first: a new release can change the standards profile.

The skills are self-contained: each one carries copies of the pages and files it needs, so the agent does not need this repository.

## The skills

| Skill | Use it for |
|---|---|
| `lp-platform` | What the platform offers, forbids and expects: quota, limits, namespaces, deleting apps, support requests. Carries these docs. The other skills build on it. |
| `lp-deploy` | Setting up or changing a deployment: Dockerfile, Helm chart from a starter, CI, the Application in your tenant repository, secrets, releases and rollbacks, custom domains, the `AGENTS.md` section. |
| `lp-review` | Reviewing a change in an app or tenant repository against the standards profile. |
| `lp-security-audit` | A security audit of an app repository (secrets, dependencies, code, Dockerfile, image, CI) or a tenant repository (SealedSecrets, Applications). |
| `lp-debug` | Finding out why a deployed app misbehaves, through the MCP server: Application health, events, logs. |
| `lp-database` | PostgreSQL with CloudNativePG from the `web-stateful` starter: credentials, backups, quota, storage class, self-service restore. |
| `lp-migrate` | Moving an existing app (for example from docker-compose) to Launchpad, and spotting what does not fit. |

Every skill follows the same rules: it reads `AGENTS.md` and `launchpad.yaml` first, reads the live state only through the read-only MCP server, never asks for or handles secret values (it gives you the `kubeseal` command to run yourself), and runs [lp-check](lp-check.md) before it calls a change done.

## MCP server

Connect your agent to the MCP server so it can read pods, logs, events and Applications of your tenant. It signs you in with OAuth, with the client ID `mcp` and a local callback port. The configuration for OpenCode (`opencode.json`) and Claude Code (`.mcp.json` or `claude mcp add`) is in [Assistant through MCP](observing-and-debugging.md#assistant-through-mcp). Commit the file at the root of the repository so everyone gets it.

## The standards profile in AGENTS.md

The `lp-deploy` skill writes the Launchpad section into `AGENTS.md` at the root of your repository: rules for agents and the [standards profile](standards.md) for this kind of repository, between `<!-- launchpad:begin -->` and `<!-- launchpad:end -->`. Below the end marker is a "Project overrides" table. `CLAUDE.md` contains the line `@AGENTS.md`, so Claude Code reads the same file.

When the skills are upgraded, the agent replaces only the text between the markers. Everything else in `AGENTS.md` stays, including your overrides.

To change the profile for your project, add a row to the overrides table with the item, its new tier and the reason:

```markdown
## Project overrides

| ID | Tier | Reason |
|---|---|---|
| API-1 | COULD | No public API |
```

Items the platform enforces cannot be lowered: the platform refuses the objects whatever the profile says. See [Changing the profile for your project](standards.md#changing-the-profile-for-your-project).

## Recommended skills

These are not part of Launchpad and not shipped here; install them if they suit the way you work.

- [superpowers](https://github.com/obra/superpowers): workflows for planning, test-driven development, debugging and code review.
- [grill-me](https://github.com/mattpocock/skills/blob/main/docs/productivity/grill-me.md): the agent interviews you about an idea until it is clear enough to build.
