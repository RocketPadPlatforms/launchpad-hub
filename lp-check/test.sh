#!/usr/bin/env bash
# lp-check regression tests (static phase). Needs helm, yq, jq on PATH.
set -uo pipefail
cd "$(dirname "$0")"
failed=0

# tcase NAME EXPECTED_EXIT EXPECTED_SUBSTRING -- LPCHECK_ARGS...
# ("case" is a bash keyword, hence the name)
tcase() {
  local name=$1 want_exit=$2 want=$3 out rc
  shift 4
  out=$(./lp-check --no-apiserver --tenant acme --app-domain helium.app.rpp.gmbh \
    --domain shop.acme.example "$@" 2>&1)
  rc=$?
  if [ "$rc" = "$want_exit" ] && grep -qF -- "$want" <<<"$out"; then
    echo "ok   $name"
  else
    echo "FAIL $name (exit $rc, want $want_exit and \"$want\")"
    sed 's/^/     /' <<<"$out"
    failed=1
  fi
}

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

exit $failed
