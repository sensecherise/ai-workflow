#!/bin/sh
# Cursor sessionStart: print the core rules as {"additional_context": "..."}, which Cursor adds to the session.
# Cursor drops hook stdout that is not JSON, so the "missing" message is JSON too. Claude Code runs session-start.sh.
# The plugin root comes from this script's own location, never from the environment. Hook input on stdin is never read.
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
rules="$root/rules/core.md"
if [ ! -f "$rules" ]; then
  printf '%s\n' '{"additional_context":"ai-workflow: core rules not found (rules/core.md is missing). Tell the user to reinstall the ai-workflow plugin."}'
  exit 0
fi
tab=$(printf '\t')
cr=$(printf '\r')
# Bytes that are not valid UTF-8 are dropped, so the output is always valid JSON text: iconv -c, or, when iconv is
# missing or exits non-zero, every non-ASCII byte goes. Control characters other than tab, newline and carriage return
# are dropped; those three and \ and " are escaped. The trailing "." keeps the file's own final newlines through $( ).
no_ctl() { LC_ALL=C tr -d '\000-\010\013\014\016-\037\177' < "$rules"; }
if command -v iconv > /dev/null 2>&1 && body=$(no_ctl | iconv -c -f UTF-8 -t UTF-8 2> /dev/null && echo .); then
  :
else
  body=$(no_ctl | LC_ALL=C tr -d '\200-\377'; echo .)
fi
body=${body%.}
text=$(printf '%s' "$body" \
  | LC_ALL=C sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e "s/$tab/\\\\t/g" -e "s/$cr/\\\\r/g" \
  | LC_ALL=C awk '{ printf "%s\\n", $0 }')
printf '{"additional_context":"%s"}\n' "$text"
