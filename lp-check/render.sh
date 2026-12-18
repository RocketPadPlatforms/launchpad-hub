# shellcheck shell=bash
# Rendering: turns files, directories and charts into one JSON array of objects.
# Argo CD Applications are expanded into the objects of their sources.
# Sourced by lp-check. Uses CONFIG_JSON (namespace, values, repos, selfRepo), clones
# into $LP_WORK and appends render findings as JSON lines to the file in $LP_FINDINGS.

# shortcut: hand-kept list of cluster-scoped kinds, they get no namespace; use API discovery if it grows
LP_CLUSTER_KINDS='["Namespace","ClusterRole","ClusterRoleBinding","CustomResourceDefinition","PriorityClass","StorageClass","PersistentVolume","IngressClass","GatewayClass","RuntimeClass","CSIDriver","Node","APIService","ValidatingWebhookConfiguration","MutatingWebhookConfiguration","ValidatingAdmissionPolicy","ValidatingAdmissionPolicyBinding","MutatingAdmissionPolicy","MutatingAdmissionPolicyBinding"]'

# Kubernetes version of the cluster, for .Capabilities.KubeVersion in charts
LP_KUBE_VERSION=1.36.6

lp_die() { echo "lp-check: $*" >&2; exit 2; }

# _lp_finding LEVEL OBJECT NAMESPACE MESSAGE SOURCE DOC -> appended to $LP_FINDINGS
_lp_finding() {
  jq -nc --arg l "$1" --arg o "$2" --arg ns "$3" --arg m "$4" --arg s "$5" --arg d "$6" \
    '{level: $l, object: $o, namespace: $ns, message: $m, source: $s, doc: $d}' >>"$LP_FINDINGS" \
    || lp_die "cannot write a finding"
}

