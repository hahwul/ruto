#!/usr/bin/env bash
# Install a source checkout with Shards. DESTDIR supports staged packaging.
set -euo pipefail
cd "$(dirname "$0")/.."
prefix="${DESTDIR:-}${PREFIX:-$HOME/.local}"
shards build ruto --release --no-debug
install -d "$prefix/bin" "$prefix/share/man/man1" "$prefix/share/bash-completion/completions" \
  "$prefix/share/zsh/site-functions" "$prefix/share/fish/vendor_completions.d"
install -m 755 bin/ruto "$prefix/bin/ruto"
install -m 644 man/ruto.1 "$prefix/share/man/man1/ruto.1"
bin/ruto --completions bash > "$prefix/share/bash-completion/completions/ruto"
bin/ruto --completions zsh > "$prefix/share/zsh/site-functions/_ruto"
bin/ruto --completions fish > "$prefix/share/fish/vendor_completions.d/ruto.fish"
