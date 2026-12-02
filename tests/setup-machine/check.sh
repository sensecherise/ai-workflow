#!/bin/bash
# Behaviour checks for setup_machine.py. Every case runs in a fresh temp HOME, XDG_CONFIG_HOME and
# CLAUDE_CONFIG_DIR with a stub `claude` on PATH, so no real profile, setting or plugin is touched.
# Usage: tests/setup-machine/check.sh [path/to/setup_machine.py] [race tries]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SCRIPT=${1:-$HERE/../../plugins/ai-workflow/skills/setup-machine/setup_machine.py}
RACE_TRIES=${2:-150}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/setup-machine-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
REAL_CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
REAL_XDG=${XDG_CONFIG_HOME:-$HOME/.config}
REAL_HOME_CFG=$HOME/.config
BIN=$ROOT/bin
mkdir -p "$BIN"
fails=0

cat > "$BIN/claude" <<'STUB'
#!/bin/sh
case "$1 $2" in
"plugin list")
  [ -n "${STUB_LIST_RAW:-}" ] && { cat "$STUB_LIST_RAW"; exit 0; }
  cat "$STUB_STATE"; exit 0 ;;
"plugin disable"|"plugin enable")
  [ "$2" = disable ] && [ "${STUB_DISABLE:-}" = fail ] && { echo "Error: disable failed" >&2; exit 1; }
  [ "$2" = disable ] && [ "${STUB_DISABLE:-}" = hang ] && { echo $$ > "$STUB_HANG_MARK"; exec sleep 30; }
  /usr/bin/python3 -I - "$2" "$3" <<'PY'
import json, os, sys
verb, pid = sys.argv[1:3]
on = verb == "enable"
state = os.environ["STUB_STATE"]
plugins = json.load(open(state))
for p in plugins:
    if p["id"] == pid and p["scope"] == "user":
        p["enabled"] = on
json.dump(plugins, open(state, "w"))
path = os.path.join(os.environ["CLAUDE_CONFIG_DIR"], "settings.json")
data = json.load(open(path)) if os.path.exists(path) else {}
data.setdefault("enabledPlugins", {})[pid] = on
json.dump(data, open(path, "w"), indent=2)
PY
  echo "${2}d $3"; exit 0 ;;
esac
echo "stub: unknown $*" >&2; exit 9
STUB
chmod +x "$BIN/claude"

pstack_skill() { # $1 dir, $2 extra role lines, $3 "nofence" to move the block out of step 5
  mkdir -p "$1/skills/setup-pstack"
  {
    printf '# Setup pstack\n\n### 4. Validate\n\nText.\n\n### 5. Write the rule\n\nShape:\n\n'
    if [ "${3:-}" = nofence ]; then
      printf '(see the docs)\n\n### 6. Confirm\n\n```\nnote: run something\ncheck: passes\n```\n'
    else
      printf '```\n---\ndescription: pstack per-role model choices\nalwaysApply: true\n---\n# pstack model configuration.\n# defaults: 3\n# budget: large (xhigh)\nfeature, refactoring: m-xhigh\narena runners: a, b, c\n%s```\n\n### 6. Confirm\n\nDone.\n' "$2"
    fi
  } > "$1/skills/setup-pstack/SKILL.md"
}

stub_setting() { # $1 model, $2 effort: the claude-code default in this case's model setting
  local x=$XDG_CONFIG_HOME/ai-workflow
  mkdir -p -m 700 "$XDG_CONFIG_HOME" "$x"
  printf '{"version": 1, "harnesses": {"claude-code": {"default": {"model": "%s", "effort": "%s"}}}}\n' "$1" "$2" > "$x/model-setting.json"
  chmod 600 "$x/model-setting.json"
}

