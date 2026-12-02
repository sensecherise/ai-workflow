#!/bin/sh
# Writes, or with --check verifies, the setup-machine skill's copy of the core rules.
# A skills-only install (`npx skills add`) copies only each skill's own folder, so setup-machine carries its own copy
# of plugins/ai-workflow/rules/core.md, with the plugin version on its first line. rules/core.md stays the one source.
# Usage: sh .github/scripts/sync-core-rules.sh [--check] [repo-root]   (default root: the repo holding this script)
# --check: exit 1, naming the fix, when the copy is missing, stale or edited. Without it: rewrite the copy.
set -u
check=0
[ "${1:-}" = --check ] && { check=1; shift; }
root=${1:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}
plugin="$root/plugins/ai-workflow"
src="$plugin/rules/core.md"
copy="$plugin/skills/setup-machine/core-rules.md"
fix="run: sh .github/scripts/sync-core-rules.sh"

command -v jq >/dev/null 2>&1 || { echo "sync-core-rules: jq is required" >&2; exit 1; }
[ -f "$src" ] || { echo "sync-core-rules: missing plugins/ai-workflow/rules/core.md" >&2; exit 1; }
version=$(jq -r '.version // empty' "$plugin/.claude-plugin/plugin.json" 2>/dev/null) || version=""
[ -n "$version" ] || { echo "sync-core-rules: no version in plugins/ai-workflow/.claude-plugin/plugin.json" >&2; exit 1; }
header="<!-- ai-workflow:core-rules-copy v$version: generated from rules/core.md by .github/scripts/sync-core-rules.sh. Edit rules/core.md, then run that script. -->"

tmp=$(mktemp "${TMPDIR:-/tmp}/core-rules.XXXXXX") || exit 1
trap 'rm -f "$tmp"' EXIT
{ printf '%s\n' "$header"; cat "$src"; } > "$tmp"

if [ "$check" = 1 ]; then
  if [ ! -f "$copy" ]; then
    echo "sync-core-rules: missing plugins/ai-workflow/skills/setup-machine/core-rules.md; $fix" >&2; exit 1
  fi
  if ! cmp -s "$tmp" "$copy"; then
    echo "sync-core-rules: skills/setup-machine/core-rules.md is not rules/core.md at v$version; $fix" >&2; exit 1
  fi
  exit 0
fi
cp "$tmp" "$copy" && chmod 0644 "$copy"
