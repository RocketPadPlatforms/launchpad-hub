#!/usr/bin/env bash
# Offline checks: validates repo config and asserts on the result.
set -euo pipefail
cd "$(dirname "$0")/.."
failed=0
assert() { if [ "$(jq -r "$3" <<<"$2" 2>/dev/null)" = true ]; then echo "ok   $1"; else echo "FAIL $1"; failed=1; fi; }

rp_cfg=$(jq -c '.' release-please-config.json)
assert "release: plain vX.Y.Z tags" "$rp_cfg" \
  '.packages["."]["include-component-in-tag"] == false and .packages["."]["release-type"] == "simple"'

# --- docs assertions ---
# Relative links in docs/**/*.md must resolve to existing files inside docs/.
# shortcut: anchors not checked
_doc_root=$(realpath docs 2>/dev/null || true)
_doc_tmp=$(mktemp)
{ find docs -name '*.md' 2>/dev/null || true; } | while IFS= read -r src; do
  dir=$(dirname "$src")
  { grep -ho ']([^)]*)' "$src" 2>/dev/null || true; } \
    | sed 's/^](//; s/)$//' | grep -Ev '^(https?://|mailto:)' | sed 's/#.*//' | grep -v '^$' \
    | while IFS= read -r t; do
        resolved=$(realpath -m "$dir/$t" 2>/dev/null || true)
        # must exist and stay inside docs/
        { [ -f "$resolved" ] && [[ "$resolved" == "$_doc_root"/* ]]; } || echo "$src: $t"
      done
done >"$_doc_tmp" 2>/dev/null || true
_doc_links=$(jq -R . <"$_doc_tmp" | jq -cs . 2>/dev/null || echo '[]')
_doc_pages=$({ find docs -name '*.md' 2>/dev/null || true; } | wc -l | tr -d ' ')
rm -f "$_doc_tmp"
assert "docs: relative links resolve inside docs/" \
  "$(jq -n --argjson bad "$_doc_links" --argjson pages "$_doc_pages" '$ARGS.named')" \
  '.pages >= 14 and .bad == []'

_todo_count=$({ grep -rc 'TODO[(]operator[)]' docs 2>/dev/null || true; } | awk -F: '{s+=$2} END{print s+0}')
assert "docs: no operator placeholders" "$_todo_count" '. == 0'

_leak_count=$({ grep -rciE 'kubectl|kubeconfig' docs 2>/dev/null || true; } | awk -F: '{s+=$2} END{print s+0}')
assert "docs: no cluster tools" "$_leak_count" '. == 0'

_helium_page=$([ -f docs/clusters/helium.md ] && echo true || echo false)
_app_hits=$(grep -c 'helium\.app\.rpp\.gmbh' docs/clusters/helium.md 2>/dev/null || echo 0)
_k8s_hits=$(grep -c 'helium\.k8s\.rpp\.gmbh' docs/clusters/helium.md 2>/dev/null || echo 0)
assert "docs: Helium values live on the cluster page" \
  "$(jq -n --argjson e "$_helium_page" --argjson a "$_app_hits" --argjson k "$_k8s_hits" '$ARGS.named')" \
  '.e and .a > 0 and .k > 0'

exit $failed
