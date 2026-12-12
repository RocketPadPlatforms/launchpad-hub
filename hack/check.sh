#!/usr/bin/env bash
# Offline checks: validates repo config and asserts on the result.
set -euo pipefail
cd "$(dirname "$0")/.."
failed=0
assert() { if [ "$(jq -r "$3" <<<"$2" 2>/dev/null)" = true ]; then echo "ok   $1"; else echo "FAIL $1"; failed=1; fi; }

rp_cfg=$(jq -c '.' release-please-config.json)
assert "release: plain vX.Y.Z tags" "$rp_cfg" \
  '.packages["."]["include-component-in-tag"] == false and .packages["."]["release-type"] == "simple"'

exit $failed
