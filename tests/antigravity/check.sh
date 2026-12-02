#!/bin/bash
# Behaviour checks for the Antigravity CLI adapter: the root plugin.json, the antigravity harness in model_setting.py
# and antigravity_setup.py. Every case runs on a copy of the plugin installed into a temp HOME's
# ~/.gemini/config/plugins/ai-workflow, with a temp XDG_CONFIG_HOME and a stub `git` first on PATH, so no real
# profile, setting, plugin or network is touched. agy itself is never run.
# Usage: tests/antigravity/check.sh [path/to/plugins/ai-workflow]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SRC=${1:-$HERE/../../plugins/ai-workflow}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/antigravity-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
BIN=$ROOT/bin
passes=0
fails=0
PY=/usr/bin/python3

mkdir -p "$BIN"
# Before anything runs: a temp HOME and XDG_CONFIG_HOME, so even the manifest checks never see a real profile.
# Each case then gets its own (new_case).
export HOME=$ROOT/home XDG_CONFIG_HOME=$ROOT/xdg
mkdir -p "$HOME"
VERSION=$($PY -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$SRC/plugin.json")

cat > "$BIN/git" <<'STUB'
#!/bin/sh
# Stub git: `clone --depth 1 <url> <dest>` makes <dest> with the probe skill the real repo ships, where it ships it.
echo "git $*" >> "$STUB_LOG"
printf 'argc=%s dest=[%s] prompt=%s ssh=[%s]\n' "$#" "$5" "${GIT_TERMINAL_PROMPT-unset}" "${GIT_SSH_COMMAND-unset}" >> "$STUB_LOG.args"
if [ -n "${STUB_STDIN_LOG-}" ]; then
  if IFS= read -r line; then echo "stdin=data" >> "$STUB_STDIN_LOG"; else echo "stdin=eof" >> "$STUB_STDIN_LOG"; fi
fi
[ "$1" = clone ] || { echo "stub: unknown git $*" >&2; exit 9; }
url=$4; dest=$5
case "$url" in
  "$STUB_FAIL_URL") printf "fatal: unable to access '%s': \033[31mnetwork down\033[0m\rspoof\n" "$url" >&2; exit 128 ;;
  https://github.com/mattpocock/skills.git) probe=skills/engineering/grill-with-docs ;;
  https://github.com/cursor/plugins.git) probe=pstack/skills/poteto-mode ;;
  https://github.com/cathrynlavery/diagram-design.git) probe=skills/diagram-design ;;
  *) echo "stub: unexpected url $url" >&2; exit 9 ;;
esac
mkdir -p "$dest/$probe" && touch "$dest/$probe/SKILL.md"
STUB
chmod +x "$BIN/git"

check() { # $1 name, $2 0 for pass
  if [ "$2" = 0 ]; then passes=$((passes + 1)); echo "PASS  $1"; else fails=$((fails + 1)); echo "FAIL  $1"; [ -f "$C/out" ] && sed 's/^/      /' "$C/out" | head -40; fi
}

