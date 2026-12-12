#!/usr/bin/env bash
# Downloads the CRDs listed in crds.txt to $LP_CHECK_CRDS (default <script dir>/crds),
# verifying each sha256 and keeping only the CustomResourceDefinition documents.
# Needs curl, sha256sum, yq.
set -euo pipefail
here=$(dirname "$(realpath "$0")")
out=${LP_CHECK_CRDS:-$here/crds}
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
mkdir -p "$out"
while read -r url sum; do
  curl -fsSL --retry 3 -o "$tmp" "$url"
  echo "$sum  $tmp" | sha256sum -c --quiet - || { echo "fetch-crds: sha256 mismatch for $url" >&2; exit 1; }
  yq 'select(.kind == "CustomResourceDefinition")' "$tmp" >"$out/${url##*/}"
  [ -s "$out/${url##*/}" ] || { echo "fetch-crds: no CRDs in $url" >&2; exit 1; }
done < <(grep -Ev '^[[:space:]]*(#|$)' "$here/crds.txt")
