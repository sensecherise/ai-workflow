#!/bin/bash
# Behaviour checks for `setup_machine.py --autoupdate-only`, which turns on auto-update for the ai-workflow
# marketplace in the user settings.json. Every case runs in a fresh temp HOME and CLAUDE_CONFIG_DIR, and PATH
# has no `claude`, so no real profile is touched and the mode is shown not to need the CLI.
# Usage: tests/autoupdate/check.sh [path/to/setup_machine.py]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SCRIPT=${1:-$HERE/../../plugins/ai-workflow/skills/setup-machine/setup_machine.py}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/autoupdate-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
REAL_CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
REAL_HOME_CFG=$HOME/.claude
fails=0
KEY='extraKnownMarketplaces\["ai-workflow"\]'

new_case() { # $1 name; sets C, CFG and the env every run uses
  C=$ROOT/$1; CFG=$C/cfg
  mkdir -p "$C/home" "$CFG"
  export HOME=$C/home CLAUDE_CONFIG_DIR=$CFG PATH=/usr/bin:/bin
  [ "$CFG" != "$REAL_CFG" ] && [ "$CFG" != "$REAL_HOME_CFG" ] || { echo "ABORT: config dir is the real one"; exit 1; }
}
au() { python3 -I "$SCRIPT" "$@" --autoupdate-only; }
digest() { au plan 2>/dev/null | sed -n 's/^plan digest: //p'; }
apply_ok() { D=$(digest); au apply --plan "$D" > "$C/apply" 2>&1; }
check() { # $1 label, $2 0 when the case passed
  if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}
no_traceback() { ! grep -q Traceback "$1"; }
# py EXPR: evaluates EXPR with `s` bound to the parsed settings.json, exits 0 when it is truthy
py() { python3 -I -c "import json,sys; s=json.load(open(sys.argv[1])); sys.exit(0 if ($1) else 1)" "$CFG/settings.json"; }
backups() { find "$CFG/ai-workflow-backups" -type f 2>/dev/null | wc -l | tr -d ' '; }
DEVELOP='{"source": {"source": "github", "repo": "sensecherise/ai-workflow", "ref": "develop"}}'

# U1. no settings.json: created at 0600 with the released source and auto-update on
new_case u1
au plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] settings.json' "$C/out" && grep -q "the released source" "$C/out" && apply_ok \
  && py 's == {"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "github", "repo": "sensecherise/ai-workflow"}, "autoUpdate": True}}}' \
  && [ "$(stat -f %Lp "$CFG/settings.json")" = 600 ] && ok=0
check "U1 absent settings.json is created at 0600 with the released source" $ok

# U2. no settings entry, but the CLI registered a develop source: that source is kept, not moved to main
new_case u2; mkdir -p "$CFG/plugins"
printf '{"ai-workflow": {"source": {"source": "github", "repo": "sensecherise/ai-workflow", "ref": "develop"}, "installLocation": "/x", "lastUpdated": "y"}}\n' > "$CFG/plugins/known_marketplaces.json"
printf '{\n  "model": "x"\n}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; grep -q 'already registered in plugins/known_marketplaces.json' "$C/out" && apply_ok \
  && py 's["extraKnownMarketplaces"]["ai-workflow"] == {"source": {"source": "github", "repo": "sensecherise/ai-workflow", "ref": "develop"}, "autoUpdate": True}' && ok=0
check "U2 a source registered in known_marketplaces.json is copied, without its other fields" $ok

# U3. other keys kept, in order, values untouched (non-ASCII too); env values never reach the plan
new_case u3
printf '{\n  "env": {"API_TOKEN": "s3cret-value"},\n  "name": "ทดสอบ",\n  "permissions": {"allow": ["Bash(ls)"]},\n  "zeta": 1.5\n}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; ! grep -q 's3cret-value' "$C/out" && ! grep -q 'API_TOKEN' "$C/out" && apply_ok && ! grep -q 's3cret-value' "$C/apply" \
  && py 'list(s) == ["env", "name", "permissions", "zeta", "extraKnownMarketplaces"] and s["env"] == {"API_TOKEN": "s3cret-value"} and s["zeta"] == 1.5' \
  && grep -q '"name": "ทดสอบ"' "$CFG/settings.json" && ok=0
check "U3 other keys kept in order, non-ASCII kept as is, env values never printed" $ok

# U4. an existing entry with a develop ref keeps its source; only autoUpdate is set, and the plan says so
new_case u4
printf '{\n  "extraKnownMarketplaces": {\n    "other": {"source": {"source": "github", "repo": "a/b"}},\n    "ai-workflow": %s\n  }\n}\n' "$DEVELOP" > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; grep -q 'keeping its source' "$C/out" && grep -q '"ref": "develop"}, "autoUpdate": true}' "$C/out" && apply_ok \
  && py 's["extraKnownMarketplaces"] == {"other": {"source": {"source": "github", "repo": "a/b"}}, "ai-workflow": {"source": {"source": "github", "repo": "sensecherise/ai-workflow", "ref": "develop"}, "autoUpdate": True}}' && ok=0
check "U4 an existing develop entry keeps its source; only autoUpdate is set" $ok

# U5. autoUpdate false is turned on
new_case u5
printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "directory", "path": "/src"}, "autoUpdate": false}}}\n' > "$CFG/settings.json"
ok=1; apply_ok && py 's["extraKnownMarketplaces"]["ai-workflow"] == {"source": {"source": "directory", "path": "/src"}, "autoUpdate": True}' && ok=0
check "U5 autoUpdate false is set to true, source kept" $ok

