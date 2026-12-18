#!/bin/bash
# Behaviour checks for the Pi adapter: the repo root's package.json (Pi's manifest), the pi harness in
# model_setting.py, pi_setup.py and harness/pi.md. Every case runs on a copy of the package laid out as
# `pi install` lays it out, with a temp HOME, PI_CODING_AGENT_DIR and XDG_CONFIG_HOME, and stub `pi` and `git` first
# on PATH, so no real profile, setting, package or network is touched. Pi itself is never run.
# Usage: tests/pi/check.sh [path/to/repo-root]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
REPO=${1:-$HERE/../..}
SRC=$REPO/plugins/ai-workflow
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/pi-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
BIN=$ROOT/bin
passes=0
fails=0
PY=/usr/bin/python3
[ -x "$PY" ] || PY=$(command -v python3)

mkdir -p "$BIN"
export HOME=$ROOT/home XDG_CONFIG_HOME=$ROOT/xdg PI_CODING_AGENT_DIR=$ROOT/agent
mkdir -p "$HOME"
VERSION=$($PY -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$SRC/plugin.json")

cat > "$BIN/git" <<'STUB'
#!/bin/sh
# Stub git: `clone --depth 1 <url> <dest>` makes <dest> with the probe skill the real repo ships, where it ships it.
echo "git $*" >> "$STUB_LOG"
[ "$1" = clone ] || { echo "stub: unknown git $*" >&2; exit 9; }
url=$4; dest=$5
case "$url" in
  "$STUB_FAIL_URL") echo "fatal: unable to access '$url': network down" >&2; exit 128 ;;
  https://github.com/mattpocock/skills.git) probe=skills/engineering/grill-with-docs ;;
  https://github.com/cursor/plugins.git) probe=pstack/skills/poteto-mode ;;
  https://github.com/cathrynlavery/diagram-design.git) probe=skills/diagram-design ;;
  *) echo "stub: unexpected url $url" >&2; exit 9 ;;
esac
mkdir -p "$dest/$probe" && touch "$dest/$probe/SKILL.md"
STUB
cat > "$BIN/pi" <<'STUB'
#!/bin/sh
# Stub pi: `pi list` prints $STUB_PI_LIST as Pi 1.10.0 lays it out (checks-pi.md row 5).
[ "$1" = list ] || { echo "stub: unknown pi $*" >&2; exit 9; }
[ -n "${STUB_PI_RC-}" ] && { echo "pi: broken" >&2; exit "$STUB_PI_RC"; }
cat "$STUB_PI_LIST"
STUB
chmod +x "$BIN/git" "$BIN/pi"

check() { # $1 name, $2 0 for pass
  if [ "$2" = 0 ]; then passes=$((passes + 1)); echo "PASS  $1"; else fails=$((fails + 1)); echo "FAIL  $1"; [ -f "$C/out" ] && sed 's/^/      /' "$C/out" | head -40; fi
}

new_case() { # a fresh HOME and agent folder, with the package installed where `pi install git:...` puts it
  C=$ROOT/$1
  export HOME=$C/home XDG_CONFIG_HOME=$C/xdg PI_CODING_AGENT_DIR=$C/agent STUB_LOG=$C/git.log STUB_FAIL_URL=none
  unset STUB_PI_RC
  A=$PI_CODING_AGENT_DIR
  K=$A/git/github.com/sensecherise/ai-workflow
  mkdir -p "$HOME" "$K/plugins"
  cp "$REPO/package.json" "$K/package.json"
  cp -R "$SRC" "$K/plugins/ai-workflow"
  PS=$K/plugins/ai-workflow/skills/setup-machine/pi_setup.py
  MS=$K/plugins/ai-workflow/skills/model-setting/model_setting.py
  export STUB_PI_LIST=$C/pi-list
  printf 'User packages:\n  git:github.com/sensecherise/ai-workflow\n    %s\n' "$K" > "$STUB_PI_LIST"
  : > "$STUB_LOG"
}
ps() { PATH="$BIN:/usr/bin:/bin" $PY -I "$PS" "$@"; }
ms() { $PY -I "$MS" "$@"; }
digest() { sed -n 's/^plan digest: //p' "$1"; }
set_setting() { # $@ plan args after "pi"
  ms plan pi "$@" > "$C/ms.plan" 2>&1 || return 1
  ms apply pi "$@" --plan "$(digest "$C/ms.plan")" > "$C/ms.apply" 2>&1
}
no_traceback() { ! grep -q 'Traceback' "$1"; }
apply_all() { ps plan > "$C/plan" 2>&1; ps apply --plan "$(digest "$C/plan")" > "$C/out" 2>&1; }
skills_of() { $PY -I -c 'import json, sys; print("\n".join(json.load(open(sys.argv[1])).get("skills", [])))' "$1"; }

