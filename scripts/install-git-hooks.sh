#!/usr/bin/env bash
# Installs tracked git hooks from scripts/git-hooks/ into .git/hooks/
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/scripts/git-hooks"
DEST="$ROOT/.git/hooks"

if [[ ! -d "$DEST" ]]; then
  echo "install-git-hooks: .git/hooks not found (not a git repo?)" >&2
  exit 1
fi

for hook in "$SRC"/*; do
  [[ -f "$hook" ]] || continue
  name="$(basename "$hook")"
  cp "$hook" "$DEST/$name"
  chmod +x "$DEST/$name"
  echo "Installed $name"
done
