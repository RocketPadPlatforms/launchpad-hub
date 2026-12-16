#!/usr/bin/env bash
# Starter integration tests. Needs helm, jq, and lp-check/lp-check (default) or LP_CHECK_IMAGE.
# Usage: starters/test.sh
# LP_CHECK_IMAGE: docker image name; when set, each lp-check call runs in a container with
#   --read-only --tmpfs /tmp, mounting only the rendered file's directory read-only.
set -uo pipefail
cd "$(dirname "$0")/.."
failed=0

result() { # result NAME OK DETAILS
  if [ "$2" = true ]; then echo "ok   $1"; else echo "FAIL $1"; sed 's/^/     /' <<<"$3"; failed=1; fi
}

# _lp_check FILE LP_ARGS...: run lp-check on FILE, using docker when LP_CHECK_IMAGE is set.
# The directory holding FILE is mounted read-only at the same path; file must be readable by
# the container user (uid 65532), so the caller must chmod the dir/file accordingly.
_lp_check() {
  local file=$1; shift
  if [ -n "${LP_CHECK_IMAGE:-}" ]; then
    local dir
    dir=$(dirname "$(realpath "$file")")
    docker run --rm --read-only --tmpfs /tmp \
      -v "$dir:$dir:ro" \
      "$LP_CHECK_IMAGE" "$@" "$file"
  else
    "$PWD/lp-check/lp-check" "$@" "$file"
  fi
}

# scase NAME STARTER EXPECTED_EXIT EXPECTED_SUBSTRING [--set k=v ...]
# Creates a chart from the starter, renders it with helm template, runs lp-check, checks exit and output.
scase() {
  local name=$1 starter=$2 want_exit=$3 want=$4
  shift 4
  local extra_set=() extra_lp=()
  # split remaining args into --set (helm) and --domain (lp-check)
  while [ $# -gt 0 ]; do
    case $1 in
      --domain) extra_lp+=(--domain "$2"); shift 2 ;;
      *) extra_set+=("$1"); shift ;;
    esac
  done

  local tmpdir rc out ok=false
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN

  helm create "$tmpdir/demo" --starter "$PWD/starters/$starter" >/dev/null 2>&1 \
    || { result "$name" false "helm create failed"; return; }

  local rendered="$tmpdir/rendered.yaml"
  helm template demo "$tmpdir/demo" -n "acme-demo" \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    "${extra_set[@]}" >"$rendered" 2>&1 \
    || { result "$name" false "helm template failed: $(cat "$rendered")"; return; }

  # Make the dir and file readable by the container user when running via docker.
  [ -z "${LP_CHECK_IMAGE:-}" ] || { chmod 755 "$tmpdir" && chmod 644 "$rendered"; }

  rc=0
  out=$(_lp_check "$rendered" --tenant acme --app-domain helium.app.rpp.gmbh \
    "${extra_lp[@]}" 2>&1) || rc=$?

  [ "$rc" = "$want_exit" ] && grep -qF -- "$want" <<<"$out" && ok=true
  result "$name" "$ok" "exit $rc (want $want_exit), want \"$want\""$'\n'"$out"
}

# web_no_forbidden_files: created chart has no ingress.yaml, tests/, NOTES.txt
_no_forbidden_files() {
  local tmpdir ok=true msgs=""
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web" >/dev/null 2>&1 \
    || { result web_no_forbidden_files false "helm create failed"; return; }
  [ ! -f "$tmpdir/demo/templates/ingress.yaml" ] \
    || { msgs+="templates/ingress.yaml exists"$'\n'; ok=false; }
  [ ! -d "$tmpdir/demo/templates/tests" ] \
    || { msgs+="templates/tests/ exists"$'\n'; ok=false; }
  [ ! -f "$tmpdir/demo/templates/NOTES.txt" ] \
    || { msgs+="templates/NOTES.txt exists"$'\n'; ok=false; }
  result web_no_forbidden_files "$ok" "$msgs"
}

