#!/usr/bin/env bash
# Tests the AGENTS.md update rule of hack/render-agents-section.sh --apply.
# Usage: skills/lp-deploy/test-overrides.sh (from anywhere in the hub)
set -uo pipefail
cd "$(dirname "$0")/../.."
failed=0
render=hack/render-agents-section.sh

result() { # result NAME OK DETAILS
  if [ "$2" = true ]; then echo "ok   $1"; else echo "FAIL $1"; sed 's/^/     /' <<<"$3"; failed=1; fi
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# overrides_survive: custom text above, an outdated section, an override row below
f=$tmp/AGENTS.md
cat >"$f" <<'EOF'
# My app

Custom text the team wrote.

<!-- launchpad:begin -->
old section text
<!-- launchpad:end -->

## Project overrides

| ID | Tier | Reason |
|---|---|---|
| API-1 | COULD | No public API |
EOF
ok=false
if bash "$render" --apply "$f" 2>"$tmp/err"; then
  new=$(bash "$render" | sed -n '/<!-- launchpad:begin -->/,/<!-- launchpad:end -->/p')
  got=$(sed -n '/<!-- launchpad:begin -->/,/<!-- launchpad:end -->/p' "$f")
  grep -q '^Custom text the team wrote\.$' "$f" \
    && grep -qF '| API-1 | COULD | No public API |' "$f" \
    && ! grep -q 'old section text' "$f" \
    && [ "$got" = "$new" ] \
    && [ "$(grep -c '^## Project overrides$' "$f")" = 1 ] \
    && ok=true
fi
result overrides_survive "$ok" "$(cat "$tmp/err" "$f" 2>/dev/null)"

# missing_markers_appends: no section yet; the section and the overrides heading are appended
f=$tmp/AGENTS-new.md
printf '# My app\n\nCustom text.\n' >"$f"
ok=false
if bash "$render" --apply "$f" 2>"$tmp/err"; then
  head -3 "$f" | grep -q '^Custom text\.$' \
    && grep -q '<!-- launchpad:begin -->' "$f" \
    && [ "$(grep -c '^## Project overrides$' "$f")" = 1 ] \
    && ok=true
fi
result missing_markers_appends "$ok" "$(cat "$tmp/err" "$f" 2>/dev/null)"

exit $failed
