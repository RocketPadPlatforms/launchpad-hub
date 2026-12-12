#!/usr/bin/env bash
# lp-check regression tests. Needs helm, yq, jq, kubectl, kube-apiserver, etcd, openssl on PATH
# and the CRDs from fetch-crds.sh.
set -uo pipefail
cd "$(dirname "$0")" || exit 2
failed=0
keys=$(mktemp -d)
TMPDIR=$(mktemp -d)
export TMPDIR
trap 'rm -rf "$TMPDIR" "$keys"' EXIT

result() { # result NAME OK DETAILS
  if [ "$2" = true ]; then echo "ok   $1"; else echo "FAIL $1"; sed 's/^/     /' <<<"$3"; failed=1; fi
}

# tcase NAME EXPECTED_EXIT EXPECTED_SUBSTRING -- LPCHECK_ARGS...  (static phase only)
# acase: the same with the apiserver phase
# ("case" is a bash keyword, hence the name)
_case() {
  local mode=$1 name=$2 want_exit=$3 want=$4 out rc ok=false
  shift 5
  out=$(./lp-check ${mode:+"$mode"} --tenant acme --app-domain helium.app.rpp.gmbh \
    --domain shop.acme.example "$@" 2>&1)
  rc=$?
  last_out=$out
  [ "$rc" = "$want_exit" ] && grep -qF -- "$want" <<<"$out" && ok=true
  result "$name" "$ok" "exit $rc, want $want_exit and \"$want\""$'\n'"$out"
}
tcase() { _case --no-apiserver "$@"; }
acase() { _case "" "$@"; }

tcase good_web                0 "0 FAIL"            -- fixtures/good/web.yaml
tcase blacklisted_kind        1 "[kinds]"           -- fixtures/bad/networkpolicy.yaml
tcase service_loadbalancer    1 "[service-type]"    -- fixtures/bad/service-lb.yaml
tcase service_externalips     1 "[service-type]"    -- fixtures/bad/service-externalips.yaml
tcase priority_class          1 "[priority-class]"  -- fixtures/bad/priorityclass.yaml
tcase route_foreign_host      1 "[route-host]"      -- fixtures/bad/route-host.yaml
tcase route_custom_domain_ok  0 "0 FAIL"            -- fixtures/good/route-domain.yaml
tcase route_wrong_parent      1 "[route-parent]"    -- fixtures/bad/route-parent.yaml
tcase foreign_namespace_fails 1 "[app-destination]" -- fixtures/bad/foreign-ns.yaml
tcase chart_random            1 "[determinism]"     -- fixtures/charts/random
tcase chart_lookup            0 "[lookup]"          -- fixtures/charts/lookup
tcase chart_with_values       0 "0 FAIL"            -- fixtures/charts/ok --values fixtures/charts/ok-values.yaml
tcase quota_estimate          0 "[quota-estimate]"  -- fixtures/bad/too-big.yaml
tcase odd_yaml_inputs         0 "0 FAIL"            -- fixtures/odd
tcase bad_yaml_tool_error     2 "cannot parse YAML" -- fixtures/broken/bad-yaml.yaml
tcase empty_input             2 "no Kubernetes objects" -- fixtures/odd/empty.yaml
tcase sidecar_sum             0 "limits.cpu: these inputs alone need about 4.8" -- fixtures/bad/sidecar.yaml
tcase bare_pod_counted_once   0 "0 FAIL, 0 WARN"    -- fixtures/good/bare-pod.yaml

acase good_web_apiserver      0 "0 FAIL"                      -- fixtures/good/web.yaml
acase pss_template            1 "[PodSecurity]"               -- fixtures/bad/privilege-escalation.yaml
acase memory_ratio            1 "[LimitRange]"                -- fixtures/bad/memory-ratio.yaml
acase uid_range               1 "[tenant-pod-"                -- fixtures/bad/uid.yaml
acase pdb_no_drain            1 "[tenant-pdb-no-drain-block]" -- fixtures/bad/pdb.yaml
acase pvc_rwx                 1 "[tenant-pvc-access]"         -- fixtures/bad/pvc-rwx.yaml
acase route_regex             1 "[tenant-httproute-no-regex]" -- fixtures/bad/route-regex.yaml
acase sealedsecret_cluster    1 "[tenant-"                    -- fixtures/bad/sealedsecret-cluster-wide.yaml
acase clusterrole_rbac        1 "[RBAC]"                      -- fixtures/bad/clusterrole.yaml
acase crd_schema              1 "[schema]"                    -- fixtures/bad/cnpg-typo.yaml
acase unknown_kind            1 "[kinds]"                     -- fixtures/bad/unknown-kind.yaml
acase namespace_defaulting    0 "0 FAIL"                      -- fixtures/good/no-namespace.yaml --namespace acme-web
acase role_binding_same_input 0 "0 FAIL"                      -- fixtures/good/role-binding.yaml
acase generate_name           1 "metadata.name required (generateName is not supported by Argo CD apply)" -- fixtures/bad/generate-name.yaml
grep -q 'null' <<<"$last_out" && result generate_name_no_null false "$last_out"

# no_stray_processes: nothing survives the runs above, nor a SIGTERM mid-run
stray() { pgrep -fa "kube-apiserver --etcd-servers http://127.0.0.1:[0-9]+ --cert-dir $TMPDIR/|etcd --data-dir $TMPDIR/"; }
leftover=$(stray)
./lp-check --tenant acme fixtures/good/web.yaml >/dev/null 2>&1 &
pid=$!
started=""
for _ in $(seq 120); do started=$(stray | grep kube-apiserver) && break; sleep 0.5; done
kill -TERM "$pid"
wait "$pid"
after=$(stray)
ok=false
[ -z "$leftover" ] && [ -n "$started" ] && [ -z "$after" ] && [ -z "$(ls -A "$TMPDIR")" ] && ok=true
result no_stray_processes "$ok" "before: ${leftover:-none}; apiserver seen: ${started:+yes}; after: ${after:-none}; left in TMPDIR: $(ls -A "$TMPDIR")"

# apiserver_fail: the secure port is already taken
openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=lp-check -days 1 \
  -keyout "$keys/key" -out "$keys/crt" 2>/dev/null
port=$((20000 + RANDOM % 40000))
openssl s_server -www -accept "127.0.0.1:$port" -cert "$keys/crt" -key "$keys/key" >/dev/null 2>&1 </dev/null &
holder=$!
for _ in $(seq 50); do (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break; sleep 0.2; done
export LP_CHECK_APISERVER_PORT=$port
acase apiserver_fail          2 "apiserver"                   -- fixtures/good/web.yaml
unset LP_CHECK_APISERVER_PORT
# the apiserver log must not show the host's addresses
ips=$(grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' <<<"$last_out" | grep -vE '^(127\.|192\.0\.2\.|198\.51\.100\.)')
ok=false
[ -z "$ips" ] && ok=true
result apiserver_fail_no_host_ip "$ok" "addresses in the output: $ips"
kill "$holder"
wait "$holder" 2>/dev/null
[ -z "$(stray)" ] || result apiserver_fail_cleanup false "$(stray)"

exit $failed