new_case() { # $1 name; sets C, CFG and the env every run uses
  C=$ROOT/$1; CFG=$C/cfg
  mkdir -p "$C/home" "$CFG"
  export HOME=$C/home CLAUDE_CONFIG_DIR=$CFG XDG_CONFIG_HOME=$C/xdg PATH="$BIN:/usr/bin:/bin" STUB_STATE=$C/plugins.json
  unset STUB_DISABLE STUB_LIST_RAW STUB_HANG_MARK
  [ "$CFG" != "$REAL_CFG" ] || { echo "ABORT: config dir is the real one"; exit 1; }
  [ "$XDG_CONFIG_HOME" != "$REAL_XDG" ] && [ "$XDG_CONFIG_HOME" != "$REAL_HOME_CFG" ] || { echo "ABORT: setting dir is the real one"; exit 1; }
  stub_setting sonnet high
  echo '[{"id":"superpowers@claude-plugins-official","scope":"user","enabled":true}]' > "$STUB_STATE"
  printf '{\n  "enabledPlugins": {\n    "superpowers@claude-plugins-official": true\n  }\n}\n' > "$CFG/settings.json"
  pstack_skill "$C/ps" ""
  printf '# Old\n\n## Greeting\nHi.\n' > "$CFG/CLAUDE.md"
  printf '<!-- ai-workflow:personal-layer v1 -->\n# Personal layer\n\n## Greeting\nHi.\n' > "$C/prop.md"
}
sm() { python3 -I "$SCRIPT" "$@" --pstack-root "$C/ps"; }
plan_digest() { sm plan "$@" 2>/dev/null | sed -n 's/^plan digest: //p'; }
check() { # $1 label, $2 0 when the case passed
  if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi
}
no_traceback() { ! grep -q Traceback "$1"; }
clean_error() { no_traceback "$1" && grep -q '^setup-machine: ' "$1"; }
tree_hash() { (cd "$CFG" && find . -type f ! -path './ai-workflow-backups/*' -exec shasum {} + | sort | shasum); }

# 1. every role-name shape pstack could use is kept; an unparseable line stops the run
new_case f1
pstack_skill "$C/ps" $'QA reviewers: a\nv2 runners: a, b\nphase2 judges: a\nmcp:tools: a\n'
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^+QA reviewers: sonnet high$' "$C/out" && grep -q '^+v2 runners: sonnet high, sonnet high$' "$C/out" \
  && grep -q '^+phase2 judges: sonnet high$' "$C/out" && grep -q '^+mcp:tools: sonnet high$' "$C/out" && ok=0
check "1a uppercase, digit and colon role names are kept" $ok
pstack_skill "$C/ps" $'  indented role: a\n'
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && clean_error "$C/out" && grep -q 'indented role' "$C/out" && ok=0
check "1b an unparseable step-5 line stops the run and names the line" $ok

# 2. step 5 without its own block never borrows a later step's block
new_case f2
pstack_skill "$C/ps" "" nofence
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && clean_error "$C/out" && ! grep -q 'note: sonnet' "$C/out" && ok=0
check "2  missing step-5 block is an error, not a later step's block" $ok

# 3. unreadable and odd targets are reported, never a traceback or a false [create]
new_case f3a; chmod 000 "$CFG/CLAUDE.md"
sm plan --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?; chmod 644 "$CFG/CLAUDE.md"
ok=1; [ $rc != 0 ] && no_traceback "$C/out" && grep -q '^\[refuse\] CLAUDE.md' "$C/out" && ok=0
check "3a unreadable CLAUDE.md is refused" $ok
new_case f3b; mkdir "$CFG/rules"; chmod 000 "$CFG/rules"
sm plan > "$C/out" 2>&1; rc=$?; chmod 755 "$CFG/rules"
ok=1; [ $rc != 0 ] && no_traceback "$C/out" && grep -q '^\[refuse\] rules/pstack-models.md' "$C/out" && ok=0
check "3b unreadable rules/ is refused, not [create]" $ok
new_case f3c; echo x > "$CFG/rules"
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && no_traceback "$C/out" && grep -q '^\[refuse\] rules/pstack-models.md' "$C/out" && ok=0
check "3c rules as a regular file is refused, not [create]" $ok
new_case f3d; printf '\xff\xfe bad\n' >> "$C/ps/skills/setup-pstack/SKILL.md"
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && clean_error "$C/out" && ok=0
check "3d non-UTF-8 pstack SKILL.md is a setup-machine: error" $ok
new_case f3e; printf '[{"id":"x\xff"}]' > "$C/raw.json"; export STUB_LIST_RAW=$C/raw.json
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && clean_error "$C/out" && ok=0
check "3e non-UTF-8 CLI output is a setup-machine: error" $ok

