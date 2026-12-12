# shellcheck shell=bash
# Rendering: turns files, directories and charts into one JSON array of objects.
# Sourced by lp-check. Uses CONFIG_JSON (namespace, values) and appends chart
# findings (determinism, lookup) as JSON lines to the file in $LP_FINDINGS.

# shortcut: hand-kept list of cluster-scoped kinds, they get no namespace; use API discovery if it grows
LP_CLUSTER_KINDS='["Namespace","ClusterRole","ClusterRoleBinding","CustomResourceDefinition","PriorityClass","StorageClass","PersistentVolume","IngressClass","GatewayClass","RuntimeClass","CSIDriver","Node","APIService","ValidatingWebhookConfiguration","MutatingWebhookConfiguration","ValidatingAdmissionPolicy","ValidatingAdmissionPolicyBinding","MutatingAdmissionPolicy","MutatingAdmissionPolicyBinding"]'

lp_die() { echo "lp-check: $*" >&2; exit 2; }

# YAML stream on stdin -> JSON lines of Kubernetes objects, tagged with ORIGIN.
# Empty documents, kind: List wrappers and non-Kubernetes YAML are handled here.
_lp_objects() {
  local origin=$1 json
  json=$(yq -o=json -I=0 '.' -) || lp_die "cannot parse YAML in $origin"
  jq -c --arg origin "$origin" --arg ns "$(jq -r .namespace <<<"$CONFIG_JSON")" \
    --argjson cluster "$LP_CLUSTER_KINDS" '
    def k8s: type == "object" and (.apiVersion | type) == "string" and (.kind | type) == "string";
    if k8s and .kind == "List" then .items[]? else . end
    | select(k8s)
    | .metadata.annotations["lp-check/origin"] = $origin
    | if (.metadata.namespace // "") == "" and (.kind | IN($cluster[]) | not)
      then .metadata.namespace = $ns else . end' <<<"$json" \
    || lp_die "cannot read objects from $origin"
}

_lp_chart() {
  local dir=$1 release out1 out2 args=() rc=1
  release=$(basename "$(realpath "$dir")")
  local ns; ns=$(jq -r .namespace <<<"$CONFIG_JSON")
  while IFS= read -r v; do args+=(-f "$v"); done < <(jq -r '.values[]' <<<"$CONFIG_JSON")
  out1=$(helm template "$release" "$dir" -n "$ns" "${args[@]}") || lp_die "helm template failed for $dir"
  out2=$(helm template "$release" "$dir" -n "$ns" "${args[@]}") || lp_die "helm template failed for $dir"
  if [ "$out1" != "$out2" ]; then
    jq -nc --arg o "chart/$release" --arg ns "$ns" --arg src "$dir" '{level: "FAIL", object: $o, namespace: $ns,
      message: "chart renders differently on each run (random values, now or gen* functions); Argo CD would change it on every sync (\($src))",
      source: "determinism", doc: "deploying-apps.md"}' >>"$LP_FINDINGS"
  fi
  if [ -d "$dir/templates" ]; then rc=0; grep -rqE '(^|[^[:alnum:]_.])lookup[[:space:]]+"' "$dir/templates" || rc=$?; fi
  [ "$rc" -le 1 ] || lp_die "cannot scan $dir/templates for lookup"
  if [ "$rc" -eq 0 ]; then
    jq -nc --arg o "chart/$release" --arg ns "$ns" --arg src "$dir" '{level: "WARN", object: $o, namespace: $ns,
      message: "chart uses lookup, which returns nothing when Argo CD renders it (\($src))",
      source: "lookup", doc: "deploying-apps.md"}' >>"$LP_FINDINGS"
  fi
  _lp_objects "$dir" <<<"$out1"
  return 0
}

_lp_path() {
  local p=$1 f
  if [ -f "$p" ]; then
    _lp_objects "$p" <"$p"
  elif [ -f "$p/Chart.yaml" ]; then
    _lp_chart "$p"
  elif [ -d "$p" ]; then
    # a chart nested in a manifest directory is rendered as a chart, not read as YAML
    for f in "$p"/*; do
      if [[ ${f##*/} == .* ]]; then continue
      elif [ -d "$f" ]; then _lp_path "$f"
      elif [[ -f $f && ($f == *.yaml || $f == *.yml) ]]; then _lp_objects "$f" <"$f"
      fi
    done
  else
    lp_die "no such file or directory: $p"
  fi
  return 0
}

# render_inputs PATH... -> JSON array of objects on stdout
render_inputs() {
  local p lines="" out
  for p in "$@"; do
    lines+=$(_lp_path "${p%/}") || exit 2
    lines+=$'\n'
  done
  out=$(jq -cs '.' <<<"$lines") || lp_die "cannot collect objects"
  [ "$out" != "[]" ] || lp_die "no Kubernetes objects found in $*"
  echo "$out"
}