# V. the Pi manifest
C=$ROOT; ok=1; $PY -I - "$REPO/package.json" "$VERSION" > "$C/out" 2>&1 <<'EOF' && ok=0
import json, sys
m = json.load(open(sys.argv[1]))
assert m["name"] == "ai-workflow" and m["version"] == sys.argv[2] and m["private"] is True, m
assert m["pi"]["skills"] == ["./plugins/ai-workflow/skills"], m["pi"]
assert "pi-package" in m["keywords"]
assert not m.get("dependencies") and not m.get("scripts"), "a Pi package install runs npm: keep it inert"
EOF
check "V1 package.json is ai-workflow's Pi manifest at the plugin version ($VERSION), naming only the plugin's skills" $ok

# M. the pi harness in the model setting
new_case m1
set_setting --model anthropic/claude-sonnet-4-6 --effort high --override verify.effort=xhigh --override pr.model=openai/gpt-5.5
ok=1; [ $? = 0 ] && [ "$(ms resolve pi verify)" = "$(printf 'model=anthropic/claude-sonnet-4-6\neffort=xhigh\nagent_model=anthropic/claude-sonnet-4-6')" ] \
  && [ "$(ms resolve pi pr)" = "$(printf 'model=openai/gpt-5.5\neffort=high\nagent_model=openai/gpt-5.5')" ] && ok=0
check "M1 a pi setting resolves, and agent_model is the model itself" $ok
ms notes pi > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && ! grep -q '^\[note\]' "$C/out" && ok=0
check "M2 Pi honours every value, so there is no no-effect note" $ok
for e in off minimal max; do
  ms plan pi --model sonnet --effort $e > "$C/out" 2>&1; rc=$?
  ok=1; [ $rc = 0 ] && ! grep -q '^\[refuse\]' "$C/out" && ok=0
  check "M3 thinking level $e is accepted" $ok
done
for bad in 'ultra:effort' 'extra-high:effort' 'a b:model'; do
  value=${bad%:*}; field=${bad##*:}
  if [ "$field" = effort ]; then args=(--model sonnet --effort "$value"); else args=(--model "$value" --effort high); fi
  ms plan pi "${args[@]}" > "$C/out" 2>&1; rc=$?
  ok=1; [ $rc = 2 ] && no_traceback "$C/out" && grep -q '^\[refuse\]' "$C/out" && ok=0
  check "M4 pi $field $value is refused" $ok
done

# P. plan refusals
new_case p1
cp -R "$K" "$C/src"; rm -rf "$A"
PS=$C/src/plugins/ai-workflow/skills/setup-machine/pi_setup.py
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q "^\[refuse\] .pi/agent: Pi's agent folder .* is absent" "$C/out" && ok=0
check "P1 with no agent folder, plan refuses and says Pi has not run" $ok

new_case p2
: > "$STUB_PI_LIST"; set_setting --model sonnet --effort high
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] ai-workflow: not installed for Pi; run `pi install git:github.com/sensecherise/ai-workflow`' "$C/out" && ok=0
check "P2 with no ai-workflow in pi list, plan refuses and names the install command" $ok
printf 'User packages:\n  ../other\n    %s\n' "$C/home" > "$STUB_PI_LIST"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] ai-workflow: not installed for Pi' "$C/out" && ok=0
check "P2b a package without ai-workflow's manifest is not taken for it" $ok
printf 'User packages:\n  npm:someone\n    %s\nProject packages:\n  git:github.com/sensecherise/ai-workflow\n    %s\n' "$C/home" "$K" > "$STUB_PI_LIST"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] ai-workflow: not installed for Pi' "$C/out" && ok=0
check "P2c a project-scope install does not count: it loads only in that project" $ok

new_case p3
mkdir -p "$C/local"; cp -R "$K/." "$C/local/"
printf 'User packages:\n  git:github.com/sensecherise/ai-workflow\n    %s\n  ../local\n    %s\n' "$K" "$C/local" > "$STUB_PI_LIST"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] ai-workflow: Pi loads 2 copies .* keep one with `pi remove <source>`' "$C/out" && ok=0
check "P3 two installed copies are refused, since every skill would collide" $ok

