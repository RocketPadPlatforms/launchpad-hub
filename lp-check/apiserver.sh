# shellcheck shell=bash disable=SC2154
# apiserver phase: server-side dry-runs every object as the tenant against a throwaway
# etcd + kube-apiserver loaded with the cluster's CRDs, policies, namespaces, LimitRange
# and tenant-admin role. Sourced by lp-check, whose EXIT trap calls lp_api_stop;
# uses $here and $policies from it.

LP_API_DIR="" LP_API_SERVER="" LP_API_PIDS=()

lp_api_stop() {
  if [ ${#LP_API_PIDS[@]} -gt 0 ]; then
    kill -KILL "${LP_API_PIDS[@]}" 2>/dev/null || true
    wait "${LP_API_PIDS[@]}" 2>/dev/null || true
    LP_API_PIDS=()
  fi
  [ -z "$LP_API_DIR" ] || rm -rf "$LP_API_DIR"
  return 0
}

# _lp_k admin|tenant KUBECTL_ARGS...
_lp_k() {
  local tok
  tok=$(cat "$LP_API_DIR/$1.token")
  shift
  KUBECONFIG="$LP_API_DIR/kubeconfig" kubectl --server "$LP_API_SERVER" --insecure-skip-tls-verify \
    --token "$tok" --cache-dir "$LP_API_DIR/cache" "$@"
}

# shortcut: a free port can be taken again before etcd/kube-apiserver bind it; retry the run if that happens
_lp_free_port() {
  local p
  while :; do
    p=$((20000 + RANDOM % 40000))
    (exec 3<>"/dev/tcp/127.0.0.1/$p") 2>/dev/null || { echo "$p"; return; }
  done
}

_lp_api_start() {
  local tenant=$1 d p1 p2 p3 end
  LP_API_DIR=$(mktemp -d) || lp_die "cannot create a temporary directory"
  d=$LP_API_DIR
  p1=$(_lp_free_port) p2=$(_lp_free_port) p3=${LP_CHECK_APISERVER_PORT:-$(_lp_free_port)}
  openssl genrsa -out "$d/sa.key" 2048 2>/dev/null || lp_die "openssl genrsa failed"
  { openssl rand -hex 16 >"$d/admin.token" && openssl rand -hex 16 >"$d/tenant.token"; } || lp_die "openssl rand failed"
  printf '%s,admin,admin,system:masters\n%s,system:serviceaccount:tenants:%s,%s,"system:serviceaccounts,system:serviceaccounts:tenants"\n' \
    "$(cat "$d/admin.token")" "$(cat "$d/tenant.token")" "$tenant" "$tenant" >"$d/tokens.csv"
  : >"$d/kubeconfig"
  etcd --data-dir "$d/etcd" --listen-client-urls "http://127.0.0.1:$p1" --advertise-client-urls "http://127.0.0.1:$p1" \
    --listen-peer-urls "http://127.0.0.1:$p2" >"$d/etcd.log" 2>&1 &
  LP_API_PIDS+=($!)
  kube-apiserver --etcd-servers "http://127.0.0.1:$p1" --cert-dir "$d/certs" --secure-port "$p3" --bind-address 127.0.0.1 \
    --token-auth-file "$d/tokens.csv" --authorization-mode RBAC --disable-admission-plugins ServiceAccount \
    --service-account-issuer https://lp-check --service-account-key-file "$d/sa.key" \
    --service-account-signing-key-file "$d/sa.key" --service-cluster-ip-range 10.96.0.0/16 \
    --runtime-config admissionregistration.k8s.io/v1=true --allow-privileged=true >"$d/apiserver.log" 2>&1 &
  LP_API_PIDS+=($!)
  LP_API_SERVER=https://127.0.0.1:$p3
  end=$((SECONDS + 60))
  while [ "$SECONDS" -lt "$end" ] && kill -0 "${LP_API_PIDS[1]}" 2>/dev/null; do
    [ "$(_lp_k admin get --raw /readyz --request-timeout 5s 2>/dev/null)" = ok ] && return 0
    sleep 0.5
  done
  { echo "lp-check: apiserver did not become ready, last log lines:"; tail -n 20 "$d/apiserver.log"; } >&2
  exit 2
}

# _lp_api_setup RULES_JSON CONFIG_JSON NAMESPACES_JSON
_lp_api_setup() {
  local crds=${LP_CHECK_CRDS:-$here/crds} probe end f out
  for f in "$crds"/*.yaml; do [ -f "$f" ] && break; done
  [ -f "$f" ] || lp_die "no CRDs in $crds (run lp-check/fetch-crds.sh)"
  _lp_k admin apply --server-side -f "$crds" >/dev/null || lp_die "cannot load the CRDs"
  _lp_k admin wait --for condition=Established crd --all --timeout 60s >/dev/null || lp_die "CRDs not established"
  _lp_k admin apply --server-side -f "$policies/$(jq -r .cluster <<<"$2")/policies.yaml" >/dev/null \
    || lp_die "cannot load the policies"
  jq -n --argjson rules "$1" --argjson cfg "$2" --argjson nss "$3" '
    {apiVersion: "v1", kind: "List", items: [
      ($rules.priorityClasses.allowed[] | {apiVersion: "scheduling.k8s.io/v1", kind: "PriorityClass", metadata: {name: .}, value: 0}),
      {apiVersion: "rbac.authorization.k8s.io/v1", kind: "ClusterRole", metadata: {name: "tenant-admin"}, rules: $rules.tenantAdminRules},
      ($nss[] |
        {apiVersion: "v1", kind: "Namespace",
         metadata: {name: ., labels: ({"capsule.clastix.io/tenant": $cfg.tenant} + $rules.namespaceLabels)}},
        {apiVersion: "v1", kind: "LimitRange", metadata: {name: "limits", namespace: .}, spec: $rules.limitRange},
        {apiVersion: "rbac.authorization.k8s.io/v1", kind: "RoleBinding", metadata: {name: "tenant-admin", namespace: .},
         roleRef: {apiGroup: "rbac.authorization.k8s.io", kind: "ClusterRole", name: "tenant-admin"},
         subjects: [{apiGroup: "rbac.authorization.k8s.io", kind: "User", name: "system:serviceaccount:tenants:\($cfg.tenant)"}]})
    ]}' | _lp_k admin apply --server-side -f - >/dev/null || lp_die "cannot create the tenant namespaces"
  # policies are enforced only once the apiserver has loaded them
  probe=$(jq -nc --arg ns "$(jq -r '.[0]' <<<"$3")" '{apiVersion: "policy/v1", kind: "PodDisruptionBudget",
    metadata: {name: "lp-check-probe", namespace: $ns}, spec: {maxUnavailable: 0, selector: {matchLabels: {app: "lp-check-probe"}}}}')
  end=$((SECONDS + 10))
  until ! out=$(_lp_k tenant apply --dry-run=server -f - <<<"$probe" 2>&1) && [[ $out == *ValidatingAdmissionPolicy* ]]; do
    [ "$SECONDS" -lt "$end" ] || lp_die "the policies did not become active: $out"
    sleep 0.5
  done
}

# objects -> {object, namespace, via, manifest} per dry-run: each object (Namespaces and
# Applications are checked statically) plus one Pod per workload template
# shellcheck disable=SC2016
LP_API_ITEMS_JQ='
def tmpl: if (.apiVersion | test("^(apps|batch)/")) | not then null
  elif .kind == "CronJob" then .spec.jobTemplate.spec.template
  elif .kind | IN("Deployment", "StatefulSet", "DaemonSet", "ReplicaSet", "Job") then .spec.template
  else null end;
.[] | select((.apiVersion == "v1" and .kind == "Namespace") or ((.apiVersion | startswith("argoproj.io/")) and .kind == "Application") | not)
| . as $o | {object: "\(.kind)/\(.metadata.name // "")", namespace: (.metadata.namespace // "")} as $id
# Capsule runs tenant pods in a user namespace
| ($id + {via: "", manifest: (if .apiVersion == "v1" and .kind == "Pod" then .spec.hostUsers //= false else . end)}),
  (tmpl | objects | $id + {via: "pod template: ", manifest: {apiVersion: "v1", kind: "Pod",
    metadata: ((.metadata // {}) + {name: ("\($o.kind)-\($o.metadata.name)" | ascii_downcase), namespace: $o.metadata.namespace}),
    spec: (.spec | .hostUsers //= false)}})
'

# kubectl error ($err) for item ($item) -> finding
# shellcheck disable=SC2016
LP_API_FINDING_JQ='
($err | split("\n") | map(select(. != "" and (startswith("Warning:") | not))) | join("; ")) as $raw
| ($raw | sub("^Error from server \\([A-Za-z]+\\): (error when [a-z]+ \"STDIN\": )?"; "")) as $m
| (if ($raw | test("ValidatingAdmissionPolicy .[^ ]+. with binding")) then
     ($raw | capture("ValidatingAdmissionPolicy .(?<n>[^ ]+). with binding") | .n) as $n
     | {source: $n, message: ($m | sub("^.*denied request: "; "")),
        doc: (if ($n | test("route")) then "exposing-apps.md" elif ($n | test("pvc")) then "storage.md"
              elif ($n | test("secret")) then "secrets.md" else "workload-requirements.md" end)}
   elif ($raw | test("violates PodSecurity")) then
     {source: "PodSecurity", message: ($m | sub("^.*(?<v>violates PodSecurity)"; "\(.v)")), doc: "workload-requirements.md"}
   elif ($raw | test("limit to request ratio|usage per (Container|Pod) is")) then
     {source: "LimitRange", message: ($m | sub("^.* is forbidden: "; "")), doc: "workload-requirements.md"}
   elif ($raw | test("is forbidden: User ")) then
     {source: "RBAC", message: "kind not allowed for tenants", doc: "workload-requirements.md"}
   elif ($raw | test("no matches for kind|the server doesn.t have a resource type|could not find the requested resource")) then
     {source: "kinds", message: "kind not available for tenants", doc: "workload-requirements.md"}
   elif ($raw | test("is invalid|strict decoding error|unknown field|error validating|BadRequest")) then
     {source: "schema", message: $m, doc: "workload-requirements.md"}
   else
     {source: "unknown", message: (if $m == "" then "dry-run failed without a message" else $m end), doc: "workload-requirements.md"}
   end) as $f
| {level: "FAIL", object: $item.object, namespace: $item.namespace, message: "\($item.via)\($f.message)", source: $f.source, doc: $f.doc}
'

# apiserver_checks OBJECTS_JSON RULES_JSON CONFIG_JSON -> findings as JSON lines
apiserver_checks() {
  local nss items item err
  command -v etcd kube-apiserver kubectl openssl >/dev/null \
    || lp_die "the apiserver phase needs etcd, kube-apiserver, kubectl and openssl on PATH"
  nss=$(jq -c --argjson cfg "$3" '[$cfg.namespace, (.[].metadata.namespace // empty)] | unique' <<<"$1") \
    || lp_die "cannot list namespaces"
  items=$(jq -c "$LP_API_ITEMS_JQ" <<<"$1") || lp_die "cannot prepare the dry-run"
  _lp_api_start "$(jq -r .tenant <<<"$3")"
  _lp_api_setup "$2" "$3" "$nss"
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    err=$(jq -c .manifest <<<"$item" | _lp_k tenant apply --dry-run=server -f - 2>&1 >/dev/null) && continue
    jq -nc --arg err "$err" --argjson item "$item" "$LP_API_FINDING_JQ" || lp_die "cannot classify a dry-run error"
  done <<<"$items"
}