new_case() { # a fresh HOME with agy's config folder and the plugin installed where `agy plugin install` puts it
  C=$ROOT/$1
  export HOME=$C/home XDG_CONFIG_HOME=$C/xdg STUB_LOG=$C/git.log STUB_FAIL_URL=none
  G=$HOME/.gemini/config
  mkdir -p "$G/plugins"
  cp -R "$SRC" "$G/plugins/ai-workflow"
  P=$G/plugins/ai-workflow
  AS=$P/skills/setup-machine/antigravity_setup.py
  MS=$P/skills/model-setting/model_setting.py
  AG=$G/agents
  RULE=$G/rules/ai-workflow-core.md
  SJ=$G/skills.json
  : > "$STUB_LOG"; : > "$STUB_LOG.args"
}
realpath_of() { $PY -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$1"; }
as() { PATH="$BIN:$PATH" $PY -I "$AS" "$@"; }
ms() { $PY -I "$MS" "$@"; }
digest() { sed -n 's/^plan digest: //p' "$1"; }
set_setting() { # $@ plan args after "antigravity"
  ms plan antigravity "$@" > "$C/ms.plan" 2>&1 || return 1
  ms apply antigravity "$@" --plan "$(digest "$C/ms.plan")" > "$C/ms.apply" 2>&1
}
no_traceback() { ! grep -q 'Traceback' "$1"; }
apply_all() { as plan > "$C/plan" 2>&1; as apply --plan "$(digest "$C/plan")" > "$C/out" 2>&1; }

# V. manifests
ok=1; v1=$($PY -I -c 'import json, sys; print(" ".join(json.load(open(p))["version"] for p in sys.argv[1:]))' \
  "$SRC/.claude-plugin/plugin.json" "$SRC/.codex-plugin/plugin.json" "$SRC/.cursor-plugin/plugin.json" "$SRC/plugin.json")
[ "$v1" = "$VERSION $VERSION $VERSION $VERSION" ] && ok=0
check "V1 the Claude Code, Codex, Cursor and Antigravity manifests carry one version ($v1)" $ok
ok=1; $PY -I - "$SRC" > /dev/null 2>&1 <<'EOF' && ok=0
import json, os, re, sys
root = sys.argv[1]
m = json.load(open(os.path.join(root, "plugin.json")))
assert re.fullmatch(r"[a-z0-9]+(-[a-z0-9]+)*", m["name"])  # Antigravity's name rule
# Antigravity's manifest schema has additionalProperties false: only its documented keys.
allowed = {"name", "displayName", "description", "version", "disabled", "logo", "suggestedPrompts", "skills", "author",
           "homepage", "repository", "license", "keywords", "extensions"}
assert set(m) <= allowed and m["skills"] == "./skills/"
# agy 1.0.5 reads only the root plugin.json; a second manifest would be one more file to keep in step.
assert not os.path.exists(os.path.join(root, ".antigravity-plugin"))
EOF
check "V2 the root plugin.json uses only Antigravity's documented keys and its name rule" $ok

# M. the antigravity harness in the model setting
new_case m1
set_setting --model gemini-3.8-pro --effort high --override verify.model=flash --override verify.effort=low --override spec.model=pro --override pr.model=flash_lite
ok=1; [ $? = 0 ] && [ "$(ms resolve antigravity verify)" = "$(printf 'model=flash\neffort=low\nagent_model=flash')" ] \
  && [ "$(ms resolve antigravity implement)" = "$(printf 'model=gemini-3.8-pro\neffort=high\nagent_model=inherit')" ] \
  && ms resolve antigravity spec | grep -qx 'agent_model=pro' && ms resolve antigravity pr | grep -qx 'agent_model=flash_lite' && ok=0
check "M1 an antigravity setting resolves: flash_lite, flash and pro reach agent_model, any other model is inherit" $ok
ms plan antigravity --model gemini-3.8-pro --effort high --override verify.model=flash --override verify.effort=low \
  --override pr.model=gemini-x > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -qx '\[note\] no effect on antigravity: default effort high: a subagent takes no effort; .*' "$C/out" \
  && grep -q '^\[note\] no effect on antigravity: default model gemini-3.8-pro: a subagent takes only flash_lite, flash or pro' "$C/out" \
  && grep -qx '\[note\] no effect on antigravity: verify.effort low: a subagent takes no effort' "$C/out" \
  && grep -q '^\[note\] no effect on antigravity: pr.model gemini-x: a subagent takes only flash_lite, flash or pro; pr runs as inherit' "$C/out" \
  && ! grep -q 'verify.model' "$C/out" && [ "$(grep -c '^\[note\]' "$C/out")" = 4 ] && ok=0
check "M2 plan lists every value with no effect (each effort, each model other than flash_lite, flash or pro) and saves them anyway" $ok
ms notes antigravity > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ "$(grep -c '^\[note\] no effect on antigravity: ' "$C/out")" = 3 ] && grep -q 'verify.effort low' "$C/out" && ok=0
check "M3 \`notes antigravity\` prints the same lines for the saved setting, for the orchestrator's once-per-feature notice" $ok
ms plan codex --model gpt-5.5 --effort high > "$C/out" 2>&1
ok=1; ! grep -q '^\[note\]' "$C/out" && ok=0
check "M4 a harness that honours every value gets no note" $ok
for bad in 'ultra:effort' 'pro#x:model' 'a b:model'; do
  value=${bad%:*}; field=${bad##*:}
  if [ "$field" = effort ]; then args=(--model flash --effort "$value"); else args=(--model "$value" --effort high); fi
  ms plan antigravity "${args[@]}" > "$C/out" 2>&1; rc=$?
  ok=1; [ $rc = 2 ] && no_traceback "$C/out" && grep -q '^\[refuse\]' "$C/out" && ok=0
  check "M5 antigravity $field $value is refused" $ok
done

# P. plan
new_case p0
cp -R "$SRC" "$C/src"; AS=$C/src/skills/setup-machine/antigravity_setup.py
rm -rf "$HOME/.gemini"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] .gemini/config: the agy config folder .* is absent' "$C/out" && ok=0
check "P1 with no ~/.gemini/config, plan refuses and says agy has not run" $ok