# U6. already on: nothing to change, and an apply writes nothing and backs up nothing
new_case u6
printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "github", "repo": "sensecherise/ai-workflow"}, "autoUpdate": true}}}\n' > "$CFG/settings.json"
before=$(shasum "$CFG/settings.json"); au plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[unchanged\] settings.json' "$C/out" && grep -q '^nothing to change$' "$C/out" && apply_ok \
  && grep -q '^nothing to change$' "$C/apply" && [ "$before" = "$(shasum "$CFG/settings.json")" ] && [ "$(backups)" = 0 ] && ok=0
check "U6 auto-update already on: nothing to change, nothing written" $ok

# U7. a second run after an apply changes nothing
new_case u7; printf '{"a": 1}\n' > "$CFG/settings.json"
apply_ok; before=$(shasum "$CFG/settings.json"); n=$(backups)
ok=1; au plan 2>&1 | grep -q '^nothing to change$' && apply_ok && [ "$before" = "$(shasum "$CFG/settings.json")" ] && [ "$n" = "$(backups)" ] && ok=0
check "U7 a re-run is idempotent" $ok

# U8. each malformed settings.json is refused with one line, and an apply writes nothing
refused() { # $1 case, $2 reason regex; settings.json is already in place
  local before rc rc2 D
  before=$(shasum "$CFG/settings.json"); au plan > "$C/out" 2>&1; rc=$?
  D=$(sed -n 's/^plan digest: //p' "$C/out"); au apply --plan "$D" > "$C/apply" 2>&1; rc2=$?
  [ $rc = 2 ] && [ $rc2 = 2 ] && no_traceback "$C/out" && grep -qE "^\[refuse\] settings.json: $2\$" "$C/out" \
    && [ "$before" = "$(shasum "$CFG/settings.json")" ] && [ "$(backups)" = 0 ]
}
new_case u8a; printf '{"a": 1,}\n' > "$CFG/settings.json"
ok=1; refused u8a 'is not valid JSON' && ok=0; check "U8a invalid JSON is refused" $ok
new_case u8b; printf '[1, 2]\n' > "$CFG/settings.json"
ok=1; refused u8b 'is not a JSON object' && ok=0; check "U8b a non-object is refused" $ok
new_case u8c; python3 -I -c 'import json,sys; json.dump({"x": "a" * (1 << 20)}, open(sys.argv[1], "w"))' "$CFG/settings.json"
ok=1; refused u8c 'is larger than 1048576 bytes' && ok=0; check "U8c a valid file over 1 MiB is refused" $ok
new_case u8d; python3 -I -c 'import sys; open(sys.argv[1], "w").write("{\"a\": " + "[" * 100 + "]" * 100 + "}")' "$CFG/settings.json"
ok=1; refused u8d 'is nested too deeply' && ok=0; check "U8d a valid file nested 100 deep is refused" $ok
new_case u8e; printf '{"extraKnownMarketplaces": []}\n' > "$CFG/settings.json"
ok=1; refused u8e '"extraKnownMarketplaces" is not a JSON object' && ok=0; check "U8e extraKnownMarketplaces not an object is refused" $ok
new_case u8f; printf '{"extraKnownMarketplaces": {"ai-workflow": "x"}}\n' > "$CFG/settings.json"
ok=1; refused u8f "$KEY is not a JSON object" && ok=0; check "U8f an entry that is not an object is refused" $ok
new_case u8g; printf '{"extraKnownMarketplaces": {"ai-workflow": {"autoUpdate": false}}}\n' > "$CFG/settings.json"
ok=1; refused u8g "$KEY has no source object" && ok=0; check "U8g an entry without a source is refused" $ok

