#!/usr/bin/env bash
# lp-check regression tests. Needs helm, yq, jq, kubectl, kube-apiserver, etcd, openssl on PATH
# and the CRDs from fetch-crds.sh.
set -uo pipefail
cd "$(dirname "$0")" || exit 2
failed=0
keys=$(mktemp -d)
repos=$(mktemp -d)
TMPDIR=$(mktemp -d)
export TMPDIR GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
trap 'rm -rf "$TMPDIR" "$keys" "$repos"' EXIT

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

# Argo CD Applications: fixture git repos with file:// URLs, placeholders filled in
fill() { # fill FILE SELF_URL
  sed -e "s|@CHART_URL@|$chart_url|g" -e "s|@CHART_REV@|$chart_rev|g" -e "s|@TENANT_URL@|$tenant_url|g" \
    -e "s|@PLAIN_URL@|$plain_url|g" \
    -e "s|@SELF_URL@|$2|g" "$1"
}
mkrepo() { # mkrepo NAME DIR... -> git repo $repos/NAME.git with the DIRs' files, later ones win
  local r=$repos/$1.git f
  shift
  mkdir -p "$r"
  for f in "$@"; do cp -r "$f"/. "$r"; done
  while IFS= read -r f; do fill "$f" "file://$r" >"$f.tmp" && mv "$f.tmp" "$f"; done < <(find "$r" -name '*.yaml')
  { git -C "$r" init -q -b main && git -C "$r" add -A \
      && git -C "$r" -c user.name=lp-check -c user.email=lp-check@example.invalid commit -qm fixture; } >/dev/null \
    || { echo "cannot build fixture repo $r" >&2; exit 2; }
}
chart_url="" chart_rev="" tenant_url="" plain_url=""
mkrepo web fixtures/apps/chart
mkrepo plain fixtures/apps/plain
plain_url=file://$repos/plain.git
chart_url=file://$repos/web.git chart_rev=$(git -C "$repos/web.git" rev-parse HEAD)
mkrepo tenant fixtures/apps/tenant
mkrepo tenant-small fixtures/apps/tenant fixtures/apps/tenant-small
tenant_url=file://$repos/tenant.git small_url=file://$repos/tenant-small.git
mkdir "$repos/cases"
for f in fixtures/apps/cases/*.yaml; do fill "$f" "" >"$repos/cases/${f##*/}"; done
for i in $(seq 21); do sed "s/@N@/$i/g" "$repos/cases/count-app.yaml"; echo ---; done >"$repos/cases/count.yaml"
c=$repos/cases

acase app_multisource_values  0 "0 FAIL"            -- --self-repo "$tenant_url" --repo "$chart_url" --repo "$tenant_url" \
  "$repos/tenant.git/apps/web/application.yaml"
acase app_values_applied      1 "[LimitRange]"      -- --self-repo "$small_url" --repo "$chart_url" --repo "$small_url" \
  "$repos/tenant-small.git/apps/web/application.yaml"
acase app_directory_source    0 "0 FAIL"            -- --self-repo "$tenant_url" --repo "$tenant_url" \
  "$repos/tenant.git/apps/web-secrets/application.yaml"