new_case p1
cp -R "$SRC" "$C/src"; AS=$C/src/skills/setup-machine/antigravity_setup.py
rm -rf "$P"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q "^\[refuse\] plugins/ai-workflow: not installed for agy; run \`agy plugin install \".*/src\"\`" "$C/out" && ok=0
check "P2 run from a checkout that agy has not installed, plan refuses and names the install command" $ok
mkdir -p "$P"; printf '{"version": "0.0.1"}\n' > "$P/plugin.json"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q "^\[refuse\] plugins/ai-workflow: is v0.0.1 but this setup is v$VERSION" "$C/out" && ok=0
check "P3 an installed copy of another version is refused" $ok

new_case p4
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[needs-setting\] agents: no usable antigravity model setting' "$C/out" && [ ! -e "$AG" ] && ok=0
check "P4 with no antigravity model setting, plan blocks with needs-setting and writes nothing" $ok

new_case p5
set_setting --model gemini-3.8-pro --effort high --override verify.model=flash
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] rules/ai-workflow-core.md: absent' "$C/out" && grep -q '^+trigger: always_on$' "$C/out" \
  && [ "$(grep -c '^\[create\] agents/ai-workflow-.*\.md: absent' "$C/out")" = 7 ] && grep -q '^+model: flash$' "$C/out" \
  && [ "$(grep -c '^\[install\] ' "$C/out")" = 3 ] \
  && grep -qx '  source: https://github.com/cursor/plugins' "$C/out" \
  && grep -qx "  will run: git clone --depth 1 https://github.com/mattpocock/skills.git $(realpath_of "$G")/ai-workflow-deps/mattpocock-skills" "$C/out" \
  && grep -q '^\[create\] skills.json: absent' "$C/out" && grep -q '^\[note\] no effect on antigravity: default effort high' "$C/out" \
  && [ ! -e "$AG" ] && [ ! -e "$RULE" ] && [ ! -e "$SJ" ] && [ ! -s "$STUB_LOG" ] && ok=0
check "P5 plan shows the core rule, 7 stage files, 3 clones with source and command, skills.json and the notes; nothing written or run" $ok
as check > "$C/out2" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] rules/ai-workflow-core.md: not written' "$C/out2" \
  && [ "$(grep -c '^\[missing\] agents/ai-workflow-.*\.md: not written; run the ai-workflow:setup-machine skill' "$C/out2")" = 7 ] \
  && [ "$(grep -c '^\[missing\] .*: not found; run' "$C/out2")" = 3 ] && ok=0
check "P6 before apply, check exits 1 and reports the rule, each stage file and each dependency missing" $ok

# A. apply
D=$(digest "$C/out")
as apply --plan 0000000000000000 > "$C/out2" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && [ ! -e "$AG" ] && ok=0
check "A1 apply with a stale digest exits 3 and writes nothing" $ok
printf 'yes\nyes\nyes\n' > "$C/feed"
STUB_STDIN_LOG=$C/stdin.log as apply --plan "$D" < "$C/feed" > "$C/out" 2>&1; rc=$?
RG=$(realpath_of "$G")
ok=1; [ $rc = 0 ] && [ "$(ls "$AG" | wc -l | tr -d ' ')" = 7 ] \
  && grep -qx 'model: flash' "$AG/ai-workflow-verify.md" && grep -qx 'model: inherit' "$AG/ai-workflow-implement.md" \
  && grep -qx 'name: ai-workflow-implement' "$AG/ai-workflow-implement.md" \
  && [ "$(wc -l < "$STUB_LOG" | tr -d ' ')" = 3 ] \
  && $PY -I -c 'import json,sys; d=json.load(open(sys.argv[1])); assert [e["path"] for e in d["entries"]] == [sys.argv[2]+"/ai-workflow-deps/mattpocock-skills/skills/engineering", sys.argv[2]+"/ai-workflow-deps/mattpocock-skills/skills/productivity", sys.argv[2]+"/ai-workflow-deps/pstack/pstack/skills", sys.argv[2]+"/ai-workflow-deps/diagram-design/skills"]' "$SJ" "$RG" \
  && ok=0