# U9. a symlinked settings.json is refused and the link and its target are left alone
new_case u9; mkdir -p "$C/dot"; printf '{"a": 1}\n' > "$C/dot/settings.json"; ln -s "$C/dot/settings.json" "$CFG/settings.json"
before=$(shasum "$C/dot/settings.json"); au plan > "$C/out" 2>&1; rc=$?
D=$(sed -n 's/^plan digest: //p' "$C/out"); au apply --plan "$D" > "$C/apply" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && [ $rc2 = 2 ] && grep -q '^\[refuse\] settings.json: target is a symlink' "$C/out" && [ -L "$CFG/settings.json" ] \
  && [ "$before" = "$(shasum "$C/dot/settings.json")" ] && ok=0
check "U9 a symlinked settings.json is refused; link and target untouched" $ok

# U10. a settings.json edited after the plan was shown is not overwritten
new_case u10; printf '{"a": 1}\n' > "$CFG/settings.json"; D=$(digest)
printf '{"a": 2}\n' > "$CFG/settings.json"; au apply --plan "$D" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && grep -q 'state changed since the plan' "$C/out" && py 's == {"a": 2}' && [ "$(backups)" = 0 ] && ok=0
check "U10 a digest mismatch is refused and writes nothing" $ok

# U11. the file's own layout is kept: its indent unit, a compact file stays compact, the final newline
new_case u11a; printf '{\n    "a": {\n        "b": 1\n    }\n}\n' > "$CFG/settings.json"; apply_ok
ok=1; grep -q '^    "a": {$' "$CFG/settings.json" && grep -q '^        "b": 1$' "$CFG/settings.json" && grep -q '^            "autoUpdate": true$' "$CFG/settings.json" && ok=0
check "U11a a four-space file stays four-space" $ok
new_case u11b; printf '{\n\t"a": 1\n}' > "$CFG/settings.json"; apply_ok
ok=1; grep -q "$(printf '^\t"a": 1,$')" "$CFG/settings.json" && [ -n "$(tail -c 1 "$CFG/settings.json")" ] && ok=0
check "U11b a tab-indented file stays tabbed, with no final newline added" $ok
new_case u11c; printf '{"a": 1}\n' > "$CFG/settings.json"; apply_ok
ok=1; [ "$(wc -l < "$CFG/settings.json" | tr -d ' ')" = 1 ] && ok=0
check "U11c a one-line file stays one line" $ok