# web_deterministic: two renders of the same chart are byte-identical
_deterministic() {
  local tmpdir ok=false
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web" >/dev/null 2>&1 \
    || { result web_deterministic false "helm create failed"; return; }
  local out1 out2
  out1=$(helm template demo "$tmpdir/demo" -n acme-demo --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh 2>&1)
  out2=$(helm template demo "$tmpdir/demo" -n acme-demo --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh 2>&1)
  [ "$out1" = "$out2" ] && ok=true
  result web_deterministic "$ok" "renders differ"
}

scase web_default  web 0 "0 FAIL"
scase web_hpa      web 0 "0 FAIL"  --set autoscaling.enabled=true
scase web_pdb      web 0 "0 FAIL"  --set podDisruptionBudget.enabled=true --set replicaCount=2
scase web_route_custom_domain web 0 "0 FAIL" \
  --set 'httpRoute.hostnames[0]=shop.acme.example' \
  --domain shop.acme.example

_no_forbidden_files
_deterministic

scase stateful_default web-stateful 0 "0 FAIL"
scase stateful_pvc     web-stateful 0 "0 FAIL" --set persistence.enabled=true
scase stateful_postgres web-stateful 0 "0 FAIL" \
  --set postgres.enabled=true --set postgres.existingSecret=web-db
scase stateful_backup  web-stateful 0 "0 FAIL" \
  --set postgres.enabled=true --set postgres.existingSecret=web-db \
  --set postgres.backup.enabled=true --set postgres.backup.s3Secret=web-backup-s3 \
  --set 'postgres.backup.destinationPath=s3://bucket/web' \
  --set 'postgres.backup.endpointURL=https://s3.example.org'
# stateful_all_on_fits_quota: all features on, no quota-estimate WARN, 0 FAIL
_stateful_all_on_fits_quota() {
  local tmpdir rc out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_all_on_fits_quota false "helm create failed"; return; }
  local rendered="$tmpdir/rendered.yaml"
  helm template demo "$tmpdir/demo" -n "acme-demo" \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set persistence.enabled=true \
    --set postgres.enabled=true --set postgres.existingSecret=web-db \
    --set postgres.backup.enabled=true --set postgres.backup.s3Secret=web-backup-s3 \
    --set 'postgres.backup.destinationPath=s3://bucket/web' \
    --set 'postgres.backup.endpointURL=https://s3.example.org' >"$rendered" 2>&1 \
    || { result stateful_all_on_fits_quota false "helm template failed: $(cat "$rendered")"; return; }
  [ -z "${LP_CHECK_IMAGE:-}" ] || { chmod 755 "$tmpdir" && chmod 644 "$rendered"; }
  rc=0
  out=$(_lp_check "$rendered" --tenant acme --app-domain helium.app.rpp.gmbh 2>&1) || rc=$?
  local ok=false msgs=""
  if [ "$rc" -ne 0 ]; then msgs+="exit $rc (want 0)"$'\n'; fi
  if ! grep -qF "0 FAIL" <<<"$out"; then msgs+="want \"0 FAIL\" in output"$'\n'; fi
  if grep -qF "quota-estimate" <<<"$out"; then msgs+="unexpected quota-estimate WARN"$'\n'; fi
  [ -z "$msgs" ] && ok=true
  result stateful_all_on_fits_quota "$ok" "$msgs$out"
}
_stateful_all_on_fits_quota

# helm template must fail when autoscaling and persistence are both on
_stateful_hpa_and_pvc() {
  local tmpdir rc out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_hpa_and_pvc false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set autoscaling.enabled=true --set persistence.enabled=true 2>&1); rc=$?
  local ok=false
  [ "$rc" -ne 0 ] && grep -qF "autoscaling cannot be combined with persistence" <<<"$out" && ok=true
  result stateful_hpa_and_pvc "$ok" "exit $rc, output: $out"
}
_stateful_hpa_and_pvc

# helm template must fail when postgres.enabled without existingSecret
_stateful_postgres_needs_secret() {
  local tmpdir rc out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_postgres_needs_secret false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set postgres.enabled=true 2>&1); rc=$?
  local ok=false
  [ "$rc" -ne 0 ] && grep -qF "postgres.existingSecret is required" <<<"$out" && ok=true
  result stateful_postgres_needs_secret "$ok" "exit $rc, output: $out"
}
_stateful_postgres_needs_secret

