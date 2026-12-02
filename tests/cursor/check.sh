#!/bin/bash
# Behaviour checks for the Cursor adapter: the manifest, the sessionStart hook, the cursor harness in model_setting.py
# and cursor_setup.py. Every case runs on a copy of the plugin installed into a temp HOME's ~/.cursor/plugins/local,
# with a temp XDG_CONFIG_HOME and a stub `git` first on PATH, so no real profile, setting, plugin or network is touched.
# Usage: tests/cursor/check.sh [path/to/plugins/ai-workflow]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SRC=${1:-$HERE/../../plugins/ai-workflow}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/cursor-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
BIN=$ROOT/bin
passes=0
fails=0
PY=/usr/bin/python3

mkdir -p "$BIN"
VERSION=$($PY -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$SRC/.cursor-plugin/plugin.json")

cat > "$BIN/git" <<'STUB'
#!/bin/sh
# Stub git: `clone --depth 1 <url> <dest>` makes <dest> with the probe skill the real repo ships.
echo "git $*" >> "$STUB_LOG"
# One line per call for the argv and environment checks: argument count, the destination as one argument, and the
# prompt settings.
printf 'argc=%s dest=[%s] prompt=%s ssh=[%s]\n' "$#" "$5" "${GIT_TERMINAL_PROMPT-unset}" "${GIT_SSH_COMMAND-unset}" >> "$STUB_LOG.args"
# Only where the test feeds apply's own stdin from a file (so a read can never block): is the clone's stdin empty?
if [ -n "${STUB_STDIN_LOG-}" ]; then
  if IFS= read -r line; then echo "stdin=data" >> "$STUB_STDIN_LOG"; else echo "stdin=eof" >> "$STUB_STDIN_LOG"; fi
fi
[ "$1" = clone ] || { echo "stub: unknown git $*" >&2; exit 9; }
url=$4; dest=$5
case "$url" in
  "$STUB_FAIL_URL") printf "fatal: unable to access '%s': \033[31mnetwork down\033[0m\rspoof\n" "$url" >&2; exit 128 ;;
  https://github.com/mattpocock/skills.git) probe=skills/engineering/grill-with-docs ;;
  https://github.com/cathrynlavery/diagram-design.git) probe=skills/diagram-design ;;
  *) echo "stub: unexpected url $url" >&2; exit 9 ;;
esac
mkdir -p "$dest/$probe" && touch "$dest/$probe/SKILL.md"
STUB
chmod +x "$BIN/git"

check() { # $1 name, $2 0 for pass
  if [ "$2" = 0 ]; then passes=$((passes + 1)); echo "PASS  $1"; else fails=$((fails + 1)); echo "FAIL  $1"; [ -f "$C/out" ] && sed 's/^/      /' "$C/out" | head -40; fi
}