# U12. the replaced file is backed up byte for byte, and keeps its mode
new_case u12; printf '{"a": 1}\n' > "$CFG/settings.json"; chmod 640 "$CFG/settings.json"; cp "$CFG/settings.json" "$C/orig"
apply_ok; b=$(find "$CFG/ai-workflow-backups" -name settings.json | head -1)
ok=1; [ -f "$b" ] && cmp -s "$b" "$C/orig" && grep -q "^backed up settings.json -> .*/ai-workflow-backups/${b##*/ai-workflow-backups/}$" "$C/apply" && [ "$(stat -f %Lp "$CFG/settings.json")" = 640 ] && ok=0
check "U12 the replaced settings.json is backed up and keeps its mode" $ok

# U13. CLAUDE_CONFIG_DIR is honoured: HOME/.claude is never read or written
new_case u13; mkdir -p "$HOME/.claude"; printf '{"home": 1}\n' > "$HOME/.claude/settings.json"; printf '{"cfg": 1}\n' > "$CFG/settings.json"
apply_ok
ok=1; py 's["cfg"] == 1 and s["extraKnownMarketplaces"]["ai-workflow"]["autoUpdate"] is True' && [ "$(cat "$HOME/.claude/settings.json")" = '{"home": 1}' ] \
  && [ ! -e "$HOME/.claude/ai-workflow-backups" ] && ok=0
check "U13 CLAUDE_CONFIG_DIR is used instead of HOME/.claude" $ok

# U14. a url with userinfo is shown as ***; one with only a query string or fragment is shown without them
new_case u14a; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "https://user:tok3n@example.com:8443/r.git", "ref": "main"}}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; ! grep -q 'tok3n\|user:' "$C/out" && grep -qF '{"source": {"source": "git", "url": "***", "ref": "main"}}' "$C/out" && ok=0
check "U14a a url with userinfo is shown as ***" $ok
new_case u14b; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "https://example.com:8443/r.git?t=QS-SECRET#frag"}}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; ! grep -q 'QS-SECRET\|frag' "$C/out" && grep -qF '"url": "https://example.com:8443/r.git"}' "$C/out" && ok=0
check "U14b a url is shown without its query string and fragment" $ok

# U15. the mode is its own: it takes neither --rule-only nor --personal
new_case u15
python3 -I "$SCRIPT" plan --autoupdate-only --rule-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q 'takes neither' "$C/out" && [ ! -e "$CFG/settings.json" ] && ok=0
check "U15 --autoupdate-only refuses --rule-only" $ok

# U16. an existing entry's headers and tokens are kept in the file but never printed by plan, apply or the re-plan
SECRETS='FAKE-SECRET-123\|QS-SECRET\|HELPER-SECRET'
new_case u16
printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "url", "url": "https://plugins.example.com/m.json?token=QS-SECRET", "headers": {"Authorization": "Bearer FAKE-SECRET-123"}, "headersHelper": "HELPER-SECRET"}, "extra": "FAKE-SECRET-123"}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1; apply_ok; au plan > "$C/again" 2>&1
ok=1; ! grep -q "$SECRETS" "$C/out" "$C/apply" "$C/again" \
  && grep -qF '{"source": {"source": "url", "url": "https://plugins.example.com/m.json", "headers": "***", "headersHelper": "***"}, "extra": "***"}' "$C/out" \
  && py 's["extraKnownMarketplaces"]["ai-workflow"]["source"]["headers"] == {"Authorization": "Bearer FAKE-SECRET-123"} and s["extraKnownMarketplaces"]["ai-workflow"]["autoUpdate"] is True' \
  && grep -q '^\[unchanged\]' "$C/again" && ok=0
check "U16 headers, helper and tokens of an existing entry are kept but never printed" $ok

