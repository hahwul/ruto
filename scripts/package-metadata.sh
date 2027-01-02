#!/usr/bin/env bash
# Render offline metadata from the four archives we actually built.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(awk '/^version:/{print $2}' shard.yml)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
cd dist
replacements=(-e "s/__VERSION__/$version/g")
# Keep the checked-in package usable for the current public release.
# Refresh only the version and archive pins in the standalone release copy.
nix_pins=(-e "s/^  version = .*/  version = \"$version\";/")
nix_expected=("  version = \"$version\";")
for os in linux osx; do
  for arch in x86_64 arm64; do
    file="ruto-v$version-$os-$arch.tar.gz"
    tar -tzf "$file" | grep -Fx "ruto-v$version-$os-$arch/ruto" >/dev/null
    sha=$(shasum -a 256 "$file" | awk '{print $1}')
    [[ $sha =~ ^[a-f0-9]{64}$ ]]
    nix_pins+=(-e "s/^    $os-$arch = .*/    $os-$arch = \"$sha\";/")
    nix_expected+=("    $os-$arch = \"$sha\";")
    key=$(printf '%s_%s' "$os" "$arch" | tr '[:lower:]' '[:upper:]')
    replacements+=(-e "s/__${key}__/$sha/g")
  done
done
sed "${replacements[@]}" ../packaging/homebrew/ruto.rb.tmpl > ruto.rb
sed "${replacements[@]}" ../packaging/aur/PKGBUILD > PKGBUILD
sed "${nix_pins[@]}" ../packaging/nix/ruto.nix > ruto.nix
for pin in "${nix_expected[@]}"; do
  grep -Fxq "$pin" ruto.nix || { echo "Missing Nix release pin: $pin" >&2; exit 1; }
done
if grep -Eq '__[A-Z0-9_]+__|SKIP' ruto.rb PKGBUILD; then
  echo "Unresolved package metadata" >&2
  exit 1
fi
bash -n PKGBUILD
ruby -c ruto.rb
# Do not include stale assets from a different release.
assets=("ruto-v$version-"* ruto.rb PKGBUILD ruto.nix)
if [[ -f ruto.$version.nupkg ]]; then assets+=("ruto.$version.nupkg"); fi
shasum -a 256 "${assets[@]}" > SHA256SUMS
shasum -a 256 -c SHA256SUMS
