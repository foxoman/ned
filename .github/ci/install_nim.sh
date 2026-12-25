#!/usr/bin/env bash
# install_nim.sh VERSION [DIR] — Nim for the workflows, from Nim's own builds on GitHub: nim-lang/nightlies has one of
# every release (tagged DATE-version-2-4-COMMIT), for each system. Nothing comes from nim-lang.org: when that site was
# down (25 December 2026) every job stopped before it had built anything.
# VERSION: stable (the newest release), 2.4.x (the newest 2.4) or 2.2.4. DIR: where it goes (.nim_runtime here). In a
# workflow DIR/bin and ~/.nimble/bin are on PATH for the steps after this one.
set -euo pipefail
want=${1:-stable}
dir=${2:-$PWD/.nim_runtime}
nim=https://github.com/nim-lang/Nim
builds=https://github.com/nim-lang/nightlies

case "$(uname -s)-$(uname -m)" in
  Linux-x86_64) file=linux_x64.tar.xz ;;
  Linux-aarch64) file=linux_arm64.tar.xz ;;
  Darwin-arm64) file=macosx_arm64.tar.xz ;;
  Darwin-x86_64) file=macosx_x64.tar.xz ;;
  MINGW*-x86_64 | MSYS*-x86_64) file=windows_x64.zip ;;
  *) echo "install_nim.sh: no build of Nim for $(uname -s) $(uname -m)"; exit 1 ;;
esac

tags() {
  # tags REPOSITORY PATTERN…: `git ls-remote --tags`, tried again when the network fails
  local n
  for n in 1 2 3 4; do
    git ls-remote --tags "$@" && return
    echo "install_nim.sh: $1 did not answer (try $n)" >&2
    sleep $((n * 5))
  done
  return 1
}

# the versions that fit, the newest first (a release has an even second number: 2.2, 2.4)
case "$want" in
  stable) fits='^[0-9]+\.[0-9]*[02468]\.[0-9]+$' ;;
  *.x) fits="^$(printf %s "${want%.x}" | sed 's/\./\\./g')\\.[0-9]+\$" ;;
  *) fits="^$(printf %s "$want" | sed 's/\./\\./g')\$" ;;
esac
all=$(tags $nim)
versions=$(printf '%s\n' "$all" | sed -n 's:.*refs/tags/v\([0-9.]*\)$:\1:p' | grep -E "$fits" |
  sort -t. -k1,1nr -k2,2nr -k3,3nr || true)
[ -n "$versions" ] || { echo "install_nim.sh: no release of Nim is $want"; exit 1; }

# the newest with a build (one tagged today may not have its own yet)
for v in $versions; do
  # (its commit: what an annotated tag points at, v2.4.4^{}, else the tag itself)
  commit=$(printf '%s\n' "$all" | awk -v t="refs/tags/v$v" '$2 == t && c == "" {c = $1} $2 == t "^{}" {c = $1} END {print c}')
  series=$(printf %s "$v" | cut -d. -f1-2 | tr . -)
  tag=$(tags $builds "*-version-$series-$commit" | sed -n 's:.*refs/tags/::p' | head -n 1)
  [ -z "$tag" ] || break
  echo "install_nim.sh: no build of Nim $v yet"
done
[ -n "$tag" ] || { echo "install_nim.sh: no build of Nim $want on $builds"; exit 1; }

url=$builds/releases/download/$tag/nim-$v-$file
echo "Nim $v: $url"
mkdir -p "$(dirname "$dir")" "$HOME/.nimble/bin"
tmp=$(mktemp -d "$(dirname "$dir")/nim.XXXXXX")        # (beside DIR: moved there, not copied to another drive)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --connect-timeout 20 --max-time 600 --retry 5 --retry-connrefused -o "$tmp/nim.${file#*.}" "$url"
if [ "${file##*.}" = zip ]; then
  # (Git for Windows has no unzip and its tar reads no zip: Windows' own tar does)
  (cd "$tmp" && "$(cygpath -S)/tar.exe" -xf nim.zip)
else
  tar -xJf "$tmp/nim.tar.xz" -C "$tmp"
fi
rm -rf "$dir"
mv "$tmp/nim-$v" "$dir"
if [ -n "${GITHUB_PATH:-}" ]; then
  for p in "$dir/bin" "$HOME/.nimble/bin"; do
    if command -v cygpath > /dev/null; then cygpath -w "$p"; else echo "$p"; fi >> "$GITHUB_PATH"
  done
fi
"$dir/bin/nim" --version