# U17. a registered source carrying credentials is never copied into settings.json; the refusal names the toggle
known_secret() { # $1 case, $2 source JSON
  new_case "$1"; mkdir -p "$CFG/plugins"; printf '{"ai-workflow": {"source": %s}}\n' "$2" > "$CFG/plugins/known_marketplaces.json"
  au plan > "$C/out" 2>&1; local rc=$?
  D=$(sed -n 's/^plan digest: //p' "$C/out"); au apply --plan "$D" > "$C/apply" 2>&1; local rc2=$?
  [ $rc = 2 ] && [ $rc2 = 2 ] && [ ! -e "$CFG/settings.json" ] && ! grep -q "$SECRETS" "$C/out" "$C/apply" \
    && grep -q '^\[refuse\] settings.json: the source registered in plugins/known_marketplaces.json carries credentials, which are never copied into settings.json; turn on auto-update in /plugin, Marketplaces, ai-workflow instead$' "$C/out"
}
ok=1; known_secret u17a '{"source": "url", "url": "https://x.example/m.json", "headers": {"Authorization": "Bearer FAKE-SECRET-123"}}' && ok=0
check "U17a a registered source with headers is refused, not copied" $ok
ok=1; known_secret u17b '{"source": "url", "url": "https://x.example/m.json?token=QS-SECRET"}' && ok=0
check "U17b a registered source with a query string is refused, not copied" $ok
ok=1; known_secret u17c '{"source": "url", "url": "https://x.example/m.json", "headersHelper": "HELPER-SECRET"}' && ok=0
check "U17c a registered source with a headers helper is refused, not copied" $ok
ok=1; known_secret u17d '{"source": "git", "url": "https://u:FAKE-SECRET-123@x.example/r.git"}' && ok=0
check "U17d a registered source with URL userinfo is refused, not copied" $ok

# U18. CRLF line ends are kept
new_case u18; printf '{\r\n  "a": 1\r\n}\r\n' > "$CFG/settings.json"; apply_ok
ok=1; [ "$(tr -cd '\r' < "$CFG/settings.json" | wc -c | tr -d ' ')" = "$(wc -l < "$CFG/settings.json" | tr -d ' ')" ] \
  && [ "$(wc -l < "$CFG/settings.json" | tr -d ' ')" -gt 3 ] && py 's["a"] == 1' && ok=0
check "U18 a CRLF file keeps CRLF on every line" $ok

# U19. a byte-order mark is refused with its own reason
new_case u19; printf '\xef\xbb\xbf{"a": 1}\n' > "$CFG/settings.json"
ok=1; refused u19 'starts with a byte-order mark' && ok=0; check "U19 a file starting with a byte-order mark is refused" $ok

# U20. a settings.json its owner can't write is refused, whether the entry exists or not; already on stays unchanged
new_case u20a; printf '{"a": 1}\n' > "$CFG/settings.json"; chmod 400 "$CFG/settings.json"
ok=1; refused u20a 'is read-only; nothing was changed' && [ "$(stat -f %Lp "$CFG/settings.json")" = 400 ] && ok=0
check "U20a a read-only settings.json with no entry is refused" $ok
new_case u20b; printf '{"extraKnownMarketplaces": {"ai-workflow": %s}}\n' "$DEVELOP" > "$CFG/settings.json"; chmod 400 "$CFG/settings.json"
ok=1; refused u20b 'is read-only; nothing was changed' && ok=0; check "U20b a read-only settings.json with an entry is refused" $ok
new_case u20c; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "github", "repo": "a/b"}, "autoUpdate": true}}}\n' > "$CFG/settings.json"; chmod 400 "$CFG/settings.json"
ok=1; au plan 2>&1 | grep -q '^\[unchanged\] settings.json' && ok=0; check "U20c a read-only settings.json already on stays unchanged" $ok

# U21. a symlinked plugins/ folder is not read through; the plan falls back to the released source and says why
new_case u21; mkdir -p "$C/elsewhere"; printf '{"ai-workflow": %s}\n' "$DEVELOP" > "$C/elsewhere/known_marketplaces.json"; ln -s "$C/elsewhere" "$CFG/plugins"
au plan > "$C/out" 2>&1
ok=1; grep -qF 'using the released source (plugins/known_marketplaces.json: plugins/ is a symlink; replacing files through it is unsafe)' "$C/out" \
  && ! grep -q develop "$C/out" && ok=0