# 4. apply is all-or-nothing
new_case f4a; D=$(plan_digest --personal "$C/prop.md"); before=$(tree_hash); chmod 555 "$CFG"
sm apply --plan "$D" --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?; chmod 755 "$CFG"
ok=1; [ $rc != 0 ] && no_traceback "$C/out" && [ "$before" = "$(tree_hash)" ] && grep -q '"enabled": *true' "$STUB_STATE" && ok=0
check "4a unwritable config dir: nothing written, no traceback" $ok
new_case f4b; D=$(plan_digest --personal "$C/prop.md"); before=$(tree_hash); export STUB_DISABLE=fail
sm apply --plan "$D" --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && no_traceback "$C/out" && [ "$before" = "$(tree_hash)" ] && ok=0
check "4b failure after the file writes rolls them back" $ok
new_case f4c; mkdir -p "$C/dot"; mv "$CFG/CLAUDE.md" "$C/dot/CLAUDE.md"; ln -s "$C/dot/CLAUDE.md" "$CFG/CLAUDE.md"
D=$(plan_digest --personal "$C/prop.md")
sm apply --plan "$D" --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && [ ! -e "$CFG/rules" ] && grep -q '"enabled": *true' "$STUB_STATE" && ok=0
check "4c one refused target means nothing is applied" $ok

# 4d. an interrupt while `claude plugin disable` runs rolls back like any other failure
for sig in INT TERM; do
  new_case "f4d-$sig"; D=$(plan_digest --personal "$C/prop.md"); before=$(tree_hash)
  export STUB_DISABLE=hang STUB_HANG_MARK=$C/hang
  # Background jobs start with SIGINT ignored; reset it so the script sees the signal as a terminal Ctrl-C would deliver it.
  python3 -I -c 'import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' \
    python3 -I "$SCRIPT" apply --plan "$D" --personal "$C/prop.md" --pstack-root "$C/ps" > "$C/out" 2>&1 & pid=$!
  for _ in $(seq 1 100); do [ -e "$C/hang" ] && break; sleep 0.1; done
  kill -"$sig" $pid; wait $pid; rc=$?
  kill "$(cat "$C/hang")" 2>/dev/null
  want=130; [ $sig = TERM ] && want=143
  ok=1; [ -e "$C/hang" ] && [ $rc = $want ] && no_traceback "$C/out" && [ "$before" = "$(tree_hash)" ] && grep -q '"enabled": *true' "$STUB_STATE" && ok=0
  check "4d SIG$sig during apply rolls back and exits $want (got $rc)" $ok
done

# 5. two user-scope superpowers entries are both disabled with one settings.json backup
new_case f5
echo '[{"id":"superpowers@claude-plugins-official","scope":"user","enabled":true},{"id":"superpowers@other","scope":"user","enabled":true}]' > "$STUB_STATE"
D=$(plan_digest --personal "$C/prop.md")
sm apply --plan "$D" --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && no_traceback "$C/out" && ! grep -q '"enabled": *true' "$STUB_STATE" \
  && [ "$(find "$CFG/ai-workflow-backups" -name settings.json | wc -l | tr -d ' ')" = 1 ] && ok=0
check "5  both superpowers entries disabled, one settings.json backup" $ok

# 6. swapping rules/ for a symlink during apply never writes outside the config dir
new_case f6; mkdir -p "$CFG/rules" "$C/outside"
cat > "$C/racer.py" <<'PY'
import os, sys, time
cfg, out, stop = sys.argv[1:4]
r, real = os.path.join(cfg, "rules"), os.path.join(cfg, "rules.real")
while not os.path.exists(stop):
    try:
        os.rename(r, real); os.symlink(out, r); time.sleep(0.0005)
        os.unlink(r); os.rename(real, r); time.sleep(0.0005)
    except OSError:
        pass
PY
# The racer may stop with rules/ as its symlink, or apply may have made a new rules/ folder while rules.real was
# aside: either way rules.real is the real one, so put it back without "is a directory" noise.
restore_rules() {
  [ -d "$CFG/rules.real" ] || return 0
  if [ -L "$CFG/rules" ]; then rm -f "$CFG/rules"; elif [ -d "$CFG/rules" ]; then rm -rf "$CFG/rules"; fi
  mv "$CFG/rules.real" "$CFG/rules"
}
escaped=0
for i in $(seq 1 "$RACE_TRIES"); do
  restore_rules
  rm -f "$CFG/rules/pstack-models.md" "$CFG/rules/ai-workflow-core.md" "$CFG"/rules/.ai-workflow-*
  D=$(plan_digest); rm -f "$C/stop"
  python3 -I "$C/racer.py" "$CFG" "$C/outside" "$C/stop" & pid=$!
  sm apply --plan "$D" > /dev/null 2>&1
  touch "$C/stop"; wait $pid
  [ -n "$(ls -A "$C/outside")" ] && { escaped=$i; break; }
