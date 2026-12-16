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

# standards profile completeness: rows in the ## Profile table only
_std_body=$({ awk '/^## Profile/{p=1;next} /^## /{p=0} p' docs/standards.md 2>/dev/null || true; })
_std_ids=$(echo "$_std_body" | { grep -oP '^\| \K(PLT-[0-9]+|F[0-9]+|PRB|RES|IMG-[0-9]+|SA|SEC-[0-9]+|SC-[0-9]+|OBS-[0-9]+|API-[0-9]+|DB-[0-9]+)(?= \|)' 2>/dev/null || true; } | sort | tr '\n' ',')
_std_tiers=$(echo "$_std_body" | { grep -oP '^\| \S+ \| .+? \| \K(MUST|SHOULD|COULD|WON'\''T)' 2>/dev/null || true; } | wc -l | tr -d ' ')
_std_expected="API-1,DB-1,F1,F10,F11,F12,F2,F3,F4,F5,F6,F7,F8,F9,IMG-1,IMG-2,IMG-3,IMG-4,OBS-1,PLT-1,PLT-2,PLT-3,PLT-4,PLT-5,PLT-6,PLT-7,PLT-8,PLT-9,PRB,RES,SA,SC-1,SC-2,SC-3,SC-4,SC-5,SEC-1,SEC-2,SEC-3,SEC-4,SEC-5,SEC-6,SEC-7,SEC-8,"
assert "standards: all 44 profile items" \
  "$(jq -n --arg got "$_std_ids" --arg want "$_std_expected" --argjson tiers "$_std_tiers" '$ARGS.named')" \
  '.got == .want and .tiers == 44'

# --- policies ---
_pol_rules=$(jq -c . policies/helium/tenant-rules.json 2>/dev/null || echo null)
_pol_docs=$({ yq -o=json -I=0 '.' policies/helium/policies.yaml 2>/dev/null || echo '"unparsable"'; } \
  | jq -s 'map(select(. != null)) | if all(type == "object") then length else 0 end' 2>/dev/null || echo 0)
assert "policies: helium export present" \
  "$(jq -n --argjson rules "$_pol_rules" --argjson docs "$_pol_docs" '$ARGS.named')" \
  '.docs > 0 and (.rules | type == "object") and (["project", "applicationNamespace", "destination",
    "namespaceResourceBlacklist", "clusterResourceWhitelist", "namespaceLabels", "limitRange", "quota",
    "maxApplications", "priorityClasses", "storageClasses", "serviceOptions", "tenantAdminRules"]
    - (.rules | keys) == [])'

# --- lp-check image ---
_kube_render=$(sed -n 's/^LP_KUBE_VERSION=//p' lp-check/render.sh 2>/dev/null || true)
_kube_image=$(sed -n 's/^ARG KUBE_VERSION=//p' lp-check/Dockerfile 2>/dev/null || true)
assert "lp-check: image Kubernetes version matches render.sh" \
  "$(jq -n --arg r "$_kube_render" --arg i "$_kube_image" '$ARGS.named')" '.r != "" and .r == .i'

# every docs page a finding links to exists
_lp_pages=$({ grep -ohE '[a-z0-9-]+\.md' lp-check/lp-check lp-check/render.sh lp-check/static.sh lp-check/apiserver.sh 2>/dev/null || true; } | sort -u)
_lp_missing=$(for f in $_lp_pages; do [ -f "docs/$f" ] || echo "$f"; done | jq -R . | jq -cs .)
assert "lp-check: linked docs pages exist" \
  "$(jq -n --arg pages "$_lp_pages" --argjson missing "$_lp_missing" '$ARGS.named')" '.pages != "" and .missing == []'

# --- starters ---
# grep for non-deterministic template functions inside {{ }} blocks in starters/;
# single-line Helm comment lines ({{/* … */}} / {{- /* … */ -}}) are excluded first.
_starter_forbidden=$({ grep -rh --include='*.yaml' --include='*.tpl' '' starters/ 2>/dev/null || true; } \
  | grep -v -E '^\s*\{\{-?\s*/\*.*\*/\s*-?\}\}\s*$' \
  | grep -cE '\{\{[^}]*(lookup|rand[A-Za-z]*|gen(CA|PrivateKey|SelfSignedCert|SignedCert)|now|uuidv4)[^}]*\}\}' \
  || true)