new_case() { # a fresh HOME with Cursor's home and the plugin installed as a local plugin
  C=$ROOT/$1
  export HOME=$C/home XDG_CONFIG_HOME=$C/xdg STUB_LOG=$C/git.log STUB_FAIL_URL=none
  mkdir -p "$HOME/.cursor/plugins/local"
  cp -R "$SRC" "$HOME/.cursor/plugins/local/ai-workflow"
  P=$HOME/.cursor/plugins/local/ai-workflow
  CS=$P/skills/setup-machine/cursor_setup.py
  MS=$P/skills/model-setting/model_setting.py
  AG=$HOME/.cursor/agents
  : > "$STUB_LOG"; : > "$STUB_LOG.args"
}
realpath_of() { $PY -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
cs() { PATH="$BIN:$PATH" $PY -I "$CS" "$@"; }
ms() { $PY -I "$MS" "$@"; }
digest() { sed -n 's/^plan digest: //p' "$1"; }
set_setting() { # $@ plan args after "cursor"
  ms plan cursor "$@" > "$C/ms.plan" 2>&1 || return 1
  ms apply cursor "$@" --plan "$(digest "$C/ms.plan")" > "$C/ms.apply" 2>&1
}
pstack_cache() { # a complete marketplace install of pstack, the shape superpowers' cache has
  local d=$HOME/.cursor/plugins/cache/cursor-public/pstack/0123abc
  mkdir -p "$d/skills/poteto-mode" && touch "$d/skills/poteto-mode/SKILL.md" "$d/.cache-complete"
}
no_traceback() { ! grep -q 'Traceback' "$1"; }

# V. manifests
ok=1; v1=$($PY -I -c 'import json, sys; print(" ".join(json.load(open(p))["version"] for p in sys.argv[1:]))' \
  "$SRC/.claude-plugin/plugin.json" "$SRC/.codex-plugin/plugin.json" "$SRC/.cursor-plugin/plugin.json")
[ "$v1" = "$VERSION $VERSION $VERSION" ] && ok=0
check "V1 the Claude Code, Codex and Cursor manifests carry one version ($v1)" $ok
ok=1; $PY -I - "$SRC" > /dev/null 2>&1 <<'EOF' && ok=0
import json, os, re, sys
root = sys.argv[1]
m = json.load(open(os.path.join(root, ".cursor-plugin", "plugin.json")))
assert re.fullmatch(r"[a-z0-9]([a-z0-9.-]*[a-z0-9])?", m["name"])  # Cursor's name rule
assert m["skills"] == "./skills/" and m["rules"] == [] and m["hooks"] == "./hooks/hooks-cursor.json"
allowed = {"name", "displayName", "description", "version", "author", "publisher", "homepage", "repository",
           "license", "logo", "keywords", "capabilities", "commands", "agents", "skills", "rules", "hooks",
           "variables", "mcpServers"}
assert set(m) <= allowed and set(m["author"]) <= {"name", "email"}
h = json.load(open(os.path.join(root, "hooks", "hooks-cursor.json")))
assert h["version"] == 1 and list(h["hooks"]) == ["sessionStart"]
assert h["hooks"]["sessionStart"] == [{"command": '"${CURSOR_PLUGIN_ROOT}/hooks/session-start-cursor.sh"', "timeout": 5}]
assert os.access(os.path.join(root, "hooks", "session-start-cursor.sh"), os.X_OK)
EOF
check "V2 the Cursor manifest uses only Cursor's keys, loads no rules/ file and points its hook at the Cursor script" $ok

# H. the sessionStart hook
C=$ROOT/hook; mkdir -p "$C"
cp -R "$SRC" "$C/plugin"
CURSOR_PLUGIN_ROOT=/nonexistent "$C/plugin/hooks/session-start-cursor.sh" > "$C/out" 2> "$C/err"; rc=$?
ok=1; [ $rc = 0 ] && [ ! -s "$C/err" ] && $PY -I - "$C/out" "$C/plugin/rules/core.md" <<'EOF' && ok=0
import json, sys
d = json.load(open(sys.argv[1]))
assert list(d) == ["additional_context"] and d["additional_context"] == open(sys.argv[2]).read()
assert len(d["additional_context"]) <= 10000  # Cursor drops a larger additional_context
EOF
check "H1 the Cursor hook prints one JSON object whose additional_context is core.md, within 10,000 characters" $ok
printf '# t\nback\\slash "quote"\ttab\rcr\001ctl\n' > "$C/plugin/rules/core.md"
"$C/plugin/hooks/session-start-cursor.sh" > "$C/out" 2>&1
ok=1; $PY -I -c 'import json,sys; assert json.load(open(sys.argv[1]))["additional_context"] == "# t\nback\\slash \"quote\"\ttab\rcrctl\n"' "$C/out" 2>/dev/null && ok=0
check "H2 backslash, quote, tab and CR are escaped and other control characters dropped" $ok
printf '# t\nbad \377\376 bytes caf\303\251\n' > "$C/plugin/rules/core.md"
"$C/plugin/hooks/session-start-cursor.sh" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && $PY -I -c 'import json,sys; assert json.loads(open(sys.argv[1], "rb").read().decode("utf-8"))["additional_context"] == "# t\nbad  bytes café\n"' "$C/out" 2>/dev/null && ok=0
check "H5 bytes in core.md that are not UTF-8 are dropped; the output is still strict UTF-8 JSON and keeps valid UTF-8" $ok
mkdir -p "$C/badbin"; printf '#!/bin/sh\ncat > /dev/null\nexit 1\n' > "$C/badbin/iconv"; chmod +x "$C/badbin/iconv"
printf '# t\ncaf\303\251 ok\n\n' > "$C/plugin/rules/core.md"
PATH="$C/badbin:$PATH" "$C/plugin/hooks/session-start-cursor.sh" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && $PY -I -c 'import json,sys; assert json.loads(open(sys.argv[1], "rb").read().decode("utf-8"))["additional_context"] == "# t\ncaf ok\n\n"' "$C/out" 2>/dev/null && ok=0
check "H6 when iconv exits 1, the hook falls back to dropping non-ASCII bytes and still prints the rules" $ok
rm "$C/plugin/rules/core.md"
"$C/plugin/hooks/session-start-cursor.sh" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && $PY -I -c 'import json,sys; assert "reinstall" in json.load(open(sys.argv[1]))["additional_context"]' "$C/out" 2>/dev/null && ok=0
check "H3 with core.md missing the hook still prints JSON, naming the fix" $ok
CURSOR_PLUGIN_ROOT=/nonexistent CLAUDE_PLUGIN_ROOT= sh "$SRC/hooks/session-start.sh" > "$C/out" 2>&1
ok=1; cmp -s "$C/out" "$SRC/rules/core.md" && ok=0
check "H4 Claude Code's hook prints core.md as plain text even with CURSOR_PLUGIN_ROOT set" $ok

# M. the cursor harness in the model setting
new_case m1
set_setting --model gpt-5.5 --effort high --override verify.effort=extra-high --override pr.model='claude-x[reasoning=low]'
ok=1; [ $? = 0 ] && [ "$(ms resolve cursor verify)" = "$(printf 'model=gpt-5.5\neffort=extra-high\nagent_model=gpt-5.5')" ] \
  && ms resolve cursor pr | grep -qx 'model=claude-x\[reasoning=low\]' && ok=0
check "M1 a cursor setting applies; verify's effort override and pr's full-variant model resolve" $ok
for bad in 'turbo:effort' '[x]m:model' 'm[a=b,c=d]:model' 'm[x]:model' 'a b:model'; do
  value=${bad%:*}; field=${bad##*:}
  if [ "$field" = effort ]; then args=(--model gpt-5.5 --effort "$value"); else args=(--model "$value" --effort high); fi
  ms plan cursor "${args[@]}" > "$C/out" 2>&1; rc=$?
  ok=1; [ $rc != 0 ] && no_traceback "$C/out" && grep -q '^\[refuse\]' "$C/out" && ok=0
  check "M2 cursor $field $value is refused" $ok
done

# P. plan
new_case p0
cp -R "$SRC" "$C/src"; CS=$C/src/skills/setup-machine/cursor_setup.py
rm -rf "$HOME/.cursor"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] .cursor: the Cursor home .* is absent' "$C/out" && ok=0
check "P1 with no ~/.cursor, plan refuses and says Cursor has not run" $ok

new_case p1
CS=$ROOT/p1/src/skills/setup-machine/cursor_setup.py
cp -R "$SRC" "$ROOT/p1/src"; rm -rf "$P"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] plugins/local/ai-workflow: not installed for Cursor' "$C/out" && ok=0
check "P2 run from a checkout with no copy in plugins/local, plan refuses and names the README" $ok
mkdir -p "$P/.cursor-plugin"; printf '{"version": "0.0.1"}\n' > "$P/.cursor-plugin/plugin.json"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q "^\[refuse\] plugins/local/ai-workflow: is v0.0.1 but this setup is v$VERSION" "$C/out" && ok=0
check "P3 an installed copy of another version is refused" $ok