new_case p4
cp -R "$K" "$C/src"; PS=$C/src/plugins/ai-workflow/skills/setup-machine/pi_setup.py
$PY -I -c 'import json, sys; p = sys.argv[1]; d = json.load(open(p)); d["version"] = "0.0.1"; json.dump(d, open(p, "w"))' "$K/package.json"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q "^\[refuse\] ai-workflow: .* is v\"0.0.1\" but this setup is v$VERSION .*run \`pi update \"git:github.com/sensecherise/ai-workflow\"\`" "$C/out" && ok=0
check "P4 an installed copy of another version is refused, naming pi update" $ok

new_case p5
# PATH holds only the stubs, with pi taken out, so a pi installed on this machine is not found either.
mv "$BIN/pi" "$ROOT/pi.stub"
PATH="$BIN" $PY -I "$PS" plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^pi_setup: `pi` is not on PATH' "$C/out" && no_traceback "$C/out" && ok=0
check "P5 with no pi on PATH, plan stops and says so" $ok
mv "$ROOT/pi.stub" "$BIN/pi"
STUB_PI_RC=3 ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^pi_setup: `pi list` exited 3: pi: broken' "$C/out" && ok=0
check "P6 a failing pi list stops the plan with its stderr" $ok

new_case p7
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[needs-setting\] model setting: no usable pi section' "$C/out" && ok=0
check "P7 with no pi model setting, plan names the model-setting skill" $ok
ps apply --plan "$(digest "$C/out")" > "$C/out2" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^nothing was applied' "$C/out2" && [ ! -e "$A/AGENTS.md" ] && ok=0
check "P8 apply refuses while the setting is missing and writes nothing" $ok

# A. apply
new_case a1
set_setting --model sonnet --effort high
ps plan > "$C/plan" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q "^\[unchanged\] ai-workflow: v$VERSION installed from \"git:github.com/sensecherise/ai-workflow\"" "$C/plan" \
  && grep -q '^\[create\] AGENTS.md' "$C/plan" && [ "$(grep -c '^\[install\]' "$C/plan")" = 3 ] \
  && grep -q '^  will run: git clone --depth 1 https://github.com/cursor/plugins.git ' "$C/plan" \
  && grep -q '^\[create\] settings.json' "$C/plan" && ok=0
cp "$C/plan" "$C/out"; check "A1 a fresh agent folder plans the rules block, three clones and settings.json" $ok
ps apply --plan "$(digest "$C/plan")" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -qx "<!-- ai-workflow:core-rules v$VERSION begin -->" "$A/AGENTS.md" \
  && grep -qx '<!-- ai-workflow:core-rules end -->' "$A/AGENTS.md" && grep -q '^## Secrets' "$A/AGENTS.md" \
  && [ "$(skills_of "$A/settings.json")" = "$(printf '%s\n' "$A/ai-workflow-deps/mattpocock-skills/skills/engineering" "$A/ai-workflow-deps/mattpocock-skills/skills/productivity" "$A/ai-workflow-deps/pstack/pstack/skills" "$A/ai-workflow-deps/diagram-design/skills")" ] \
  && [ -f "$A/ai-workflow-deps/pstack/pstack/skills/poteto-mode/SKILL.md" ] && ok=0
check "A2 apply writes the block, clones the three and lists their skill folders, Matt's first (checks-pi row 12)" $ok
ps check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^ready:' "$C/out" && ok=0
check "A3 check exits 0 after apply" $ok
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^nothing to change' "$C/out" && ok=0
check "A4 a second plan changes nothing" $ok

new_case a5
set_setting --model sonnet --effort high
mkdir -p "$A"; printf '# My rules\n\nKeep this.\n' > "$A/AGENTS.md"
printf '{\n    "packages": ["git:github.com/sensecherise/ai-workflow"],\n    "defaultModel": "x",\n    "skills": ["~/mine"]\n}\n' > "$A/settings.json"
apply_all; rc=$?
ok=1; [ $rc = 0 ] && head -3 "$A/AGENTS.md" | grep -qx 'Keep this.' && grep -qx "<!-- ai-workflow:core-rules v$VERSION begin -->" "$A/AGENTS.md" \
  && grep -q '^    "defaultModel": "x",' "$A/settings.json" && [ "$(skills_of "$A/settings.json" | head -1)" = '~/mine' ] \
  && [ "$(skills_of "$A/settings.json" | wc -l | tr -d ' ')" = 5 ] && ok=0
