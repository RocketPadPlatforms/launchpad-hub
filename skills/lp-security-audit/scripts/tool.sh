#!/usr/bin/env bash
# Print the path of a usable binary for the lp-security-audit skill.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: bash tool.sh <name>
       bash tool.sh --state-dir

Print the absolute path of a usable <name> binary on stdout.
Order: PATH, then Nix if it is installed (optional), then a release
download (trivy, gitleaks, jq, hadolint only). Nothing is installed
system-wide.

Names: trivy gitleaks jq hadolint semgrep zizmor helm yq

Downloads take the newest stable release that is at least 7 days old
(override: LP_AUDIT_MIN_RELEASE_AGE_DAYS), check its SHA256 against the
release's checksums file and keep it, with its hash, in the state dir.
A kept binary is used again only if its hash still matches.

--state-dir prints the state dir for downloaded tools and the Trivy
cache: ${XDG_CACHE_HOME:-$HOME/.cache}/lp-security-audit, created with
mode 700. It is refused if it is not owned by the current user or is
writable by group or others.

Exit codes: 0 found, 1 not available (reason and install hint on stderr),
2 unknown name or unsafe state dir.
Example: "$(bash tool.sh trivy)" --version
EOF
}

die() {
  echo "tool.sh: $*" >&2
  exit 1
}

# Print the state dir after checking that only the current user can write it.
state_dir() {
  local d=${XDG_CACHE_HOME:-$HOME/.cache}/lp-security-audit
  mkdir -p "$(dirname "$d")"
  [ -e "$d" ] || mkdir -m 700 "$d" || { echo "tool.sh: cannot create state dir $d" >&2; exit 2; }
  if [ -L "$d" ] || [ ! -d "$d" ] || [ ! -O "$d" ]; then
    echo "tool.sh: refusing state dir $d: not a directory owned by $(id -un)" >&2
    exit 2
  fi
  if [ -n "$(find "$d" -maxdepth 0 \( -perm -020 -o -perm -002 \))" ]; then
    echo "tool.sh: refusing state dir $d: writable by group or others (fix: chmod 700 '$d')" >&2
    exit 2
  fi
  echo "$d"
}

sha256() {
  if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

[ $# -eq 1 ] || { usage >&2; exit 2; }
name=$1
case $name in
  -h | --help) usage; exit 0 ;;
  --state-dir) state_dir; exit 0 ;;
  trivy | gitleaks | jq | hadolint | semgrep | zizmor) attr=$name ;;
  yq) attr=yq-go ;;
  helm) attr=kubernetes-helm ;;
  *) echo "tool.sh: unknown name '$name'" >&2; usage >&2; exit 2 ;;
esac

if path=$(command -v "$name"); then
  echo "$path"
  exit 0
fi

# Optional: use Nix only when it is already installed.
if nix_bin=$(command -v nix); then
  if out=$("$nix_bin" --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths "nixpkgs#$attr" 2>/dev/null) &&
    [ -x "${out%%$'\n'*}/bin/$name" ]; then
    echo "${out%%$'\n'*}/bin/$name"
    exit 0
  fi
fi

case $name in
  trivy) repo=aquasecurity/trivy prefix=v ;;
  gitleaks) repo=gitleaks/gitleaks prefix=v ;;
  jq) repo=jqlang/jq prefix=jq- ;;
  hadolint) repo=hadolint/hadolint prefix=v ;;
  semgrep | zizmor) die "$name not on PATH; ask the human to install it (e.g. 'pipx install $name') or list it under Not checked" ;;
  *) die "$name not on PATH; ask the human to install it or list it under Not checked" ;;
esac

case $(uname -s) in
  Linux) os_trivy=Linux os_gitleaks=linux os_jq=linux os_hadolint=linux ;;
  Darwin) os_trivy=macOS os_gitleaks=darwin os_jq=macos os_hadolint=macos ;;
  *) die "unsupported OS $(uname -s)" ;;
