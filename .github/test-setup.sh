#!/usr/bin/env bash
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export RUNNER_TEMP="$work" GITHUB_PATH="$work/paths"
# Supply a mismatched digest without downloading or extracting any binary.
cat > "$work/curl" <<'MOCK'
#!/usr/bin/env bash
while [[ $1 != --output ]]; do shift; done
printf '%064d  ruto-v0.1.0-linux-x86_64.tar.gz\n' 0 > "$2"
MOCK
chmod +x "$work/curl"

reject() {
  if RUNNER_OS="$1" RUNNER_ARCH="$2" RUTO_VERSION="$3" PATH="$work:$PATH" \
    bash .github/setup-ruto.sh > "$work/output" 2>&1; then
    echo "Unexpected setup success" >&2
    exit 1
  fi
  grep -F "$4" "$work/output"
  test ! -s "$GITHUB_PATH"
}

reject Windows X64 0.1.0 'unsupported operating system'
reject macOS ARM 0.1.0 'unsupported architecture'
reject Linux X64 latest 'expected a pinned version'
reject Linux X64 v0.1.0 'checksum mismatch'