check "A5 your AGENTS.md text and every other setting are kept; settings.json keeps its indent" $ok

new_case a6
set_setting --model sonnet --effort high
apply_all
sed -i.bak "s/core-rules v$VERSION begin/core-rules v0.0.1 begin/" "$A/AGENTS.md"
ps check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[stale\] AGENTS.md: core rules block v0.0.1 differs' "$C/out" && ok=0
check "A6 check reports a block left at another version as stale" $ok
ps plan > "$C/out" 2>&1
ok=1; grep -q '^\[replace\] AGENTS.md: core rules block v0.0.1 differs; replaced between its markers' "$C/out" && ok=0
check "A7 plan replaces a stale block between its markers" $ok

new_case a8
set_setting --model sonnet --effort high
mkdir -p "$HOME/.agents/skills/diagram-design"; touch "$HOME/.agents/skills/diagram-design/SKILL.md"
ps plan > "$C/out" 2>&1
ok=1; grep -q '^\[unchanged\] diagram-design: found in a user skills folder' "$C/out" && ! grep -q 'diagram-design.git' "$C/out" && ok=0
check "A8 a dependency already in ~/.agents/skills is not cloned" $ok

new_case a9
set_setting --model sonnet --effort high
mkdir -p "$A"; printf '{"skills": "nope"}\n' > "$A/settings.json"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] settings.json: "skills" is not a list of strings' "$C/out" && ok=0
check "A9 a settings.json whose skills is not a list of strings is refused" $ok
rm "$A/settings.json"; printf '{}\n' > "$C/elsewhere.json"; ln -s "$C/elsewhere.json" "$A/settings.json"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] settings.json: ' "$C/out" && ok=0
check "A10 a symlinked settings.json is refused" $ok
rm "$A/settings.json"; printf 'x\n' > "$C/elsewhere.md"; ln -s "$C/elsewhere.md" "$A/AGENTS.md"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] AGENTS.md: ' "$C/out" && ok=0
check "A11 a symlinked AGENTS.md is refused" $ok

new_case a12
set_setting --model sonnet --effort high
export STUB_FAIL_URL=https://github.com/cursor/plugins.git
apply_all; rc=$?
ok=1; [ $rc = 1 ] && grep -q 'settings.json was not changed' "$C/out" && [ ! -e "$A/settings.json" ] && grep -q '^<!-- ai-workflow:core-rules' "$A/AGENTS.md" && ok=0
check "A12 a failed clone stops the run and leaves settings.json unchanged" $ok
export STUB_FAIL_URL=none
ps plan > "$C/plan" 2>&1; ps apply --plan 0000000000000000 > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && ok=0
check "A13 apply with a digest that no longer matches changes nothing" $ok

new_case a14
set_setting --model sonnet --effort high
mkdir -p "$A/ai-workflow-deps/pstack"; printf 'x\n' > "$A/ai-workflow-deps/pstack/README.md"
ps plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 2 ] && grep -q '^\[refuse\] pstack: .* exists but holds no poteto-mode skill' "$C/out" && ok=0
check "A14 a dependency folder that holds no skill of that plugin is refused" $ok

# H. the harness file
H=$SRC/skills/orchestrate/harness/pi.md
ok=1; grep -qF 'AI_WORKFLOW_PARENT=pi pi -p --model "<model>" --thinking "<effort>" --session-id "<id>" < "<repo root>/.ai-workflow-worktrees/.briefs/<id>.md"' "$H" \
  && grep -qF 'skills/setup-machine/pi_setup.py" check' "$H" && grep -qF 'model_setting.py" resolve pi <stage>' "$H" \
  && grep -qF 'Never add `--no-session`, `--approve`' "$H" && grep -qF 'pi --list-models <model>' "$H" && ok=0
C=$ROOT; check "H1 harness/pi.md starts a stage as pi -p with its model, thinking level and session id, after the pre-dispatch check" $ok
ok=1; grep -q 'harness/pi.md` on Pi' "$SRC/skills/orchestrate/SKILL.md" && ok=0
check "H2 the orchestrate skill names harness/pi.md" $ok

echo
echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