check "U21 a symlinked plugins/ falls back to the released source and names why" $ok

# U22. a null entry is refused like any other wrong shape
new_case u22; printf '{"extraKnownMarketplaces": {"ai-workflow": null}}\n' > "$CFG/settings.json"
ok=1; refused u22 "$KEY is not a JSON object" && ok=0; check "U22 a null entry is refused" $ok

# U23. a url urllib can't parse is refused in one line, in a settings entry or a registered source
bad_url_entry() { # $1 case, $2 url
  new_case "$1"; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "%s"}}}}\n' "$2" > "$CFG/settings.json"
  refused "$1" "$KEY: the \`url\` is not a valid URL"
}
ok=1; bad_url_entry u23a 'https://[::1/' && ok=0; check "U23a a settings url with an unclosed [ is refused, no traceback" $ok
ok=1; bad_url_entry u23b 'https://example.com:99999/r.git' && ok=0; check "U23b a settings url with port 99999 is refused, no traceback" $ok
new_case u23c; mkdir -p "$CFG/plugins"; printf '{"ai-workflow": {"source": {"source": "git", "url": "https://[::1/"}}}\n' > "$CFG/plugins/known_marketplaces.json"
au plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && no_traceback "$C/out" && [ ! -e "$CFG/settings.json" ] \
  && grep -q '^\[refuse\] settings.json: the source registered in plugins/known_marketplaces.json: the `url` is not a valid URL$' "$C/out" && ok=0
check "U23c a registered url that doesn't parse is refused, no traceback" $ok

# U24. a repo or url holding an @ (other than user@host:path or a plain ssh user), or a url that isn't a network URL,
# is never shown or copied
new_case u24a
printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "user:FAKE-SECRET-123@github.com:x/y.git"}}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1; apply_ok; au plan > "$C/again" 2>&1
ok=1; ! grep -q "$SECRETS" "$C/out" "$C/apply" "$C/again" && grep -qF '"url": "***"' "$C/out" && ok=0
check "U24a a scp-like url with a token in a settings entry is never printed" $ok
new_case u24b
printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "github", "repo": "https://u:FAKE-SECRET-123@h/x"}}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; ! grep -q "$SECRETS" "$C/out" && grep -qF '"repo": "***"' "$C/out" && ok=0
check "U24b a repo holding userinfo in a settings entry is never printed" $ok
new_case u24c; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "relative/path.git"}}}}\n' > "$CFG/settings.json"
ok=1; au plan 2>&1 | grep -qF '"url": "***"' && ok=0
check "U24c a url with no scheme or host is shown as ***" $ok
ok=1; known_secret u24d '{"source": "git", "url": "user:FAKE-SECRET-123@github.com:x/y.git"}' && ok=0
check "U24d a registered scp-like url with a token is refused, not copied" $ok
ok=1; known_secret u24e '{"source": "github", "repo": "https://u:FAKE-SECRET-123@h/x"}' && ok=0
check "U24e a registered repo holding userinfo is refused, not copied" $ok
new_case u24f; mkdir -p "$CFG/plugins"; printf '{"ai-workflow": {"source": {"source": "git", "url": "git@github.com:sensecherise/ai-workflow.git"}}}\n' > "$CFG/plugins/known_marketplaces.json"
au plan > "$C/out" 2>&1
ok=1; grep -qF '"url": "git@github.com:sensecherise/ai-workflow.git"' "$C/out" && apply_ok \
  && py 's["extraKnownMarketplaces"]["ai-workflow"]["source"]["url"] == "git@github.com:sensecherise/ai-workflow.git"' && ok=0
check "U24f a plain git@host:path url is shown and copied as is" $ok