new_case p4
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[needs-setting\] agents: no usable cursor model setting' "$C/out" && [ ! -e "$AG" ] && ok=0
check "P4 with no cursor model setting, plan blocks with needs-setting and writes nothing" $ok

new_case p5
set_setting --model gpt-5.5 --effort high --override verify.effort=max
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ "$(grep -c '^\[create\] agents/ai-workflow-.*\.md: absent' "$C/out")" = 7 ] \
  && grep -q '^\[install\] mattpocock-skills: not found' "$C/out" \
  && grep -qx '  source: https://github.com/mattpocock/skills' "$C/out" \
  && grep -qx "  will run: git clone --depth 1 https://github.com/mattpocock/skills.git $HOME/.cursor/plugins/local/mattpocock-skills" "$C/out" \
  && grep -qx "  will run: git clone --depth 1 https://github.com/cathrynlavery/diagram-design.git $HOME/.cursor/plugins/local/diagram-design" "$C/out" \
  && grep -q '^\[manual\] pstack: not found; install it in the Cursor editor' "$C/out" \
  && grep -q '^+model: gpt-5.5\[effort=max\]$' "$C/out" && [ ! -e "$AG" ] && [ ! -s "$STUB_LOG" ] && ok=0
check "P5 plan shows 7 stage files, both clones with source and command, pstack as manual; nothing written or run" $ok
cs check > "$C/out2" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && [ "$(grep -c '^\[missing\] agents/ai-workflow-.*\.md: not written; run the ai-workflow:setup-machine skill' "$C/out2")" = 7 ] && ok=0
check "P6 before apply, check exits 1 and reports each of the 7 stage files missing" $ok

