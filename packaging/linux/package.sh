#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
arch=${1:-$(uname -m)}
case "$arch" in
  x86_64) export GOARCH=amd64 ;;
  arm64|aarch64) arch=arm64; export GOARCH=arm64 ;;
  *) exit 2 ;;
esac
RUTO_VERSION=$(awk '/^version:/{print $2}' shard.yml)
export RUTO_VERSION
base="ruto-v$RUTO_VERSION-linux-$arch"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -xzf "dist/$base.tar.gz" -C "$work"
stage="$work/$base"
file "$stage/ruto" | grep -E 'statically linked|static-pie linked'
cp packaging/linux/nfpm.yaml "$stage"
for format in deb rpm apk; do
  package="$base.$format"
  if command -v nfpm >/dev/null; then
    (cd "$stage" && nfpm package --packager "$format" --target "$package")
  else
    docker run --rm --user "$(id -u):$(id -g)" -e GOARCH -e RUTO_VERSION \
      -v "$stage:/pkg" -w /pkg \
      goreleaser/nfpm:v2.49.2@sha256:e99e1949b642d2062086ad5d26e83259ff063ee5e05d7dfec2d031af6d3e9c61 \
      package --packager "$format" --target "$package"
  fi
  mv "$stage/$package" dist/
done