done
restore_rules
ok=1; [ $escaped = 0 ] && ok=0
label="6  no write outside the config dir in $RACE_TRIES raced applies"; [ $escaped = 0 ] || label="$label (escaped on try $escaped)"
check "$label" $ok

# 7. a byte-order mark before the marker still reads as a personal layer, and is kept
new_case f7a; printf '\xef\xbb\xbf<!-- ai-workflow:personal-layer v1 -->\n# Mine\n' > "$CFG/CLAUDE.md"
sm plan > "$C/out" 2>&1
ok=1; grep -q '^\[skip\] CLAUDE.md' "$C/out" && ok=0
check "7a existing personal layer with a BOM is skipped" $ok
new_case f7b; rm "$CFG/CLAUDE.md"; printf '\xef\xbb\xbf' | cat - "$C/prop.md" > "$C/bom.md"
D=$(plan_digest --personal "$C/bom.md")
sm apply --plan "$D" --personal "$C/bom.md" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ "$(head -c 3 "$CFG/CLAUDE.md" | xxd -p)" = efbbbf ] && sm plan 2>&1 | grep -q '^\[skip\] CLAUDE.md' && ok=0
check "7b proposal with a BOM is written with it and then skipped" $ok

# acceptance: second run changes nothing, stale apply refused, backups made
new_case acc; D=$(plan_digest --personal "$C/prop.md")
echo "edited" >> "$CFG/CLAUDE.md"; sm apply --plan "$D" --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && grep -q '^# Old' "$CFG/CLAUDE.md" && [ ! -e "$CFG/rules" ] && ok=0
check "A1 stale apply is refused and writes nothing" $ok
D=$(plan_digest --personal "$C/prop.md"); sm apply --plan "$D" --personal "$C/prop.md" > "$C/out" 2>&1
ok=1; [ -f "$(find "$CFG/ai-workflow-backups" -name CLAUDE.md | head -1)" ] && grep -q 'edited' "$(find "$CFG/ai-workflow-backups" -name CLAUDE.md | head -1)" && ok=0
check "A2 replaced CLAUDE.md is backed up" $ok
before=$(tree_hash); n=$(find "$CFG/ai-workflow-backups" -type f | wc -l)
D=$(plan_digest); sm apply --plan "$D" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q 'nothing to change' "$C/out" && [ "$before" = "$(tree_hash)" ] && [ "$n" = "$(find "$CFG/ai-workflow-backups" -type f | wc -l)" ] && ok=0
check "A3 a second run changes nothing" $ok

# 8. the pstack rule follows the model setting's claude-code default
rule_for() { # $1 model, $2 effort: applies the rule alone and copies it to $C/rule-$1
  stub_setting "$1" "$2"; rm -rf "$CFG/rules"
  D=$(plan_digest --rule-only); sm apply --plan "$D" --rule-only > "$C/out" 2>&1 && cp "$CFG/rules/pstack-models.md" "$C/rule-$1"
}
new_case f8a; rule_for sonnet high; rule_for claude-haiku-4-5 xhigh
r1=$C/rule-sonnet; r2=$C/rule-claude-haiku-4-5
ok=1; [ -f "$r1" ] && [ -f "$r2" ] && ! cmp -s "$r1" "$r2" \
  && grep -qx 'feature, refactoring: sonnet high' "$r1" && grep -qx 'arena runners: sonnet high, sonnet high, sonnet high' "$r1" \
  && grep -qx '# budget: medium (high)' "$r1" \
  && grep -qx 'feature, refactoring: haiku xhigh' "$r2" && grep -qx '# budget: large (xhigh)' "$r2" && ok=0
check "8a two different defaults give two different rule files; roles and budget follow" $ok
ok=1; grep -qxF '# Every role follows the claude-code default in the ai-workflow model setting (${XDG_CONFIG_HOME:-$HOME/.config}/ai-workflow/model-setting.json): sonnet high. Change it with /ai-workflow:model-setting.' "$r1" \
  && grep -qx '# defaults: 3' "$r1" && ok=0