# A. apply
D=$(digest "$C/out")
cs apply --plan 0000000000000000 > "$C/out2" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && [ ! -e "$AG" ] && ok=0
check "A1 apply with a stale digest exits 3 and writes nothing" $ok
printf 'yes\nyes\n' > "$C/feed"
STUB_STDIN_LOG=$C/stdin.log cs apply --plan "$D" < "$C/feed" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ "$(ls "$AG" | wc -l | tr -d ' ')" = 7 ] \
  && grep -qx 'model: gpt-5.5\[effort=max\]' "$AG/ai-workflow-verify.md" \
  && grep -qx 'model: gpt-5.5\[effort=high\]' "$AG/ai-workflow-implement.md" \
  && grep -qx 'name: ai-workflow-implement' "$AG/ai-workflow-implement.md" \
  && grep -qx '<!-- ai-workflow:stage-agent -->' "$AG/ai-workflow-tidy.md" \
  && [ "$(wc -l < "$STUB_LOG" | tr -d ' ')" = 2 ] && grep -q '^still to do by hand: pstack' "$C/out" && ok=0
check "A2 apply writes 7 stage files with each stage's model and effort, runs both clones, leaves pstack to the person" $ok
ok=1; [ "$(grep -c '^argc=5 dest=\[.*\] prompt=0 ssh=\[ssh -o BatchMode=yes\]$' "$STUB_LOG.args")" = 2 ] \
  && [ "$(cat "$C/stdin.log")" = "$(printf 'stdin=eof\nstdin=eof')" ] && ok=0
check "A4 each clone runs with GIT_TERMINAL_PROMPT=0, a batch-mode ssh and an empty stdin (apply's own stdin held data), so no prompt can wait" $ok
$PY -I - "$AG/ai-workflow-spec.md" > /dev/null 2>&1 <<'EOF'
import re, sys
# Cursor's own reader (checks-cursor row 8): frontmatter between --- lines, key: value per line, body not empty.
text = open(sys.argv[1]).read()
m = re.match(r"^---\s*\n([\s\S]*?)\n---\s*\n?([\s\S]*)$", text, re.M)
assert m and m.group(2).strip()
keys = {}
for line in m.group(1).split("\n"):
    t = line.strip()
    if t and not t.startswith("#") and ":" in t:
        k, v = t.split(":", 1); keys[k.strip().lower()] = v.strip()
assert keys["name"] == "ai-workflow-spec" and keys["model"] == "gpt-5.5[effort=high]" and keys["description"]
EOF
ok=$?
check "A3 a stage file parses the way Cursor's subagent reader does: name, description and model" $ok

# C. check
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] pstack: not found; run the ai-workflow:setup-machine skill' "$C/out" \
  && [ "$(grep -c '^\[' "$C/out")" = 1 ] && ok=0
check "C1 check fails while pstack is not installed, and names only that" $ok
mkdir -p "$HOME/.cursor/plugins/cache/cursor-public/pstack/half/skills/poteto-mode"
touch "$HOME/.cursor/plugins/cache/cursor-public/pstack/half/skills/poteto-mode/SKILL.md"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] pstack' "$C/out" && ok=0
check "C2 a marketplace cache folder without .cache-complete does not count" $ok
pstack_cache
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^ready:' "$C/out" && ok=0
check "C3 with pstack in the marketplace cache, check exits 0" $ok
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^nothing to change$' "$C/out" && ok=0
check "C4 a second plan has nothing to change" $ok