check "A2 apply writes 7 stage files (flash for verify, inherit elsewhere), runs the 3 clones and registers their skill folders" $ok
ok=1; $PY -I - "$RULE" "$P/rules/core.md" "$VERSION" <<'EOF' && ok=0
import sys
rule, core, version = open(sys.argv[1]).read(), open(sys.argv[2]).read(), sys.argv[3]
head = "---\ntrigger: always_on\ndescription: ai-workflow core rules, loaded into every session.\n---\n"
assert rule.startswith(head)
marker, blank, body = rule[len(head):].partition("\n\n")
assert marker.startswith(f"<!-- ai-workflow:core-rules v{version}:") and marker.endswith("-->") and body == core
assert len(rule.encode()) <= 24000  # Antigravity's per-file rule limit
EOF
check "A3 the rule is core.md word for word under always_on frontmatter and a versioned marker, inside the 24 KB rule limit" $ok
ok=1; [ "$(grep -c '^argc=5 dest=\[.*\] prompt=0 ssh=\[ssh -o BatchMode=yes\]$' "$STUB_LOG.args")" = 3 ] \
  && [ "$(cat "$C/stdin.log")" = "$(printf 'stdin=eof\nstdin=eof\nstdin=eof')" ] && ok=0
check "A4 each clone runs with GIT_TERMINAL_PROMPT=0, a batch-mode ssh and an empty stdin (apply's own stdin held data)" $ok
$PY -I - "$AG/ai-workflow-spec.md" > /dev/null 2>&1 <<'EOF'
import re, sys
text = open(sys.argv[1]).read()
m = re.match(r"^---\n([\s\S]*?)\n---\n([\s\S]*)$", text)
assert m and m.group(2).strip()
keys = dict(line.split(": ", 1) for line in m.group(1).split("\n"))
assert set(keys) == {"name", "description", "model"} and keys["name"] == "ai-workflow-spec" and keys["model"] == "inherit"
EOF
ok=$?
check "A5 a stage file's frontmatter is name, description and model (Antigravity's subagent keys), nothing else" $ok

# C. check, and check and plan agreeing
as check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^ready:' "$C/out" && ok=0
check "C1 after apply, check exits 0" $ok
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^nothing to change$' "$C/out" && ok=0
check "C2 a second plan has nothing to change" $ok
$PY -I - "$SJ" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1])); d["entries"] = [e for e in d["entries"] if "diagram-design" not in e["path"]]
open(sys.argv[1], "w").write(json.dumps(d))
EOF
as check > "$C/out2" 2>&1; rc=$?
as plan > "$C/out" 2>&1; rc2=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] diagram-design: cloned but not registered in skills.json' "$C/out2" \
  && [ $rc2 = 0 ] && grep -q '^\[unchanged\] diagram-design: cloned in .*; skills.json gains its skill folders below' "$C/out" \
  && grep -q '^\[replace\] skills.json: adds' "$C/out" && ! grep -q '^\[install\]' "$C/out" && ok=0
check "C3 a clone that skills.json lost: check says not registered and plan re-adds only the entry (one reading for both)" $ok
as apply --plan "$(digest "$C/out")" > "$C/out" 2>&1
ok=1; as check > /dev/null 2>&1 && grep -q 'ai-workflow-deps/diagram-design/skills' "$SJ" && [ "$(wc -l < "$STUB_LOG" | tr -d ' ')" = 3 ] && ok=0
check "C4 applying it registers the entry again with no new clone, and check passes" $ok

# R. a changed setting, a plugin update
set_setting --model gemini-3.8-flash --effort low --override implement.model=pro
as check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && [ "$(grep -c '^\[stale\] agents/ai-workflow-.*: differs from the model setting' "$C/out")" = 2 ] && ok=0
check "R1 after a setting change, check reports the two stage files whose model changed (verify, implement) stale" $ok
as plan > "$C/out" 2>&1
as apply --plan "$(digest "$C/out")" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -qx 'model: pro' "$AG/ai-workflow-implement.md" && grep -qx 'model: inherit' "$AG/ai-workflow-verify.md" \
  && grep -q '^backed up agents/ai-workflow-verify.md -> .*ai-workflow-backups/' "$C/out" && as check > /dev/null 2>&1 && ok=0
check "R2 apply rewrites them with backups" $ok
sed -i.bak "s/core-rules v$VERSION/core-rules v0.0.1/" "$RULE" && rm -f "$RULE.bak"
as check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[stale\] rules/ai-workflow-core.md: differs from this version' "$C/out" && ok=0
check "R3 a core rule written by another version is stale, so a plugin update shows in check" $ok

