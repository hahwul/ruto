#!/usr/bin/env bash
set -euo pipefail

fail() {
  echo "setup-ruto: $*" >&2
  exit 1
}

version=${RUTO_VERSION#v}
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "expected a pinned version such as 0.1.0"
case "$RUNNER_OS" in
  Linux) os=linux ;;
  macOS) os=osx ;;
  *) fail "unsupported operating system $RUNNER_OS (expected Linux or macOS)" ;;
esac
case "$RUNNER_ARCH" in
  X64) arch=x86_64 ;;
  ARM64) arch=arm64 ;;
  *) fail "unsupported architecture $RUNNER_ARCH (expected X64 or ARM64)" ;;
esac

base="ruto-v$version-$os-$arch"
archive="$base.tar.gz"
url="https://github.com/hahwul/ruto/releases/download/v$version"
work=$(mktemp -d "$RUNNER_TEMP/ruto.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

for file in SHA256SUMS "$archive"; do
  curl --fail --silent --show-error --location --retry 3 --proto '=https' \
    --output "$work/$file" "$url/$file" || fail "could not download $file for v$version"
done
expected=$(awk -v file="$archive" '$2 == file && NF == 2 {print $1}' "$work/SHA256SUMS")
[[ $expected =~ ^[0-9a-f]{64}$ ]] || fail "missing or invalid checksum for $archive"
if command -v sha256sum >/dev/null; then
  actual=$(sha256sum < "$work/$archive")
else
  actual=$(shasum -a 256 < "$work/$archive")
fi
[[ ${actual%% *} == "$expected" ]] || fail "SHA-256 checksum mismatch for $archive"

tar -xzf "$work/$archive" -C "$work" "$base/ruto" || fail "cannot extract $base/ruto"
binary="$work/$base/ruto"
[[ -f $binary && ! -L $binary && -x $binary ]] || fail "invalid executable in $archive"
[[ $("$binary" --version) == "ruto $version" ]] || fail "unexpected version in $archive"
bin=$(mktemp -d "$RUNNER_TEMP/ruto-bin.XXXXXXXX")
install -m 755 "$binary" "$bin/ruto"
printf '%s\n' "$bin" >> "$GITHUB_PATH"