# R. a changed setting
set_setting --model gpt-5.5 --effort low --override implement.model='gpt-6[reasoning=high]'
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && [ "$(grep -c '^\[stale\] agents/ai-workflow-.*: differs from the model setting' "$C/out")" = 7 ] && ok=0
check "R1 after a setting change, check reports every stage file stale" $ok
cs plan > "$C/out" 2>&1
cs apply --plan "$(digest "$C/out")" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -qx 'model: gpt-6\[reasoning=high\]' "$AG/ai-workflow-implement.md" \
  && grep -qx 'model: gpt-5.5\[effort=low\]' "$AG/ai-workflow-verify.md" \
  && grep -q '^backed up agents/ai-workflow-verify.md -> .*ai-workflow-backups/' "$C/out" && cs check > /dev/null 2>&1 && ok=0
check "R2 apply rewrites them with backups; a full variant is written as is" $ok

# S. refusals
new_case s1
set_setting --model gpt-5.5 --effort high
mkdir -p "$AG"; printf -- '---\nname: ai-workflow-pr\ndescription: mine\n---\nmy own agent\n' > "$AG/ai-workflow-pr.md"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] agents/ai-workflow-pr.md: exists without the ai-workflow marker' "$C/out" && ok=0
cs apply --plan "$(digest "$C/out")" > /dev/null 2>&1
grep -qx 'my own agent' "$AG/ai-workflow-pr.md" || ok=1
check "S1 a stage file without the marker is refused and never replaced" $ok
new_case s2
set_setting --model gpt-5.5 --effort high
mkdir -p "$C/elsewhere"; ln -s "$C/elsewhere" "$AG"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] agents/ai-workflow-spec.md: agents/ is a symlink' "$C/out" && ok=0
check "S2 a symlinked agents/ folder is refused (A01)" $ok
new_case s3
set_setting --model gpt-5.5 --effort high
mkdir -p "$HOME/.cursor/plugins/local/diagram-design"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] diagram-design: .*plugins/local/diagram-design exists but holds no diagram-design skill' "$C/out" && ok=0
check "S3 a dependency folder without its skill is refused, never cloned over" $ok
new_case s4
set_setting --model gpt-5.5 --effort high
mkdir -p "$HOME/.agents/skills/engineering/grill-with-docs" && touch "$HOME/.agents/skills/engineering/grill-with-docs/SKILL.md"
cs plan > "$C/out" 2>&1
ok=1; grep -q '^\[unchanged\] mattpocock-skills: found' "$C/out" && ok=0
check "S4 Matt installed into ~/.agents/skills (the npx route) counts as found" $ok
mv "$HOME/.cursor" "$C/dotfiles-cursor"; ln -s "$C/dotfiles-cursor" "$HOME/.cursor"
cs plan > "$C/out" 2>&1
ok=1; grep -q '^\[unchanged\] mattpocock-skills: found' "$C/out" && ok=0
check "S5 with ~/.cursor a symlink into a dotfiles folder, ~/.agents/skills is still looked up in the real home" $ok

# F. a failed install
new_case f1
set_setting --model gpt-5.5 --effort high
export STUB_FAIL_URL=https://github.com/mattpocock/skills.git
cs plan > "$C/out" 2>&1
cs apply --plan "$(digest "$C/out")" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q 'cursor_setup: `git clone --depth 1 https://github.com/mattpocock/skills.git .*` failed (exited 128: fatal: unable to access' "$C/out" \
  && grep -q 'Not run: git clone --depth 1 https://github.com/cathrynlavery/diagram-design.git' "$C/out" \
  && [ "$(ls "$AG" | wc -l | tr -d ' ')" = 7 ] && no_traceback "$C/out" && ok=0
check "F1 a failed clone stops the run, names what did not run, and keeps the stage files" $ok
ok=1; grep -q 'unable to access .*?\[31mnetwork down?\[0m' "$C/out" && ! grep -q "$(printf '\033')" "$C/out" \
  && ! grep -q "$(printf '\r')" "$C/out" && ok=0
check "F2 escape and carriage-return bytes in the clone's stderr are shown as ? and never reach the output raw" $ok