# S. refusals and symlinks (A01)
new_case s1
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$G/rules"; printf -- '---\ntrigger: always_on\n---\nmy own rule\n' > "$RULE"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] rules/ai-workflow-core.md: exists without the ai-workflow marker' "$C/out" && ok=0
as apply --plan "$(digest "$C/out")" > /dev/null 2>&1
grep -qx 'my own rule' "$RULE" || ok=1
check "S1 a rule file of that name without the marker is refused and never replaced" $ok
new_case s2
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$C/elsewhere"; ln -s "$C/elsewhere" "$AG"
as plan > "$C/out" 2>&1; rc=$?
as apply --plan "$(digest "$C/out")" > /dev/null 2>&1
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] agents/ai-workflow-spec.md: agents/ is a symlink' "$C/out" && [ -z "$(ls "$C/elsewhere")" ] && ok=0
check "S2 a symlinked agents/ folder is refused and nothing is written through it" $ok
new_case s3
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$C/elsewhere"; ln -s "$C/elsewhere" "$G/rules"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] rules/ai-workflow-core.md: rules/ is a symlink' "$C/out" && ok=0
check "S3 a symlinked rules/ folder is refused" $ok
new_case s4
set_setting --model gemini-3.8-pro --effort high
printf '{"entries": [{"path": "/mine"}], "exclude": ["x"]}\n' > "$C/real.json"; ln -s "$C/real.json" "$SJ"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] skills.json: .*symlink' "$C/out" && ok=0
check "S4 a symlinked skills.json is refused" $ok
rm "$SJ"; cp "$C/real.json" "$SJ"
apply_all; rc=$?
ok=1; [ $rc = 0 ] && $PY -I -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["exclude"]==["x"] and d["entries"][0]=={"path":"/mine"} and len(d["entries"])==5' "$SJ" \
  && grep -q '^backed up skills.json -> ' "$C/out" && ok=0
check "S5 an existing skills.json keeps every key and entry; ours are added after them, with a backup" $ok
new_case s6
set_setting --model gemini-3.8-pro --effort high
printf 'not json' > "$SJ"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] skills.json: is not valid JSON' "$C/out" && no_traceback "$C/out" && ok=0
check "S6 a skills.json that is not JSON is refused, never overwritten" $ok
new_case s7
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$G/ai-workflow-deps/diagram-design"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] diagram-design: .*ai-workflow-deps/diagram-design exists but holds no diagram-design skill' "$C/out" && ok=0
check "S7 a dependency folder without its skill is refused, never cloned over" $ok
new_case s8
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$G/skills/grill-with-docs" && touch "$G/skills/grill-with-docs/SKILL.md"
mkdir -p "$G/plugins/pstack/skills/poteto-mode" && touch "$G/plugins/pstack/skills/poteto-mode/SKILL.md"
as plan > "$C/out" 2>&1
ok=1; grep -q '^\[unchanged\] mattpocock-skills: found' "$C/out" && grep -q '^\[unchanged\] pstack: found' "$C/out" \
  && [ "$(grep -c '^\[install\]' "$C/out")" = 1 ] && ok=0
check "S8 Matt in the global skills folder and an agy-installed pstack plugin count as found" $ok
new_case s9
set_setting --model gemini-3.8-pro --effort high
rm "$P/rules/core.md"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^antigravity_setup: cannot read the core rules .*core.md' "$C/out" && [ ! -e "$RULE" ] && no_traceback "$C/out" && ok=0
check "S9 with core.md unreadable, plan stops with a message instead of planning an empty rule" $ok
new_case s10
set_setting --model gemini-3.8-pro --effort high
for probe in grill-with-docs poteto-mode diagram-design; do mkdir -p "$G/skills/$probe" && touch "$G/skills/$probe/SKILL.md"; done
printf 'not json' > "$SJ"
apply_all; rc=$?
as plan > "$C/out2" 2>&1; rc2=$?
as check > "$C/out3" 2>&1; rc3=$?
ok=1; [ $rc = 0 ] && [ $rc2 = 0 ] && grep -q '^nothing to change$' "$C/out2" && ! grep -q 'skills.json' "$C/out2" \
  && [ $rc3 = 0 ] && grep -q '^ready:' "$C/out3" && [ "$(cat "$SJ")" = 'not json' ] && ok=0
check "S10 with every dependency found elsewhere, a skills.json that is not JSON is not ours to fix: plan and check both pass" $ok
rm -rf "$G/skills/diagram-design"
as plan > "$C/out2" 2>&1; rc2=$?
as check > "$C/out3" 2>&1; rc3=$?
ok=1; [ $rc2 = 2 ] && grep -q '^\[refuse\] skills.json: is not valid JSON' "$C/out2" \
  && [ $rc3 = 1 ] && grep -q '^\[refuse\] skills.json: is not valid JSON' "$C/out3" && ok=0
