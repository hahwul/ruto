#!/usr/bin/env bash
# Use an equivalent native Ruto for completions when cross-building.
set -euo pipefail
binary=$1
platform=$2
arch=$3
out=$4
native=$5
version=$(awk '/^version:/{print $2}' shard.yml)
[[ $("$native" --version) == "ruto $version" ]]
case "$platform-$arch" in osx-arm64|osx-x86_64|linux-arm64|linux-x86_64) ;; *) exit 2 ;; esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
base="ruto-v$version-$platform-$arch"
stage="$work/$base"
mkdir -p "$stage/completions" "$out"
install -m 755 "$binary" "$stage/ruto"
cp README.md LICENSE man/ruto.1 "$stage/"
"$native" --completions bash > "$stage/completions/ruto.bash"
"$native" --completions fish > "$stage/completions/ruto.fish"
"$native" --completions zsh > "$stage/completions/_ruto"
COPYFILE_DISABLE=1 tar -czf "$out/$base.tar.gz" -C "$work" "$base"
echo "Created $out/$base.tar.gz"
