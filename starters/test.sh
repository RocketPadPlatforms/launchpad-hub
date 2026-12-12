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

exit $failed