check "S11 once a dependency needs an entry, plan and check both refuse that skills.json" $ok

# Y. symlinks out of the folders agy reads, or git writes into
new_case y1
set_setting --model gemini-3.8-pro --effort high
cp -R "$SRC" "$C/src"; AS=$C/src/skills/setup-machine/antigravity_setup.py
mv "$P" "$C/outside"; ln -s "$C/outside" "$P"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] plugins/ai-workflow: is a symlink to .*, outside plugins' "$C/out" && ok=0
check "Y1 plan refuses a plugins/ai-workflow that is a symlink out of plugins/" $ok
PATH="$BIN:$PATH" $PY -I "$P/skills/setup-machine/antigravity_setup.py" check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[refuse\] plugins/ai-workflow: is a symlink' "$C/out" && ! grep -q '^ready' "$C/out" && ok=0
check "Y2 check run through that symlinked copy also exits 1 and names it" $ok
new_case y3
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$C/dd/skills/diagram-design" "$G/ai-workflow-deps" && touch "$C/dd/skills/diagram-design/SKILL.md"
ln -s "$C/dd" "$G/ai-workflow-deps/diagram-design"
as plan > "$C/out" 2>&1; rc=$?
as check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] diagram-design: .*ai-workflow-deps/diagram-design is a symlink to .*outside ai-workflow-deps' "$C/out" \
  && [ $rc2 = 1 ] && grep -q '^\[missing\] diagram-design: not found; .*is a symlink' "$C/out2" && ok=0
check "Y3 a dependency symlinked in from outside ai-workflow-deps is refused by plan and missing in check" $ok
new_case y4
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$C/elsewhere"; ln -s "$C/elsewhere" "$G/ai-workflow-deps"
as plan > "$C/out" 2>&1; rc=$?
as apply --plan "$(digest "$C/out")" > /dev/null 2>&1
ok=1; [ $rc = 2 ] && [ "$(grep -c '^\[refuse\] .*ai-workflow-deps is a symlink' "$C/out")" = 3 ] && [ ! -s "$STUB_LOG" ] && ok=0
check "Y4 a symlinked ai-workflow-deps folder is refused and no clone runs into it" $ok

# F. a failed install
new_case f1
set_setting --model gemini-3.8-pro --effort high
export STUB_FAIL_URL=https://github.com/cursor/plugins.git
apply_all; rc=$?
ok=1; [ $rc = 1 ] && grep -q 'antigravity_setup: `git clone --depth 1 https://github.com/cursor/plugins.git .*` failed (exited 128: fatal: unable to access' "$C/out" \
  && grep -q 'Not run: git clone --depth 1 https://github.com/cathrynlavery/diagram-design.git' "$C/out" \
  && grep -q 'skills.json was not changed' "$C/out" && [ ! -e "$SJ" ] \
  && [ "$(ls "$AG" | wc -l | tr -d ' ')" = 7 ] && [ -f "$RULE" ] && no_traceback "$C/out" && ok=0
check "F1 a failed clone stops the run, names what did not run, keeps the rule and stage files and leaves skills.json alone" $ok
ok=1; grep -q 'unable to access .*?\[31mnetwork down?\[0m' "$C/out" && ! grep -q "$(printf '\033')" "$C/out" \
  && ! grep -q "$(printf '\r')" "$C/out" && ok=0
check "F2 escape and carriage-return bytes in the clone's stderr are shown as ? and never reach the output raw" $ok

# L. installs never go through a shell
new_case 'l1 sp;ace $(x)'
set_setting --model gemini-3.8-pro --effort high
apply_all; rc=$?
RG=$(realpath_of "$G")
ok=1; [ $rc = 0 ] && grep -qxF "argc=5 dest=[$RG/ai-workflow-deps/diagram-design] prompt=0 ssh=[ssh -o BatchMode=yes]" "$STUB_LOG.args" \
  && [ -f "$RG/ai-workflow-deps/pstack/pstack/skills/poteto-mode/SKILL.md" ] \
  && ! grep -nE 'shell *= *True|os\.system|os\.popen' "$AS" "$(dirname "$AS")/cursor_setup.py" > /dev/null && ok=0
check "L1 with a space, ; and \$( ) in HOME, each clone gets its destination as one argument (no shell)" $ok

# D. skill depth in the user skills folders (fix round 1, M1): agy loads <folder>/<skill>/SKILL.md, one level down
new_case d1
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$G/skills/mattpocock-skills/skills/engineering/grill-with-docs" "$HOME/.gemini/skills/plugins/pstack/skills/poteto-mode" \
  "$HOME/.gemini/antigravity-cli/skills/diagram-design/skills/diagram-design"