# YAML stream on stdin -> JSON lines of Kubernetes objects, tagged with ORIGIN; objects
# without a namespace get NS (default: the configured namespace).
# Empty documents, kind: List wrappers and non-Kubernetes YAML are handled here.
_lp_objects() {
  local origin=$1 ns=${2:-} json
  [ -n "$ns" ] || ns=$(jq -r .namespace <<<"$CONFIG_JSON")
  json=$(yq -o=json -I=0 '.' -) || lp_die "cannot parse YAML in $origin"
  jq -c --arg origin "$origin" --arg ns "$ns" --arg rendered "${2:+1}" --argjson cluster "$LP_CLUSTER_KINDS" '
    def k8s: type == "object" and (.apiVersion | type) == "string" and (.kind | type) == "string";
    if k8s and .kind == "List" then .items[]? else . end
    | select(k8s)
    | .metadata.annotations["lp-check/origin"] = $origin
    # Argo CD objects passed as files are checked for their own namespace (app-namespace);
    # rendered (from an Application, app of apps, or a chart) they land in the render namespace, as in Argo CD
    | if (.metadata.namespace // "") == "" and (.kind | IN($cluster[]) | not)
        and ($rendered == "1" or (.apiVersion | startswith("argoproj.io/") | not))
      then .metadata.namespace = $ns else . end' <<<"$json" \
    || lp_die "cannot read objects from $origin"
}

# _lp_helm DIR RELEASE NS ORIGIN OBJECT LABEL HELM_ARGS... -> objects; determinism and lookup findings
_lp_helm() {
  local dir=$1 release=$2 ns=$3 origin=$4 object=$5 src=$6 out1 out2 rc=1
  shift 6
  out1=$(helm template "$release" "$dir" -n "$ns" --kube-version "$LP_KUBE_VERSION" "$@") || lp_die "helm template failed for $src"
  out2=$(helm template "$release" "$dir" -n "$ns" --kube-version "$LP_KUBE_VERSION" "$@") || lp_die "helm template failed for $src"
  [ "$out1" = "$out2" ] || _lp_finding FAIL "$object" "$ns" \
    "chart renders differently on each run (random values, now or gen* functions); Argo CD would change it on every sync ($src)" \
    determinism deploying-apps.md
  if [ -d "$dir/templates" ]; then rc=0; grep -rqE '(^|[^[:alnum:]_.])lookup[[:space:]]+"' "$dir/templates" || rc=$?; fi
  [ "$rc" -le 1 ] || lp_die "cannot scan $src templates for lookup"
  [ "$rc" -ne 0 ] || _lp_finding WARN "$object" "$ns" \
    "chart uses lookup, which returns nothing when Argo CD renders it ($src)" lookup deploying-apps.md
  _lp_objects "$origin" "$ns" <<<"$out1"
}

_lp_chart() {
  local dir=$1 release args=() ns v
  release=$(basename "$(realpath "$dir")")
  ns=$(jq -r .namespace <<<"$CONFIG_JSON")
  while IFS= read -r v; do args+=(-f "$v"); done < <(jq -r '.values[]' <<<"$CONFIG_JSON")
  _lp_helm "$dir" "$release" "$ns" "$dir" "chart/$release" "$dir" "${args[@]}"
}

# _lp_git GIT_ARGS...: git without prompts or output. The token goes to git through the
# environment (never on a command line, in a URL or in output), only for github.com, no redirects.
_lp_git() {
  (
    export GIT_TERMINAL_PROMPT=0
    if [ -n "${LAUNCHPAD_REPO_TOKEN:-}" ]; then
      export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=http.https://github.com/.extraHeader \
        GIT_CONFIG_KEY_1=http.followRedirects GIT_CONFIG_VALUE_1=false
      GIT_CONFIG_VALUE_0="Authorization: Basic $(printf 'x-access-token:%s' "$LAUNCHPAD_REPO_TOKEN" | base64 -w0)"
      export GIT_CONFIG_VALUE_0
    fi
    git "$@"
  ) >/dev/null 2>&1
}

# _lp_checkout URL REV -> directory with REV checked out (cached per run).
# Status 1: no access (clone failed), 2: the repo has no such revision.
_lp_checkout() {
  local url=$1 rev=$2 dir
  dir=$LP_WORK/repo-$(printf '%s\n%s' "$url" "$rev" | sha256sum | cut -c1-16)
  [ ! -e "$dir.failed" ] || return 1
  [ ! -e "$dir.norev" ] || return 2
  [ ! -d "$dir" ] || { echo "$dir"; return 0; }
  if [[ $url == -* || $rev == -* ]] || ! _lp_git clone -q --filter=blob:none --no-checkout -- "$url" "$dir"; then
    rm -rf "$dir"; touch "$dir.failed"; return 1
  fi
  if ! _lp_git -C "$dir" rev-parse -q --verify "$rev^{commit}" && ! _lp_git -C "$dir" rev-parse -q --verify "origin/$rev^{commit}"; then
    rm -rf "$dir"; touch "$dir.norev"; return 2
  fi
  # blobs are fetched on checkout, so a failure here is an access problem
  _lp_git -C "$dir" checkout -q -f "$rev" || { rm -rf "$dir"; touch "$dir.failed"; return 1; }
  echo "$dir"
}

# _lp_inside ROOT PATH: PATH stays inside ROOT after resolving .. and symlinks
_lp_inside() {
  local root p
  root=$(realpath "$1") && p=$(realpath -m "$2") && [[ $p == "$root" || $p == "$root"/* ]]
}

# _lp_app APPLICATION_JSON -> objects of its sources, like Argo CD renders them.
# Sources the static app-source rule FAILs (oci://, repo not listed) are not fetched.
_lp_app() {
  local app=$1 name appns ns origin self="" top srcs n i s url rev path dir ref p kind out rc
  local -a dirs=() depth=()
  local -A refs=()
  command -v git >/dev/null || lp_die "Applications need git on PATH"
  name=$(jq -r '.metadata.name // ""' <<<"$app")
  appns=$(jq -r '.metadata.namespace // ""' <<<"$app")
  ns=$(jq -r --arg d "$(jq -r .namespace <<<"$CONFIG_JSON")" '.spec.destination.namespace // $d' <<<"$app")
  origin="Application/$name"
  srcs=$(jq -c '.spec.sources // [.spec.source // empty]' <<<"$app")
  n=$(jq length <<<"$srcs")
  # the checkout lp-check runs on stands in for --self-repo, so unmerged changes are checked
  p=$(jq -r '.metadata.annotations["lp-check/origin"]' <<<"$app")
  [ -d "$p" ] || p=$(dirname "$p")
  if [ -n "$(jq -r .selfRepo <<<"$CONFIG_JSON")" ] \
    && top=$(git -c safe.directory='*' -C "$p" rev-parse --show-toplevel 2>/dev/null); then self=$top; fi

  for ((i = 0; i < n; i++)); do
    s=$(jq -c ".[$i]" <<<"$srcs")
    url=$(jq -r '.repoURL // ""' <<<"$s")
    rev=$(jq -r '.targetRevision // "HEAD"' <<<"$s")
    dirs[i]=""
    [[ $url != oci://* ]] || continue
    jq -e --arg u "$url" '.repos == [] or any(.repos[]; . == $u)' <<<"$CONFIG_JSON" >/dev/null || continue
    if [ "$(jq -r '.chart // ""' <<<"$s")" != "" ]; then
      _lp_finding WARN "$origin" "$appns" "source $((i + 1)) $url: Helm repository charts are not rendered, not checked" \
        app-source deploying-apps.md
      continue
    fi
    if [ -n "$self" ] && [ "$url" = "$(jq -r .selfRepo <<<"$CONFIG_JSON")" ]; then
      dirs[i]=$self
    else
      rc=0
      dirs[i]=$(_lp_checkout "$url" "$rev") || rc=$?
      if [ "$rc" -eq 1 ]; then
        _lp_finding WARN "$origin" "$appns" \
          "source $((i + 1)) $url at $rev skipped, no access (for a private repo set LAUNCHPAD_REPO_TOKEN)" \
          app-source deploying-apps.md
        continue
      elif [ "$rc" -ne 0 ]; then
        _lp_finding FAIL "$origin" "$appns" "source $((i + 1)): revision $rev not found in $url" app-source deploying-apps.md
        continue
      fi
    fi
    ref=$(jq -r '.ref // ""' <<<"$s")
    [ -z "$ref" ] || refs[$ref]=${dirs[i]}
  done

  for ((i = 0; i < n; i++)); do
    dir=${dirs[i]}
    s=$(jq -c ".[$i]" <<<"$srcs")
    # a ref-only source just provides value files; any other source without a path is the repo root
    path=$(jq -r 'if .path then .path elif .ref then "" else "." end' <<<"$s")
    [ -n "$dir" ] && [ -n "$path" ] || continue
    p=$dir/$path
    if ! _lp_inside "$dir" "$p" || [ ! -d "$p" ]; then
      _lp_finding FAIL "$origin" "$appns" "source $((i + 1)): path $path is not a directory in the repo" app-source deploying-apps.md
      continue
    fi
    depth=(-maxdepth 1)
    [ "$(jq -r '.directory.recurse // false' <<<"$s")" != true ] || depth=()
    kind=""
    if jq -e 'has("plugin")' <<<"$s" >/dev/null; then kind=plugin
    elif [ -f "$p/Chart.yaml" ]; then :
    elif [ -f "$p/kustomization.yaml" ] || [ -f "$p/kustomization.yml" ] || [ -f "$p/Kustomization" ]; then kind=kustomize
    elif jq -e '.directory.jsonnet // {} | length > 0' <<<"$s" >/dev/null \
      || [ -n "$(find "$p" -mindepth 1 "${depth[@]}" -name '*.jsonnet' -print -quit)" ]; then kind=jsonnet
    fi
    if [ -n "$kind" ]; then
      _lp_finding WARN "$origin" "$appns" "source $((i + 1)): not rendered ($kind), not checked" app-source deploying-apps.md
      continue
    fi
    rc=0
    out=$(_lp_source) || rc=$?
    [ "$rc" -ne 3 ] || continue
    [ "$rc" -eq 0 ] || exit 2
    if [ -z "$out" ]; then
      _lp_finding WARN "$origin" "$appns" "source $((i + 1)) renders no objects" app-source deploying-apps.md
    else
      echo "$out"
    fi
  done
  return 0
}

# _lp_glob PATTERN PATH: Argo CD's directory include/exclude match (gobwas glob without
# separators: * crosses /, {a,b} alternatives), on the path below the source path
_lp_glob() {
  local pat=$1
  # ( ) | are literal in gobwas; escaped, extglob only sees the groups made from braces below
  pat=${pat//(/\\(} pat=${pat//)/\\)} pat=${pat//|/\\|}
  while [[ $pat =~ ^(.*)\{([^{}]*)\}(.*)$ ]]; do
    pat="${BASH_REMATCH[1]}@(${BASH_REMATCH[2]//,/|})${BASH_REMATCH[3]}"
  done
  # shellcheck disable=SC2053
  (shopt -s extglob; [[ $2 == $pat ]])
}

# _lp_source: objects of source $i of _lp_app, which sets s p dir srcs refs ns origin appns name depth.
# Status 3: a finding explains why nothing was rendered.
_lp_source() {
  local vf f ref root args=()
  if [ -f "$p/Chart.yaml" ]; then
    while IFS= read -r vf; do
      [ -n "$vf" ] || continue
      if [[ $vf =~ ^\$([^/]+)/(.*)$ ]]; then
        ref=${BASH_REMATCH[1]}
        if [ -z "${refs[$ref]:-}" ]; then
          if jq -e --arg r "$ref" 'any(.[]; .ref == $r)' <<<"$srcs" >/dev/null; then
            _lp_finding WARN "$origin" "$appns" "source $((i + 1)) skipped, no access to the \$$ref repo" app-source deploying-apps.md
          else
            _lp_finding FAIL "$origin" "$appns" "source $((i + 1)): no source has ref: $ref (value file $vf)" app-source deploying-apps.md
          fi
          return 3
        fi
        f=${refs[$ref]}/${BASH_REMATCH[2]} root=${refs[$ref]}
      else
        f=$p/$vf root=$dir
      fi
      if ! _lp_inside "$root" "$f"; then
        _lp_finding FAIL "$origin" "$appns" "source $((i + 1)): value file $vf is outside its repo" app-source deploying-apps.md
        return 3
      fi
      [ -f "$f" ] || [ "$(jq -r '.helm.ignoreMissingValueFiles // false' <<<"$s")" != true ] || continue
      args+=(-f "$f")
    done < <(jq -r '.helm.valueFiles[]?' <<<"$s")
    # Argo CD precedence: valueFiles < values/valuesObject < parameters
    f=$(mktemp "$LP_WORK/values-XXXXXX.yaml") || lp_die "cannot create a temporary file"
    jq -r 'if .helm.valuesObject then (.helm.valuesObject | tojson) else (.helm.values // "") end' <<<"$s" >"$f" \
      || lp_die "cannot write helm values for $origin"
    args+=(-f "$f")
    while IFS= read -r -d '' vf; do args+=("$vf"); done < <(jq --raw-output0 '.helm.parameters[]?
      | (if .forceString then "--set-string" else "--set" end), "\(.name)=\(.value | tostring | gsub(","; "\\,"))"' <<<"$s")
    _lp_helm "$p" "$(jq -r --arg n "$name" '.helm.releaseName // $n' <<<"$s")" "$ns" "$origin" "$origin" \
      "$origin source $((i + 1))" "${args[@]}"
  else
    local inc exc
    inc=$(jq -r '.directory.include // ""' <<<"$s") || lp_die "cannot read directory options of $origin"
    exc=$(jq -r '.directory.exclude // ""' <<<"$s") || lp_die "cannot read directory options of $origin"
    while IFS= read -r -d '' f; do
      if [ -n "$exc" ] && _lp_glob "$exc" "${f#"${p%/}"/}"; then continue; fi
      if [ -n "$inc" ] && ! _lp_glob "$inc" "${f#"${p%/}"/}"; then continue; fi
      _lp_objects "$origin" "$ns" <"$f"
    done \
      < <(find "$p" -mindepth 1 "${depth[@]}" -name '.*' -prune -o -type f \( -name '*.yaml' -o -name '*.yml' \) -print0 | sort -z)
  fi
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

# Argo CD objects once per kind, namespace and name, the first wins: an Application passed as a
# file and read again through a root Application is checked once. A file without a namespace
# gives way to the same object rendered with one (the root's destination).
# shellcheck disable=SC2016
LP_UNIQUE_ARGO='def argo: .apiVersion | startswith("argoproj.io/");
  def kn: [.kind, .metadata.name // ""];
  [.[] | select(argo and (.metadata.namespace // "") != "") | kn] as $named
  | map(select(argo and (.metadata.namespace // "") == "" and (kn | IN($named[])) | not))
  | reduce .[] as $o ({seen: {}, out: []};
  ($o | if (.apiVersion | startswith("argoproj.io/")) then [.kind, .metadata.namespace // "", .metadata.name // ""] | tojson
        else null end) as $k
  | if $k == null then .out += [$o] elif .seen[$k] then . else .seen[$k] = true | .out += [$o] end) | .out'

# render_inputs PATH... -> JSON array of objects on stdout
render_inputs() {
  local p app lines="" apps out
  for p in "$@"; do
    lines+=$(_lp_path "${p%/}") || exit 2
    lines+=$'\n'
  done
  lines=$(jq -cs "$LP_UNIQUE_ARGO | .[]" <<<"$lines") || lp_die "cannot collect objects"
  apps=$(jq -c 'select((.apiVersion | startswith("argoproj.io/")) and .kind == "Application")' <<<"$lines") \
    || lp_die "cannot list Applications"
  lines+=$'\n'
  while IFS= read -r app; do
    [ -n "$app" ] || continue
    lines+=$(_lp_app "$app") || exit 2
    lines+=$'\n'
  done <<<"$apps"
  out=$(jq -cs "$LP_UNIQUE_ARGO" <<<"$lines") || lp_die "cannot collect objects"
  [ "$out" != "[]" ] || lp_die "no Kubernetes objects found in $*"
  echo "$out"
}