check "8b the header names the setting and keeps pstack's defaults line" $ok
new_case f8c; rm -rf "$XDG_CONFIG_HOME"
D=$(plan_digest --personal "$C/prop.md"); before=$(tree_hash)
sm plan --personal "$C/prop.md" > "$C/out" 2>&1; rc=$?
sm apply --plan "$D" --personal "$C/prop.md" > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && [ $rc2 = 2 ] && no_traceback "$C/out" && grep -qx '\[needs-setting\] rules/pstack-models.md: no Claude Code model setting; run /ai-workflow:model-setting first' "$C/out" \
  && ! grep -q 'nothing to change' "$C/out" && [ ! -e "$CFG/rules" ] && [ "$before" = "$(tree_hash)" ] && grep -q '"enabled": *true' "$STUB_STATE" && ok=0
check "8c no setting: [needs-setting], and apply writes nothing" $ok
new_case f8d; mkdir -p "$XDG_CONFIG_HOME/ai-workflow"
printf '{"version": 1, "harnesses": {"claude-code": {"default": {"model": "sonnet\\n# x", "effort": "high"}}}}\n' > "$XDG_CONFIG_HOME/ai-workflow/model-setting.json"
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[needs-setting\] rules/pstack-models.md' "$C/out" && ! grep -q '^+.*# x' "$C/out" && ok=0
check "8d an injected model in the setting file never reaches the rule (A03)" $ok
new_case f8e
sm plan --rule-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] rules/pstack-models.md' "$C/out" && [ "$(grep -c '^\[' "$C/out")" = 1 ] \
  && ! grep -q 'CLAUDE.md' "$C/out" && ! grep -q 'settings.json' "$C/out" && ok=0
check "8e --rule-only plans only the pstack rule" $ok
new_case f8f; rule_for haiku low
ok=1; grep -qx "# budget: small (low)" "$C/rule-haiku" && grep -qx "feature, refactoring: haiku low" "$C/rule-haiku" && ok=0
check "8f a low default writes the budget line small (low)" $ok
new_case f8g; printf '[%.0s' $(seq 1 100000) > "$XDG_CONFIG_HOME/ai-workflow/model-setting.json"
sm plan --rule-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && no_traceback "$C/out" && grep -q '^\[needs-setting\] rules/pstack-models.md' "$C/out" && ok=0
check "8g a setting file nested 100000 deep gives [needs-setting], not a traceback" $ok

# 9. core rules for a skills-only install: rules/ai-workflow-core.md, never doubled with the plugin's hook
COPY=$(dirname "$SCRIPT")/core-rules.md
CORE=$CFG/rules/ai-workflow-core.md
want_version=$(head -1 "$COPY" | sed -n 's/^<!-- ai-workflow:core-rules-copy v\([^:]*\): .*/\1/p')
core_ok() { # $1 file: our marker with the copy's version, then the copy's rules byte for byte
  case $(head -1 "$1") in "<!-- ai-workflow:core-rules v$want_version: "*) ;; *) return 1 ;; esac
  tail -n +2 "$1" | cmp -s - <(tail -n +2 "$COPY")
}
with_plugin() { echo '[{"id":"ai-workflow@ai-workflow","scope":"user","enabled":true,"version":"0"}]' > "$STUB_STATE"; }
new_case f9a; CORE=$CFG/rules/ai-workflow-core.md; rm -rf "$XDG_CONFIG_HOME" "$C/ps"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
D=$(sed -n 's/^plan digest: //p' "$C/out")
ok=1; [ $rc = 0 ] && grep -q '^\[create\] rules/ai-workflow-core.md: file is absent' "$C/out" && [ "$(grep -c '^\[' "$C/out")" = 1 ] \
  && grep -q "^+<!-- ai-workflow:core-rules v$want_version: written by the setup-machine skill" "$C/out" && [ ! -e "$CORE" ] && ok=0
