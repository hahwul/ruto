#!/usr/bin/env bash
# Native build only. No upload or publication.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '/^version:/{print $2}' shard.yml)
arch=$(uname -m)
[[ $arch != aarch64 ]] || arch=arm64
case "$(uname -s)" in
  Darwin) platform=osx ;;
  Linux) platform=linux ;;
  *) echo "Use the Windows packaging script on Windows." >&2; exit 2 ;;
esac
case "$arch" in x86_64|arm64) ;; *) echo "Unsupported CPU: $arch" >&2; exit 2 ;; esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [[ $platform == osx ]]; then
  # Statically link the two non-system libraries.
  libs="$(brew --prefix pcre2)/lib/libpcre2-8.a $(brew --prefix bdw-gc)/lib/libgc.a"
  crystal build src/ruto.cr -Dwithout_openssl -o "$work/ruto" --release --no-debug --link-flags "$libs -Wl,-dead_strip_dylibs"
  if otool -L "$work/ruto" | awk 'NR > 1 {print $1}' | grep -Ev '^(/usr/lib/|/System/Library/)'; then
    echo "Unexpected external library" >&2
    exit 1
  fi
  codesign --force --sign - "$work/ruto"
else
  docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -v "$PWD:/src:ro" -v "$work:/out" -w /src \
    --entrypoint crystal crystallang/crystal:1.22.3-alpine \
    build src/ruto.cr -Dwithout_openssl --release --no-debug --static -o /out/ruto
  file "$work/ruto" | grep -E 'statically linked|static-pie linked'
fi
[[ $("$work/ruto" --version) == "ruto $version" ]]
"$work/ruto" --lint
"$work/ruto" --dry-run --tools crystal,docker -f examples/hello/Rutofile build
scripts/archive.sh "$work/ruto" "$platform" "$arch" dist "$work/ruto"
