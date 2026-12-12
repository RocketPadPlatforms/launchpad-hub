#!/usr/bin/env bash
# Prints the Launchpad section for a project's AGENTS.md, rendered from docs/standards.md.
# Usage: hack/render-agents-section.sh [--tenant-repo] [--apply FILE]
#   --tenant-repo  profile items for a tenant repo (scope G and B); default: app repo (A and B)
#   --apply FILE   update FILE in place: replace only the text between the launchpad markers;
#                  without markers, append the section and the "Project overrides" heading
set -euo pipefail
hub=$(cd "$(dirname "$0")/.." && pwd)

scopes='A|B'
apply=
while [ $# -gt 0 ]; do
  case $1 in
    --tenant-repo) scopes='G|B'; shift ;;
    --apply) apply=${2:?--apply needs a file}; shift 2 ;;
    *) echo "usage: $0 [--tenant-repo] [--apply FILE]" >&2; exit 2 ;;
  esac
done

render() {
  cat <<'EOF'
<!-- launchpad:begin -->
## Launchpad

This project deploys to Launchpad. Use the `lp-platform` skill for what the platform offers, forbids and expects; the customer docs are at https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/index.md. This section is generated: change the profile under "Project overrides" below, not here.

### Rules for agents

EOF
  grep '^- ' "$hub/snippets/skill-common-rules.md"
  cat <<'EOF'

### Standards profile

Tiers: `MUST` required, `SHOULD` deviate only with a reason, `COULD` optional, `WON'T` out of scope. Items marked "enforced" are refused by the platform and cannot be lowered. Why each item exists: https://github.com/RocketPadPlatforms/launchpad-hub/blob/main/docs/standards.md

| ID | Rule | Tier | Scope |
|---|---|---|---|
EOF
  awk '/^## Profile/{p=1;next} /^## /{p=0} p && /^\| [A-Z]/' "$hub/docs/standards.md" \
    | awk -F' *\\| *' -v s="^($scopes)$" '$2 != "ID" && $6 ~ s {print "| " $2 " | " $3 " | " $4 " | " $6 " |"}'
  cat <<'EOF'
<!-- launchpad:end -->

## Project overrides

Lower or raise an item for this project here, with a reason. Enforced items cannot be overridden.

| ID | Tier | Reason |
|---|---|---|
EOF
}

if [ -z "$apply" ]; then
  render
  exit 0
fi

[ -f "$apply" ] || { echo "$apply: no such file" >&2; exit 2; }
section=$(mktemp)
trap 'rm -f "$section" "$section.out"' EXIT
render >"$section"
if grep -q '^<!-- launchpad:begin -->$' "$apply" && grep -q '^<!-- launchpad:end -->$' "$apply"; then
  # the new text between the markers, nothing after the end marker
  awk -v sec="$section" '
    /^<!-- launchpad:begin -->$/ { while ((getline l < sec) > 0) { print l; if (l == "<!-- launchpad:end -->") break }; skip=1; next }
    /^<!-- launchpad:end -->$/   { skip=0; next }
    !skip                        { print }
  ' "$apply" >"$section.out"
else
  { cat "$apply"; [ -z "$(tail -c1 "$apply")" ] || echo; echo; cat "$section"; } >"$section.out"
fi
cat "$section.out" >"$apply"