check "9a skills-only: --core-rules-only plans only the core rules, with no model setting and no pstack" $ok
sm apply --plan "$D" --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && core_ok "$CORE" && ok=0
check "9b apply writes the copy's rules under a marker with the copy's version" $ok
before=$(tree_hash); sm plan --core-rules-only > "$C/out" 2>&1; D=$(sed -n 's/^plan digest: //p' "$C/out")
sm apply --plan "$D" --core-rules-only > "$C/out2" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[unchanged\] rules/ai-workflow-core.md' "$C/out" && grep -q 'nothing to change' "$C/out2" && [ "$before" = "$(tree_hash)" ] && ok=0
check "9c a second run changes nothing" $ok
printf '%s\n' '<!-- ai-workflow:core-rules v0.0.1: old -->' '# old rules' > "$CORE"
D=$(plan_digest --core-rules-only); sm apply --plan "$D" --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && core_ok "$CORE" && grep -q '^# old rules' "$(find "$CFG/ai-workflow-backups" -name ai-workflow-core.md | head -1)" && ok=0
check "9d an older version's file is replaced, and backed up first" $ok
with_plugin; before=$(cat "$CORE")
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?; D=$(sed -n 's/^plan digest: //p' "$C/out")
ok=1; [ $rc = 0 ] && grep -q '^\[remove\] rules/ai-workflow-core.md: the ai-workflow@ai-workflow plugin, enabled at user scope, loads the core rules through its SessionStart hook, so this file would load them twice' "$C/out" && [ -f "$CORE" ] && ok=0
check "9e plugin installed after a skills-only setup: plan shows our file's removal" $ok
n=$(find "$CFG/ai-workflow-backups" -name ai-workflow-core.md | wc -l)
sm apply --plan "$D" --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ ! -e "$CORE" ] && [ "$(find "$CFG/ai-workflow-backups" -name ai-workflow-core.md | wc -l)" -gt "$n" ] && ok=0
check "9f apply removes it and keeps a backup" $ok
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[unchanged\] rules/ai-workflow-core.md: not written: the ai-workflow@ai-workflow plugin, enabled at user scope, loads the core rules' "$C/out" && grep -q 'nothing to change' "$C/out" && ok=0
check "9g with the plugin, nothing is written: the rules are never doubled" $ok
new_case f9h; CORE=$CFG/rules/ai-workflow-core.md; mkdir -p "$CFG/rules"; printf '# my own rules\n' > "$CORE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] rules/ai-workflow-core.md: exists without the ai-workflow marker' "$C/out" && ok=0
with_plugin; sm plan --core-rules-only > "$C/out2" 2>&1; rc2=$?
[ $ok = 0 ] && { ok=1; [ $rc2 = 0 ] && grep -q '^\[unchanged\] rules/ai-workflow-core.md: left alone: it has no ai-workflow marker' "$C/out2" && grep -qx '# my own rules' "$CORE" && ok=0; }
check "9h a file of that name without our marker is refused, or left alone with the plugin" $ok
new_case f9i; CORE=$CFG/rules/ai-workflow-core.md; mkdir -p "$C/elsewhere" "$CFG/rules"; ln -s "$C/elsewhere/x.md" "$CORE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] rules/ai-workflow-core.md: target is a symlink' "$C/out" && [ ! -e "$C/elsewhere/x.md" ] && ok=0
check "9i a symlinked target is refused, never written through" $ok
new_case f9j; CORE=$CFG/rules/ai-workflow-core.md
sm plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] rules/pstack-models.md' "$C/out" && grep -q '^\[create\] rules/ai-workflow-core.md' "$C/out" && ok=0
check "9j the full plan includes the core rules on a skills-only install" $ok
# The upgrade case rolls back too: a failing superpowers disable after the removal puts the file back.
with_plugin; echo '[{"id":"ai-workflow@ai-workflow","scope":"user","enabled":true},{"id":"superpowers@claude-plugins-official","scope":"user","enabled":true}]' > "$STUB_STATE"
mkdir -p "$CFG/rules"; printf '%s\n' '<!-- ai-workflow:core-rules v0.0.1: old -->' '# old' > "$CORE"
D=$(plan_digest); export STUB_DISABLE=fail; sm apply --plan "$D" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc != 0 ] && grep -q 'rolled back: restored rules/ai-workflow-core.md' "$C/out" && grep -qx '# old' "$CORE" && no_traceback "$C/out" && ok=0
check "9k a failure after the removal restores the file" $ok
# pstack from a skills-only install (npx skills add cursor/plugins), found in <config dir>/skills
new_case f9l; echo '[]' > "$STUB_STATE"
python3 -I "$SCRIPT" plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && clean_error "$C/out" && grep -q 'no setup-pstack skill is in .*/skills' "$C/out" && ok=0
pstack_skill "$CFG" ""
python3 -I "$SCRIPT" plan > "$C/out2" 2>&1; rc2=$?
[ $ok = 0 ] && { ok=1; [ $rc2 = 0 ] && grep -q '^+feature, refactoring: sonnet high$' "$C/out2" && ok=0; }
check "9l with no pstack plugin, setup-pstack is read from <config dir>/skills, else the error names both" $ok
python3 -I "$SCRIPT" plan --core-rules-only --rule-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q -- '--core-rules-only takes none of' "$C/out" && ok=0
check "9m --core-rules-only refuses to combine with --rule-only" $ok
# Skills-only means no ai-workflow@* entry enabled outside project or local scope: a disabled one, or one enabled only in a project,
# loads no core rules in other sessions, so the file is still written (and a file of ours is kept).
new_case f9n; CORE=$CFG/rules/ai-workflow-core.md
echo '[{"id":"ai-workflow@ai-workflow","scope":"user","enabled":false,"version":"0"}]' > "$STUB_STATE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?; D=$(sed -n 's/^plan digest: //p' "$C/out")
sm apply --plan "$D" --core-rules-only > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 0 ] && [ $rc2 = 0 ] && grep -q '^\[create\] rules/ai-workflow-core.md' "$C/out" && core_ok "$CORE" && ok=0
check "9n a disabled ai-workflow plugin counts as skills-only: the core rules are written" $ok
echo '[{"id":"ai-workflow@ai-workflow","scope":"project","enabled":true,"projectPath":"/x","version":"0"},{"id":"ai-workflow@ai-workflow","scope":"local","enabled":true,"projectPath":"/y","version":"0"}]' > "$STUB_STATE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[unchanged\] rules/ai-workflow-core.md' "$C/out" && ! grep -q '^\[remove\]' "$C/out" && core_ok "$CORE" && ok=0
check "9o enabled only at project and local scope: our file is kept, not removed" $ok
# A plugin synced from the account (scope "synced") loads in every session, like user scope: it is not skills-only.
new_case f9p; CORE=$CFG/rules/ai-workflow-core.md
echo '[{"id":"ai-workflow@ai-workflow","scope":"synced","enabled":true}]' > "$STUB_STATE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[unchanged\] rules/ai-workflow-core.md: not written: the ai-workflow@ai-workflow plugin, enabled at synced scope, loads the core rules through its SessionStart hook' "$C/out" \
  && grep -q 'nothing to change' "$C/out" && [ ! -e "$CORE" ] && ok=0