assert "starters: no forbidden template functions" \
  "$_starter_forbidden" '. == 0'

# --- snippets ---
_agents_sync=false
if _agents_out=$(bash hack/render-agents-section.sh 2>/dev/null) && [ -f snippets/agents-section.md ] \
  && [ "$_agents_out" = "$(cat snippets/agents-section.md)" ]; then _agents_sync=true; fi
assert "snippets: agents section in sync" "$_agents_sync" '.'

# every uses: is owner/repo[/path]@<sha> # v…, except the hub's own action, which takes its release tag
_wf_uses=$({ grep -E '^\s*(- )?uses:' snippets/github-workflow.yml 2>/dev/null || true; } | sed -E 's/^\s*(- )?uses:\s*//')
_wf_bad=$(grep -vE '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(/[A-Za-z0-9_./-]+)?@[0-9a-f]{40} # v[0-9]' <<<"$_wf_uses" \
  | grep -vxF 'RocketPadPlatforms/launchpad-hub/lp-check@vX.Y.Z # set to the hub release you use' | grep -c . || true)
assert "snippets: workflow pins" \
  "$(jq -n --argjson n "$(grep -c . <<<"$_wf_uses" || true)" --argjson bad "$_wf_bad" '$ARGS.named')" \
  '.n > 0 and .bad == 0'

# --- skills assertions ---

# "skills: in sync" — sync.sh must exist, must exit 0, and produce no diff
_sync_exists=$([ -f hack/sync.sh ] && echo true || echo false)
_sync_ok=false
_sync_diff_count=0
_sync_tmp=$(mktemp -d)
if [ -f hack/sync.sh ]; then
  cp -a . "$_sync_tmp/repo"
  if ( cd "$_sync_tmp/repo" && bash hack/sync.sh ) >/dev/null 2>&1; then
    _sync_ok=true
    _sync_diff_count=$(diff -rq \
      --exclude='.git' "$_sync_tmp/repo/skills" skills 2>/dev/null | grep -c . || true)
  fi
fi
rm -rf "$_sync_tmp"
assert "skills: in sync" \
  "$(jq -n --argjson e "$_sync_exists" --argjson ok "$_sync_ok" --argjson d "$_sync_diff_count" '$ARGS.named')" \
  '.e and .ok and .d == 0'

# "skills: frontmatter" — yq parses the block; name == folder, description is a string <= 1024 chars
_fm_bad=0
for _sk in skills/*/SKILL.md; do
  [ -f "$_sk" ] || continue
  _folder=$(basename "$(dirname "$_sk")")
  # Extract the content between the first two --- lines (the YAML frontmatter block)
  _fm_block=$(sed -n '1{/^---$/!q};/^---$/{n;:loop;/^---$/q;p;n;b loop}' "$_sk")
  if ! echo "$_fm_block" | yq -e ".name == \"$_folder\" and (.description | type == \"!!str\") and (.description | length) <= 1024" >/dev/null 2>&1; then
    _fm_bad=$((_fm_bad+1))
  fi
done
assert "skills: frontmatter" "$_fm_bad" '. == 0'

# "skills: no cluster tools or secret handling"
# scans SKILL.md and checks/ files only (references/ excluded)
# excludes the common-rules block between its markers from the scan
_tool_hits=0
for _sk_dir in skills/*/; do
  [ -d "$_sk_dir" ] || continue
  while IFS= read -r _f; do
    # strip common-rules block before scanning
    _stripped=$(sed '/<!-- common-rules:begin -->/,/<!-- common-rules:end -->/d' "$_f")
    _hits=$(echo "$_stripped" | grep -cwE '(kubectl|exec|port-forward|kubeconfig)' || true)
    _tool_hits=$((_tool_hits + _hits))
  done < <(find "$_sk_dir" -maxdepth 1 -name SKILL.md; find "$_sk_dir" -path '*/checks/*' -type f)
done
assert "skills: no cluster tools or secret handling" "$_tool_hits" '. == 0'