# L. installs never go through a shell
new_case 'l1 sp;ace $(x)'
set_setting --model gpt-5.5 --effort high
cs plan > "$C/out" 2>&1
cs apply --plan "$(digest "$C/out")" > "$C/out" 2>&1; rc=$?
RH=$(realpath_of "$HOME")
ok=1; [ $rc = 0 ] && grep -qxF "argc=5 dest=[$RH/.cursor/plugins/local/mattpocock-skills] prompt=0 ssh=[ssh -o BatchMode=yes]" "$STUB_LOG.args" \
  && grep -qxF "argc=5 dest=[$RH/.cursor/plugins/local/diagram-design] prompt=0 ssh=[ssh -o BatchMode=yes]" "$STUB_LOG.args" \
  && [ -f "$RH/.cursor/plugins/local/diagram-design/skills/diagram-design/SKILL.md" ] \
  && ! grep -nE 'shell *= *True|os\.system|os\.popen' "$CS" > /dev/null && ok=0
check "L1 with a space, ; and \$( ) in HOME, each clone gets its destination as one argument (no shell=True)" $ok

# Y. symlinks out of plugins/local, which Cursor skips (checks-cursor row 1)
new_case y1
set_setting --model gpt-5.5 --effort high
cp -R "$SRC" "$C/src"; CS=$C/src/skills/setup-machine/cursor_setup.py
mv "$P" "$C/outside"; ln -s "$C/outside" "$P"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] plugins/local/ai-workflow: is a symlink to .*, outside plugins/local, which Cursor ignores' "$C/out" && ok=0
check "Y1 plan refuses a plugins/local/ai-workflow that is a symlink out of the folder" $ok
PATH="$BIN:$PATH" $PY -I "$P/skills/setup-machine/cursor_setup.py" check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[refuse\] plugins/local/ai-workflow: is a symlink to .*outside plugins/local' "$C/out" \
  && ! grep -q '^ready' "$C/out" && no_traceback "$C/out" && ok=0
check "Y2 check run through that symlinked copy (the orchestrator's path) also exits 1 and names it" $ok
new_case y3
set_setting --model gpt-5.5 --effort high
mkdir -p "$C/dd/skills/diagram-design" && touch "$C/dd/skills/diagram-design/SKILL.md"
ln -s "$C/dd" "$HOME/.cursor/plugins/local/diagram-design"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] diagram-design: .*plugins/local/diagram-design is a symlink to .*outside plugins/local' "$C/out" \
  && ! grep -q '^\[unchanged\] diagram-design' "$C/out" && ok=0
check "Y3 a dependency symlinked in from outside plugins/local is not found; plan refuses it" $ok
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] diagram-design: not found; plugins/local/diagram-design is a symlink' "$C/out" && ok=0
check "Y4 check agrees: that dependency is missing" $ok
new_case y5
set_setting --model gpt-5.5 --effort high
mkdir -p "$HOME/.cursor/plugins/local/pstack/skills/poteto-mode" && touch "$HOME/.cursor/plugins/local/pstack/skills/poteto-mode/SKILL.md"
cs plan > "$C/out" 2>&1
cs check > "$C/out2" 2>&1; rc=$?
ok=1; grep -q '^\[manual\] pstack: not found' "$C/out" && [ $rc = 1 ] && grep -q '^\[missing\] pstack: not found' "$C/out2" && ok=0
check "Y5 a pstack copy in plugins/local does not count (it loads only from the marketplace, checks-cursor row 14)" $ok

# N. a second ai-workflow from Claude Code
new_case n1
set_setting --model gpt-5.5 --effort high
mkdir -p "$HOME/.claude"; printf '{"enabledPlugins": {"ai-workflow@ai-workflow": true, "pstack@cursor-plugins": true}}\n' > "$HOME/.claude/settings.json"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[note\] Claude Code has "ai-workflow@ai-workflow", "pstack@cursor-plugins" enabled\. .*Include third-party Plugins, Skills, and other configs' "$C/out" \
  && grep -q '^\[manual\] pstack' "$C/out" && ok=0
check "N1 Claude Code's enabled ai-workflow and pstack give one note naming Cursor's setting; pstack still counts as not found" $ok
printf '{"enabledPlugins": {"ai-workflow@ai-workflow": false}}\n' > "$HOME/.claude/settings.json"
cs plan > "$C/out" 2>&1
ok=1; ! grep -q '^\[note\]' "$C/out" && ok=0
check "N2 a disabled one gives no note" $ok
printf 'not json' > "$HOME/.claude/settings.json"
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && ! grep -q '^\[note\]' "$C/out" && no_traceback "$C/out" && ok=0
check "N3 an unreadable Claude Code settings file never blocks" $ok

rm -rf "$ROOT"
echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