check "9p enabled at synced scope counts as a plugin install: no core rules file is written" $ok
mkdir -p "$CFG/rules"; printf '%s\n' '<!-- ai-workflow:core-rules v0.0.1: old -->' '# old' > "$CORE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[remove\] rules/ai-workflow-core.md: the ai-workflow@ai-workflow plugin, enabled at synced scope' "$C/out" && ok=0
check "9q a file of ours left from a skills-only setup is removed once the plugin is synced" $ok
echo '[{"id":"ai-workflow@ai-workflow","scope":"synced","enabled":false}]' > "$STUB_STATE"; rm -f "$CORE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] rules/ai-workflow-core.md' "$C/out" && ok=0
check "9r a disabled synced entry still counts as skills-only" $ok
# Scope is compared ignoring case, and an enabled entry with no scope counts as a plugin install, named without "None".
echo '[{"id":"ai-workflow@ai-workflow","enabled":true}]' > "$STUB_STATE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[unchanged\] rules/ai-workflow-core.md: not written: the ai-workflow@ai-workflow plugin, enabled (scope not reported), loads the core rules' "$C/out" \
  && ! grep -q None "$C/out" && ok=0
check "9s an enabled entry with no scope counts as a plugin install, and the reason never says None" $ok
echo '[{"id":"ai-workflow@ai-workflow","scope":"Project","enabled":true,"projectPath":"/x"},{"id":"ai-workflow@ai-workflow","scope":"LOCAL","enabled":true,"projectPath":"/y"}]' > "$STUB_STATE"
sm plan --core-rules-only > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] rules/ai-workflow-core.md' "$C/out" && ok=0
check "9t an upper-case Project or LOCAL scope still counts as skills-only" $ok

rm -rf "$ROOT"
echo "$fails failed"
[ $fails = 0 ]