# "skills: common rules present" — every SKILL.md has both markers
_cr_bad=0
for _sk in skills/*/SKILL.md; do
  [ -f "$_sk" ] || continue
  grep -q '<!-- common-rules:begin -->' "$_sk" || { _cr_bad=$((_cr_bad+1)); continue; }
  grep -q '<!-- common-rules:end -->' "$_sk"   || { _cr_bad=$((_cr_bad+1)); }
done
assert "skills: common rules present" "$_cr_bad" '. == 0'

# "skills: review and audit layout" — files exist, every check cites an ID, scripts are portable
_lay_want=(
  skills/lp-review/{SKILL,report-template}.md
  skills/lp-review/checks/{config-12factor,process-lifecycle,health-probes,logging,chart,container-image}.md
  skills/lp-security-audit/{SKILL,report-template}.md
  skills/lp-security-audit/checks/app/{secrets,dependencies,sast,dockerfile,image-cves,ci}.md
  skills/lp-security-audit/checks/gitops/{sealed-secrets,applications,values-secrets,repo-protection}.md
  skills/lp-security-audit/scripts/{tool,advisories,scan-images}.sh
  skills/lp-security-audit/scripts/trivy-{vulns,misconfig}.tpl
)
_lay_missing=$(for f in "${_lay_want[@]}"; do [ -f "$f" ] || echo "$f"; done | jq -R . | jq -cs .)
_lay_ids='\b(PLT-[0-9]+|F[0-9]+|PRB|RES|IMG-[0-9]+|SA|SEC-[0-9]+|SC-[0-9]+|OBS-[0-9]+|API-?[0-9]+|DB-[0-9]+|A[0-9]{2}|CICD-SEC-[0-9]+)\b'
_lay_noid=$({ find skills/lp-review/checks skills/lp-security-audit/checks -name '*.md' 2>/dev/null || true; } \
  | while IFS= read -r f; do grep -qE "$_lay_ids" "$f" || echo "$f"; done | jq -R . | jq -cs .)
_lay_badsh=$(for f in skills/lp-review/scripts/*.sh skills/lp-security-audit/scripts/*.sh; do
  [ -f "$f" ] || continue
  { bash -n "$f" 2>/dev/null && ! grep -qE '/tmp/opencode|nono|nix ' "$f"; } || echo "$f"
done | jq -R . | jq -cs .)
assert "skills: review and audit layout" \
  "$(jq -n --argjson missing "$_lay_missing" --argjson noid "$_lay_noid" --argjson badsh "$_lay_badsh" '$ARGS.named')" \
  '.missing == [] and .noid == [] and .badsh == []'

# "skills: all seven present" — the folder set must equal the seven names exactly
_sk_expected="lp-database lp-debug lp-deploy lp-migrate lp-platform lp-review lp-security-audit"
_sk_found=$(find skills -maxdepth 1 -mindepth 1 -type d -name 'lp-*' | xargs -I{} basename {} | sort | tr '\n' ' ' | sed 's/ $//')
assert "skills: all seven present" \
  "$(jq -n --arg got "$_sk_found" --arg want "$_sk_expected" '$ARGS.named')" \
  '.got == .want'

# "skills: links stay inside the skill" — every relative Markdown link in SKILL.md and
# checks/** must resolve to a file inside that skill folder (references/ copies are ok).
_sk_link_tmp=$(mktemp)
for _sk_dir in skills/*/; do
  [ -d "$_sk_dir" ] || continue
  while IFS= read -r _f; do
    _fdir=$(dirname "$_f")
    while IFS= read -r _t; do
      _res=$(realpath -m "$_fdir/$_t" 2>/dev/null || true)
      _skabs=$(realpath "$_sk_dir" 2>/dev/null || true)
      { [ -f "$_res" ] && [[ "$_res" == "$_skabs"/* ]]; } || echo "$_f: $_t"
    done < <({ grep -ho ']([^)]*)' "$_f" 2>/dev/null || true; } \
      | sed 's/^](//; s/)$//' \
      | { grep -Ev '^(https?://|mailto:|#)' || true; } \
      | sed 's/#.*//' \
      | { grep -v '^$' || true; })
  done < <(find "$_sk_dir" -maxdepth 1 -name SKILL.md; find "$_sk_dir" -path '*/checks/*' -name '*.md')
done >"$_sk_link_tmp" 2>/dev/null || true
_sk_link_bad=$(jq -R . <"$_sk_link_tmp" | jq -cs . 2>/dev/null || echo '[]')
rm -f "$_sk_link_tmp"
assert "skills: links stay inside the skill" \
  "$(jq -n --argjson bad "$_sk_link_bad" '$ARGS.named')" \
  '.bad == []'

exit $failed