# without --self-repo the source is cloned at main; its extra manifest is read
tcase app_directory_rendered  1 "[service-type]"    -- "$repos/tenant-small.git/apps/web-secrets/application.yaml"
tcase appset_kind             1 "[app-kind]"        -- "$c/appset.yaml"
tcase app_wrong_project       1 "[app-project]"     -- "$c/wrong-project.yaml"
tcase app_wrong_namespace     1 "[app-namespace]"   -- "$c/wrong-namespace.yaml"
tcase app_wrong_destination   1 "[app-destination]" -- "$c/wrong-destination.yaml"
tcase app_operation_refused   1 "[tenant-applications]" -- "$c/operation.yaml"
tcase object_in_app_namespace_fails 1 "[app-destination]" -- fixtures/bad/app-namespace-object.yaml
# a filter that matches nothing only WARNs, so the root cases also assert that something was rendered
rendered() { grep -qF "renders no objects" <<<"$last_out" && result "$1_rendered" false "$last_out"; }
tcase root_destination_ok     0 "0 FAIL"            -- "$c/root-dest.yaml"
rendered root_destination_ok
# Argo CD would apply the values and manifests next to the Application files into tenants-acme
tcase root_without_include_fails 1 "[app-destination]" -- "$c/root-no-include.yaml"
tcase root_include_braces     0 "0 FAIL"            -- "$c/root-braces.yaml"
rendered root_include_braces
tcase root_exclude            0 "0 FAIL"            -- "$c/root-exclude.yaml"
rendered root_exclude
tcase root_child_without_namespace 0 "0 FAIL"       -- "$c/root-nons.yaml"
rendered root_child_without_namespace
# patterns match the path below the source path, also when the path ends in /
tcase root_path_trailing_slash 0 "0 FAIL"           -- "$c/root-slash.yaml"
rendered root_path_trailing_slash
# like Argo CD's glob: bash extglob syntax is literal
tcase root_extglob_literal    0 "renders no objects" -- "$c/root-extglob.yaml"
# the child file has no namespace; read again through the root it is the same Application
tcase root_with_child_file    1 "[service-type]"    -- "$c/root-nons.yaml" "$repos/tenant.git/more/api/application.yaml"
grep -qF "[app-namespace]" <<<"$last_out" && result root_with_child_file_once false "$last_out"
tcase duplicate_apps_once     1 "[app-project]"     -- "$c/wrong-project.yaml" "$c/wrong-project.yaml"
[ "$(grep -cF "[app-project]" <<<"$last_out")" = 1 ] || result duplicate_apps_once_count false "$last_out"
tcase app_oci_source          1 "[app-source]"      -- --repo "$chart_url" "$c/oci.yaml"
tcase app_unlisted_repo       1 "[app-source]"      -- --repo "$tenant_url" "$c/unlisted.yaml"
tcase app_count               1 "[app-count]"       -- "$c/count.yaml"
tcase private_repo_without_token_warns 0 "skipped, no access" -- "$c/private.yaml"
# the other source is still rendered and checked
LAUNCHPAD_REPO_TOKEN="" tcase private_repo_other_sources 1 "[priority-class]" -- "$c/private-priority.yaml"
# a token never shows up in the output
LAUNCHPAD_REPO_TOKEN=lp-check-secret-token tcase token_not_printed 0 "skipped, no access" -- "$c/private.yaml"
b64=$(printf x-access-token:lp-check-secret-token | base64 -w0)
grep -qF -e lp-check-secret-token -e "$b64" <<<"$last_out" && result token_not_printed_clean false "$last_out"
tcase app_no_path_is_root     1 "[service-type]"    -- "$c/no-path.yaml"
tcase app_revision_not_found  1 "revision does-not-exist not found in" -- "$c/bad-rev.yaml"
grep -qF "no access" <<<"$last_out" && result app_revision_not_found_no_warn false "$last_out"
tcase app_source_no_objects   0 "source 1 renders no objects" -- "$c/no-objects.yaml"
tcase app_plugin_source       0 "not rendered (plugin)"  -- "$c/plugin.yaml"
tcase app_jsonnet_source      0 "not rendered (jsonnet)" -- "$c/jsonnet.yaml"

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
# same range as _lp_free_port in apiserver.sh: below the ephemeral ports
read -r hi _ </proc/sys/net/ipv4/ip_local_port_range 2>/dev/null || hi=32768
[[ $hi =~ ^[0-9]+$ ]] && [ "$hi" -gt 11000 ] || hi=32768
port=$((10000 + RANDOM % (hi - 10000)))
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
# token_github_only: a clone from another https host is sent without the token header
sed "s|$plain_url|https://127.0.0.1:$port/acme.git|" "$c/no-path.yaml" >"$c/https.yaml"
LAUNCHPAD_REPO_TOKEN=lp-check-secret-token GIT_SSL_NO_VERIFY=1 GIT_TRACE_CURL=$keys/trace GIT_TRACE_CURL_NO_DATA=1 \
  tcase token_github_only     0 "skipped, no access" -- "$c/https.yaml"
ok=false
grep -q 'Send header: GET' "$keys/trace" && ! grep -qi 'authorization' "$keys/trace" && ok=true
result token_github_only_trace "$ok" "requests sent: $(grep -c 'Send header: GET' "$keys/trace"), authorization lines: $(grep -ci 'authorization' "$keys/trace")"
# and github.com does get it (git redacts the value in traces); needs network, else skipped
LAUNCHPAD_REPO_TOKEN=lp-check-secret-token GIT_TRACE_CURL=$keys/trace-gh GIT_TRACE_CURL_NO_DATA=1 \
  ./lp-check --no-apiserver --tenant acme "$c/private.yaml" >/dev/null 2>&1
if grep -q 'Send header: GET' "$keys/trace-gh" 2>/dev/null; then
  ok=false
  grep -q 'Send header: Authorization: Basic <redacted>' "$keys/trace-gh" && ok=true
  result token_sent_to_github "$ok" "no redacted Authorization header in the github.com requests"
else
  echo "skip token_sent_to_github (no network)"
fi
kill "$holder"
wait "$holder" 2>/dev/null
[ -z "$(stray)" ] || result apiserver_fail_cleanup false "$(stray)"

exit $failed
