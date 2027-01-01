#!/usr/bin/env bash
# Compare simulated plans without running any task or printing its shell commands.
set -euo pipefail
cd "$(dirname "$0")/.."

expect_route() {
  local file=$1 task=$2 tools=$3 expected=$4
  printf 'Checking %s: %s with tools [%s]\n' "$file" "$task" "$tools"

  if [[ $expected == unavailable ]]; then
    # A missing route is a successful diagnosis. Check the reported status.
    bin/ruto -f "$file" --doctor "$task" --json --tools "$tools" |
      jq -e '.tasks[0] | .status == "unavailable" or error("expected unavailable, got \(.status)")' >/dev/null
  else
    bin/ruto -f "$file" --dry-run --json --tools "$tools" "$task" |
      jq -e --argjson expected "$expected" '
        [.steps[] | [.name, .conditions]] as $actual |
        $actual == $expected or error("expected \($expected), got \($actual)")
      ' >/dev/null
  fi
}

hello=examples/hello/Rutofile
local_build='[["deps",["shards"]],["build",["crystal"]]]'
docker_build='[["build",["docker"]]]'

for tools in crystal,shards crystal,shards,docker; do
  expect_route "$hello" build "$tools" "$local_build"
done
for tools in docker crystal,docker shards,docker; do
  expect_route "$hello" build "$tools" "$docker_build"
done
for tools in '' crystal shards; do
  expect_route "$hello" build "$tools" unavailable
done

# Docker can build the example, but release also needs the local test route.
expect_route "$hello" release crystal,docker unavailable
expect_route "$hello" release crystal,shards,docker \
  '[["deps",["shards"]],["build",["crystal"]],["test",["crystal"]],["release",[]]]'

# Ruto itself can build with Crystal alone. The prerequisite distinguishes
# the two implementations even though both declare [crystal].
expect_route Rutofile build crystal,shards "$local_build"
expect_route Rutofile build crystal '[["build",["crystal"]]]'