esac
case $(uname -m) in
  x86_64 | amd64) arch_trivy=64bit arch_gitleaks=x64 arch_jq=amd64 arch_hadolint=x86_64 ;;
  aarch64 | arm64) arch_trivy=ARM64 arch_gitleaks=arm64 arch_jq=arm64 arch_hadolint=arm64 ;;
  *) die "unsupported CPU $(uname -m)" ;;
esac

# A hijacked release is usually pulled within hours (Trivy v0.69.4 in March
# 2026 was gone after ~3 h); a week of public exposure is the safety margin.
min_age=${LP_AUDIT_MIN_RELEASE_AGE_DAYS:-7}
cutoff=$(date -u -d "$min_age days ago" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null ||
  date -u -v-"${min_age}"d +%Y-%m-%dT%H:%M:%SZ)

feed=$(curl -sfL "https://github.com/$repo/releases.atom") || die "cannot read https://github.com/$repo/releases.atom"
# Each entry has <updated> before its release link; links inside the release
# notes come later and are skipped by resetting u. Feed dates are ISO 8601 UTC,
# so string comparison orders them.
tag=$(printf '%s' "$feed" | grep -oE "<updated>[^<]+|releases/tag/${prefix}[0-9]+\.[0-9]+\.[0-9]+\"" |
  awk -v cut="$cutoff" '
    /^<updated>/ { u = substr($0, 10); next }
    u != "" { t = $0; sub(/^releases\/tag\//, "", t); sub(/"$/, "", t); if (u <= cut) { print t; exit } u = "" }')
[ -n "$tag" ] || die "no stable $name release older than $min_age days in the feed"
v=${tag#"$prefix"}

case $name in
  trivy) asset=trivy_${v}_${os_trivy}-${arch_trivy}.tar.gz sums=trivy_${v}_checksums.txt ;;
  gitleaks) asset=gitleaks_${v}_${os_gitleaks}_${arch_gitleaks}.tar.gz sums=gitleaks_${v}_checksums.txt ;;
  jq) asset=jq-${os_jq}-${arch_jq} sums=sha256sum.txt ;;
  hadolint) asset=hadolint-${os_hadolint}-${arch_hadolint} sums=checksums.sha256 ;;
esac
base=https://github.com/$repo/releases/download/$tag

tools=$(state_dir)/tools
dest=$tools/$name-$v
# A kept binary is used only if it still has the hash recorded when it was verified.
if [ -e "$dest/$name" ]; then
  [ -s "$dest/$name.sha256" ] && [ "$(sha256 "$dest/$name")" = "$(cat "$dest/$name.sha256")" ] ||
    die "kept binary $dest/$name does not match its recorded hash; delete $dest and run again"
  echo "$dest/$name"
  exit 0
fi

mkdir -p "$tools"
tmp=$(mktemp -d "$tools/.$name-$v.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

curl -sfL -o "$tmp/$asset" "$base/$asset" || die "download failed: $base/$asset"
curl -sfL -o "$tmp/sums" "$base/$sums" || die "download failed: $base/$sums"
want=$(awk -v a="$asset" '$2 == a || $2 == "*" a { print $1 }' "$tmp/sums")
got=$(sha256 "$tmp/$asset")
[ -n "$want" ] && [ "$want" = "$got" ] || die "checksum mismatch for $asset"

case $asset in
  *.tar.gz) tar -xzf "$tmp/$asset" -C "$tmp" "$name" || die "$name not found in $asset" ;;
  *) mv "$tmp/$asset" "$tmp/$name" ;; # released as a plain binary
esac
chmod 700 "$tmp/$name"
mkdir -p "$dest"
sha256 "$tmp/$name" >"$dest/$name.sha256"
# rename() is atomic: a parallel run sees either no binary or a complete one.
mv -f "$tmp/$name" "$dest/$name"
echo "$dest/$name"