# U25. a registered url with a fragment is refused, so the plan never shows less than it writes
ok=1; known_secret u25 '{"source": "git", "url": "https://x.example/r.git#FAKE-SECRET-123"}' && ok=0
check "U25 a registered url with a fragment is refused, not copied" $ok

# U26. credential-free git sources are shown in full and copied: ssh:// with a plain user, file:///, user@host:path
known_plain() { # $1 case, $2 key, $3 value
  new_case "$1"; mkdir -p "$CFG/plugins"; printf '{"ai-workflow": {"source": {"source": "git", "%s": "%s"}}}\n' "$2" "$3" > "$CFG/plugins/known_marketplaces.json"
  au plan > "$C/out" 2>&1
  grep -qF "\"$2\": \"$3\"" "$C/out" && apply_ok && py "s['extraKnownMarketplaces']['ai-workflow']['source']['$2'] == '$3'"
}
ok=1; known_plain u26a url 'ssh://git@github.com/sensecherise/ai-workflow.git' && ok=0
check "U26a a registered ssh://git@ url is shown and copied as is" $ok
ok=1; known_plain u26b url 'ssh://git@gitlab.example.com:2222/team/ai-workflow.git' && ok=0
check "U26b a registered ssh://git@ url with a port is shown and copied as is" $ok
ok=1; known_plain u26c url 'file:///srv/git/ai-workflow.git' && ok=0
check "U26c a registered file:/// url is shown and copied as is" $ok
ok=1; known_plain u26d url 'deploy@git.example.com:team/ai-workflow.git' && ok=0
check "U26d a registered user@host:path url with a user other than git is shown and copied as is" $ok
ok=1; known_plain u26e url 'git+ssh://git@github.com/sensecherise/ai-workflow.git' && ok=0
check "U26e a registered git+ssh://git@ url is shown and copied as is" $ok
ok=1; known_plain u26f url 'ssh+git://git@github.com/sensecherise/ai-workflow.git' && ok=0
check "U26f a registered ssh+git://git@ url is shown and copied as is" $ok

# U27. a user name over https can be a token, so it is a credential, not a plain ssh user
ok=1; known_secret u27a '{"source": "git", "url": "https://FAKE-SECRET-123@github.com/o/r.git"}' && ok=0
check "U27a a registered https url with a user name only is refused as carrying credentials" $ok
ok=1; known_secret u27b '{"source": "git", "url": "ssh://git:FAKE-SECRET-123@github.com/o/r.git"}' && ok=0
check "U27b a registered ssh url with a password is refused as carrying credentials" $ok

# U28. a refused source that holds no credential form gets a neutral reason
known_unsafe() { # $1 case, $2 source JSON
  new_case "$1"; mkdir -p "$CFG/plugins"; printf '{"ai-workflow": {"source": %s}}\n' "$2" > "$CFG/plugins/known_marketplaces.json"
  au plan > "$C/out" 2>&1; local rc=$?
  [ $rc = 2 ] && [ ! -e "$CFG/settings.json" ] \
    && grep -q "^\[refuse\] settings.json: the source registered in plugins/known_marketplaces.json can't be shown safely, so it is not copied into settings.json; turn on auto-update in /plugin, Marketplaces, ai-workflow instead$" "$C/out"
}
ok=1; known_unsafe u28a '{"source": "git", "url": "relative/path.git"}' && ok=0
check "U28a a registered url with no scheme or host is refused as unsafe to show, not as credentials" $ok
ok=1; known_unsafe u28b '{"source": "github", "repo": "owner@name"}' && ok=0
check "U28b a registered repo with an @ and no password is refused as unsafe to show, not as credentials" $ok
ok=1; known_unsafe u28c '{"source": "git", "url": "https://git.example.com/team/a@b.git"}' && ok=0
check "U28c a registered url with an @ in its path is refused as unsafe to show" $ok
ok=1; known_unsafe u28d '{"source": "git", "url": "file://"}' && ok=0
check "U28d a registered file:// url with no path is refused as unsafe to show" $ok
ok=1; known_unsafe u28e '{"source": "git", "url": "ssh://u%3AX@github.com/o/r.git"}' && ok=0
check "U28e a registered ssh url with an escaped user name is refused as unsafe to show, not as credentials" $ok
ok=1; known_unsafe u28f '{"source": "git", "url": "ssh://@github.com/o/r.git"}' && ok=0
check "U28f a registered ssh url with an empty user name is refused as unsafe to show" $ok
ok=1; known_unsafe u28g '{"source": "github", "repo": "https://u@[::1/"}' && no_traceback "$C/out" && ok=0
check "U28g a registered repo that doesn't parse as a URL is refused as unsafe to show, no traceback" $ok