touch "$G/skills/mattpocock-skills/skills/engineering/grill-with-docs/SKILL.md" \
  "$HOME/.gemini/skills/plugins/pstack/skills/poteto-mode/SKILL.md" \
  "$HOME/.gemini/antigravity-cli/skills/diagram-design/skills/diagram-design/SKILL.md"
as plan > "$C/out" 2>&1; rc=$?
as check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 0 ] && [ "$(grep -c '^\[install\]' "$C/out")" = 3 ] && [ $rc2 = 1 ] \
  && [ "$(grep -cE '^\[missing\] (mattpocock-skills|pstack|diagram-design): not found' "$C/out2")" = 3 ] && ok=0
check "D1 a whole repo nested in a user skills folder is not a loaded skill: plan clones all 3 and check reports all 3 missing" $ok
new_case d2
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$HOME/.gemini/antigravity-cli/skills/grill-with-docs" "$HOME/.gemini/skills/poteto-mode" "$G/skills/diagram-design"
touch "$HOME/.gemini/antigravity-cli/skills/grill-with-docs/SKILL.md" "$HOME/.gemini/skills/poteto-mode/SKILL.md" \
  "$G/skills/diagram-design/SKILL.md"
as plan > "$C/out" 2>&1; rc=$?
as check > "$C/out2" 2>&1
ok=1; [ $rc = 0 ] && [ "$(grep -c '^\[unchanged\] .*: found$' "$C/out")" = 3 ] && ! grep -q '^\[install\]' "$C/out" \
  && ! grep -q 'skills.json' "$C/out" && ! grep -qE '^\[missing\] (mattpocock-skills|pstack|diagram-design)' "$C/out2" && ok=0
check "D2 a skill one level down in each of the three user skills folders is found by both plan and check" $ok

# E. a dependency registered in part (fix round 1, L1)
new_case e1
set_setting --model gemini-3.8-pro --effort high
apply_all
$PY -I -c 'import json, sys; p = sys.argv[1]; d = json.load(open(p)); d["entries"] = [e for e in d["entries"] if not e["path"].endswith("mattpocock-skills/skills/productivity")]; open(p, "w").write(json.dumps(d, indent=2) + "\n")' "$SJ"
as check > "$C/out2" 2>&1; rc=$?
as plan > "$C/out" 2>&1; rc2=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] mattpocock-skills: cloned but not registered in skills.json' "$C/out2" \
  && [ $rc2 = 0 ] && [ "$(grep -c '^+ *"path"' "$C/out")" = 1 ] && grep -q '^+ *"path": ".*mattpocock-skills/skills/productivity"' "$C/out" && ok=0
check "E1 with one of Matt's two entries gone, check says not registered and plan adds only the missing one" $ok
as apply --plan "$(digest "$C/out")" > /dev/null 2>&1
ok=1; as check > /dev/null 2>&1 && $PY -I -c 'import json, sys; p = [e["path"] for e in json.load(open(sys.argv[1]))["entries"]]; assert len(p) == 4 == len(set(p))' "$SJ" && ok=0
check "E2 after apply each of the 4 entries is there once and check passes" $ok

# N. a default model a subagent takes (fix round 1, L2)
for m in flash_lite flash pro; do
  new_case "n-$m"
  set_setting --model "$m" --effort high
  ms notes antigravity > "$C/notes" 2>&1
  apply_all; rc=$?
  ok=1; [ $rc = 0 ] && ! grep -q 'default model' "$C/notes" "$C/plan" && grep -q 'default effort high' "$C/notes" \
    && [ "$(grep -lx "model: $m" "$AG"/ai-workflow-*.md | wc -l | tr -d ' ')" = 7 ] && ok=0
  check "N1 default model $m: no default-model note, and all 7 stage files say model: $m" $ok
done

# S. symlinked rule and stage files (fix round 1, L5)
new_case s12
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$G/rules"; printf '<!-- ai-workflow:core-rules v0.0.1 -->\nmine\n' > "$C/rule.md"; ln -s "$C/rule.md" "$RULE"
as plan > "$C/out" 2>&1; rc=$?
as apply --plan "$(digest "$C/out")" > /dev/null 2>&1
as check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] rules/ai-workflow-core.md: target is a symlink' "$C/out" && [ $rc2 = 1 ] \
  && grep -q '^\[refuse\] rules/ai-workflow-core.md: target is a symlink' "$C/out2" && [ -L "$RULE" ] \
  && [ "$(cat "$C/rule.md")" = "$(printf '<!-- ai-workflow:core-rules v0.0.1 -->\nmine')" ] && ok=0