# stateful_no_pdb_at_one_replica: PDB must not be rendered when replicaCount=1
_stateful_no_pdb_at_one_replica() {
  local tmpdir out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_no_pdb_at_one_replica false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set podDisruptionBudget.enabled=true 2>&1)
  local ok=false
  grep -qF "PodDisruptionBudget" <<<"$out" \
    && { result stateful_no_pdb_at_one_replica false "PodDisruptionBudget rendered at replicaCount=1"; return; }
  ok=true
  result stateful_no_pdb_at_one_replica "$ok" ""
}
_stateful_no_pdb_at_one_replica

# stateful_pvc_needs_one_replica: persistence with replicaCount > 1 must fail
_stateful_pvc_needs_one_replica() {
  local tmpdir rc out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_pvc_needs_one_replica false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set persistence.enabled=true --set replicaCount=2 2>&1); rc=$?
  local ok=false
  [ "$rc" -ne 0 ] && grep -qF "persistence requires replicaCount 1" <<<"$out" && ok=true
  result stateful_pvc_needs_one_replica "$ok" "exit $rc, output: $out"
}
_stateful_pvc_needs_one_replica

# stateful_backup_needs_s3secret: backup.enabled without s3Secret must fail
_stateful_backup_needs_s3secret() {
  local tmpdir rc out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_backup_needs_s3secret false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set postgres.enabled=true --set postgres.existingSecret=web-db \
    --set postgres.backup.enabled=true \
    --set 'postgres.backup.destinationPath=s3://bucket/web' 2>&1); rc=$?
  local ok=false
  [ "$rc" -ne 0 ] && grep -qF "postgres.backup.s3Secret is required" <<<"$out" && ok=true
  result stateful_backup_needs_s3secret "$ok" "exit $rc, output: $out"
}
_stateful_backup_needs_s3secret

# web_env_rendered: env[0] appears in the rendered Deployment
_web_env_rendered() {
  local tmpdir out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web" >/dev/null 2>&1 \
    || { result web_env_rendered false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set env[0].name=LOG_LEVEL --set env[0].value=info 2>&1)
  local ok=false
  grep -qF "LOG_LEVEL" <<<"$out" && ok=true
  result web_env_rendered "$ok" "LOG_LEVEL not found in rendered output"
}
_web_env_rendered

# stateful_postgres_host_override: postgres.host overrides PGHOST, exactly one PGHOST entry
_stateful_postgres_host_override() {
  local tmpdir out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web-stateful" >/dev/null 2>&1 \
    || { result stateful_postgres_host_override false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme --set appDomain=helium.app.rpp.gmbh \
    --set postgres.enabled=true --set postgres.existingSecret=web-db \
    --set postgres.host=web-db-restored-rw 2>&1)
  local ok=false
  local pghost_count pghost_val
  pghost_count=$(grep -c 'name: PGHOST' <<<"$out" || true)
  pghost_val=$(grep -A1 'name: PGHOST' <<<"$out" | grep 'value:' | sed 's/.*value: *//' | tr -d ' ' || true)
  [ "$pghost_count" -eq 1 ] && [ "$pghost_val" = "web-db-restored-rw" ] && ok=true
  result stateful_postgres_host_override "$ok" "pghost_count=$pghost_count pghost_val=$pghost_val"
}
_stateful_postgres_host_override

# web_needs_app_domain: render without appDomain must fail when hostnames is empty
_web_needs_app_domain() {
  local tmpdir rc out
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' RETURN
  helm create "$tmpdir/demo" --starter "$PWD/starters/web" >/dev/null 2>&1 \
    || { result web_needs_app_domain false "helm create failed"; return; }
  out=$(helm template demo "$tmpdir/demo" -n acme-demo \
    --kube-version 1.36.6 \
    --set tenant=acme 2>&1); rc=$?
  local ok=false
  [ "$rc" -ne 0 ] && grep -qF "appDomain is required" <<<"$out" && ok=true
  result web_needs_app_domain "$ok" "exit $rc, output: $out"
}
_web_needs_app_domain


exit $failed
