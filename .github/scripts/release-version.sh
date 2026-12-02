#!/bin/sh
# Prints the release tag (v<version>) for the ai-workflow plugin, or fails if its four manifests disagree.
# The four manifests are the Claude Code, Codex and Cursor ones plus the root plugin.json read by Antigravity.
# Each harness installs from its own manifest, so a release is only consistent when all four carry one version.
# It also fails when skills/setup-machine/core-rules.md is not rules/core.md under that version (sync-core-rules.sh).
# Usage: sh .github/scripts/release-version.sh [repo-root]   (default: the repo holding this script)
# Stdout: the tag only, e.g. v0.12.1. Diagnostics go to stderr. Exit 1 on any mismatch or bad manifest.
set -u
root=${1:-$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)}
plugin="$root/plugins/ai-workflow"
manifests=".claude-plugin/plugin.json .codex-plugin/plugin.json .cursor-plugin/plugin.json plugin.json"

command -v jq >/dev/null 2>&1 || { echo "release-version: jq is required" >&2; exit 1; }

want=""; report=""; bad=0
for m in $manifests; do
  f="$plugin/$m"
  if [ ! -f "$f" ]; then
    echo "release-version: missing manifest plugins/ai-workflow/$m" >&2; bad=1; continue
  fi
  v=$(jq -r '.version // empty' "$f" 2>/dev/null) || { echo "release-version: plugins/ai-workflow/$m is not valid JSON" >&2; bad=1; continue; }
  if [ -z "$v" ]; then
    echo "release-version: plugins/ai-workflow/$m has no version field" >&2; bad=1; continue
  fi
  report="$report  plugins/ai-workflow/$m: $v
"
  if [ -z "$want" ]; then want=$v; elif [ "$v" != "$want" ]; then bad=1; fi
done

if [ "$bad" != 0 ]; then
  [ -n "$report" ] && printf 'release-version: the four manifests must carry the same version:\n%s' "$report" >&2
  exit 1
fi

# Strict semver (optional pre-release) so the value is safe as a tag name and in $GITHUB_OUTPUT.
if ! printf '%s\n' "$want" | LC_ALL=C grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'; then
  echo "release-version: version '$want' is not X.Y.Z" >&2; exit 1
fi
# setup-machine's copy of the core rules carries the version too (a skills-only install reads it there).
sh "$(dirname -- "$0")/sync-core-rules.sh" --check "$root" || exit 1
echo "v$want"