check "S12 a symlinked rule file is refused by plan and check, even with our marker, and its target is never written" $ok
new_case s13
set_setting --model gemini-3.8-pro --effort high
mkdir -p "$AG"; printf '<!-- ai-workflow:stage-agent -->\nmine\n' > "$C/spec.md"; ln -s "$C/spec.md" "$AG/ai-workflow-spec.md"
as plan > "$C/out" 2>&1; rc=$?
as apply --plan "$(digest "$C/out")" > /dev/null 2>&1
as check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] agents/ai-workflow-spec.md: target is a symlink' "$C/out" && [ $rc2 = 1 ] \
  && grep -q '^\[refuse\] agents/ai-workflow-spec.md: target is a symlink' "$C/out2" && [ -L "$AG/ai-workflow-spec.md" ] \
  && [ "$(cat "$C/spec.md")" = "$(printf '<!-- ai-workflow:stage-agent -->\nmine')" ] && ok=0
check "S13 a symlinked stage file is refused by plan and check, even with our marker, and its target is never written" $ok

# J. skills.json size, nesting and layout (fix round 1, L4)
new_case j1
set_setting --model gemini-3.8-pro --effort high
$PY -I -c 'import sys; open(sys.argv[1], "w").write("{\"entries\": [" + ",".join(["{\"path\": \"/x\"}"] * 80000) + "]}")' "$SJ"
as plan > "$C/out" 2>&1; rc=$?
as check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] skills.json: is larger than 1048576 bytes' "$C/out" && [ "$(wc -c < "$C/out")" -lt 20000 ] \
  && [ $rc2 = 1 ] && grep -q '^\[refuse\] skills.json: is larger than 1048576 bytes' "$C/out2" && no_traceback "$C/out" && ok=0
check "J1 a skills.json over 1 MiB is refused in one line by plan and check, never read into the plan" $ok
new_case j5
set_setting --model gemini-3.8-pro --effort high
$PY -I -c 'import sys; open(sys.argv[1], "wb").write(b"\xff" * 2097152)' "$SJ"
as plan > "$C/out" 2>&1; rc=$?
as check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] skills.json: is larger than 1048576 bytes' "$C/out" && ! grep -q 'not UTF-8' "$C/out" \
  && [ $rc2 = 1 ] && grep -q '^\[refuse\] skills.json: is larger than 1048576 bytes' "$C/out2" && no_traceback "$C/out" && ok=0
check "J5 a 2 MiB skills.json of invalid UTF-8 is refused by its size before the read, not as not UTF-8" $ok
new_case j2
set_setting --model gemini-3.8-pro --effort high
$PY -I -c 'import sys; open(sys.argv[1], "w").write("[" * 100000 + "]" * 100000)' "$SJ"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] skills.json: is nested too deeply' "$C/out" && no_traceback "$C/out" && ok=0
check "J2 a skills.json nested too deeply is refused with that reason" $ok
new_case j2b
set_setting --model gemini-3.8-pro --effort high
$PY -I -c 'import sys; open(sys.argv[1], "w").write("{\"entries\": [], \"x\": " + "[" * 64 + "]" * 64 + "}")' "$SJ"
as plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] skills.json: is nested too deeply' "$C/out" && no_traceback "$C/out" && ok=0
check "J2b a valid skills.json nested 65 deep is refused by the depth cap of 64" $ok
new_case j3
set_setting --model gemini-3.8-pro --effort high
printf '{\n    "entries": [\n        {\n            "path": "/mine"\n        }\n    ]\n}\n' > "$SJ"
apply_all; rc=$?
ok=1; [ $rc = 0 ] && ! grep -q '^-[^-]' "$C/plan" && grep -qx '        },' "$SJ" && grep -q '^            "path": ".*diagram-design/skills"$' "$SJ" && ok=0
check "J3 a 4-space skills.json keeps its indent: the plan's diff only adds lines" $ok
new_case j4
set_setting --model gemini-3.8-pro --effort high
printf '{"entries": [{"path": "/mine"}]}' > "$SJ"
apply_all; rc=$?
ok=1; [ $rc = 0 ] && [ "$(wc -l < "$SJ" | tr -d ' ')" = 0 ] && grep -q '^{"entries": \[{"path": "/mine"}, {"path": ' "$SJ" && ok=0
check "J4 a one-line skills.json stays one line" $ok

rm -rf "$ROOT"
echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
