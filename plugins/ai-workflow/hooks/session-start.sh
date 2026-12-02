#!/bin/sh
# SessionStart: print the core rules; Claude Code adds hook stdout to the session's context.
# The plugin root comes from CLAUDE_PLUGIN_ROOT, else from this script's own location.
# Hook input on stdin is never read.
set -eu
root="${CLAUDE_PLUGIN_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)}"
rules="$root/rules/core.md"
if [ ! -f "$rules" ]; then
  echo "ai-workflow: core rules not found (rules/core.md is missing). Tell the user to reinstall the ai-workflow plugin."
  exit 0
fi
cat -- "$rules"