# U29. a query string or fragment is never plain: not after a user@host:path, not in a repo
new_case u29a; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "git@github.com:x/y.git?token=FAKE-SECRET-123"}}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1; apply_ok; au plan > "$C/again" 2>&1
ok=1; ! grep -q "$SECRETS" "$C/out" "$C/apply" "$C/again" && grep -qF '"url": "***"' "$C/out" && ok=0
check "U29a a user@host:path url with a query string in a settings entry is shown as ***" $ok
new_case u29b; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "github", "repo": "owner/name?token=FAKE-SECRET-123"}}}}\n' > "$CFG/settings.json"
au plan > "$C/out" 2>&1
ok=1; ! grep -q "$SECRETS" "$C/out" && grep -qF '"repo": "***"' "$C/out" && ok=0
check "U29b a repo with a query string in a settings entry is shown as ***" $ok
ok=1; known_secret u29c '{"source": "git", "url": "git@github.com:x/y.git?token=FAKE-SECRET-123"}' && ok=0
check "U29c a registered user@host:path url with a query string is refused, not copied" $ok
ok=1; known_secret u29d '{"source": "github", "repo": "owner/name?token=FAKE-SECRET-123"}' && ok=0
check "U29d a registered repo with a query string is refused, not copied" $ok
ok=1; known_secret u29e '{"source": "github", "repo": "owner/name#FAKE-SECRET-123"}' && ok=0
check "U29e a registered repo with a fragment is refused, not copied" $ok

# U30. a url of a million colons, under the 1 MiB cap, is planned in well under a second (no regex backtracking)
in_time() { # $1 output file, then the command; exits 124 when it runs over 3 seconds
  python3 -I -c 'import subprocess, sys
try:
    sys.exit(subprocess.run(sys.argv[2:], stdout=open(sys.argv[1], "w"), stderr=subprocess.STDOUT, timeout=3).returncode)
except subprocess.TimeoutExpired:
    sys.exit(124)' "$@"
}
COLONS=$(python3 -I -c 'print(":" * 1000000)')
new_case u30a; mkdir -p "$CFG/plugins"; printf '{"ai-workflow": {"source": {"source": "git", "url": "%s"}}}\n' "$COLONS" > "$CFG/plugins/known_marketplaces.json"
in_time "$C/out" python3 -I "$SCRIPT" plan --autoupdate-only; rc=$?
ok=1; [ $rc = 2 ] && [ ! -e "$CFG/settings.json" ] && grep -q "^\[refuse\] settings.json: the source registered in plugins/known_marketplaces.json can't be shown safely" "$C/out" && ok=0
check "U30a a registered url of a million colons is refused within 3 seconds" $ok
new_case u30b; printf '{"extraKnownMarketplaces": {"ai-workflow": {"source": {"source": "git", "url": "a%sx"}}}}\n' "$COLONS" > "$CFG/settings.json"
in_time "$C/out" python3 -I "$SCRIPT" plan --autoupdate-only; rc=$?
ok=1; [ $rc = 0 ] && grep -qF '"url": "***"' "$C/out" && ok=0
check "U30b a settings url of a million colons is planned within 3 seconds" $ok

rm -rf "$ROOT"
echo "$fails failed"
[ $fails = 0 ]
