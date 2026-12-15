#!/bin/bash
# Checks that every ai-workflow skill works from a skills-only install (`npx skills add`), which copies only each
# skill's own folder into <skills dir>/<name>. refs.py finds every path a skill names outside its own folder and fails
# on one that is neither a sibling ai-workflow skill nor in its ALLOWED list. Then a copy laid out the way the skills
# CLI lays it out is run for real: setup-machine writes the core rules, model-setting resolves, and the Codex, Cursor
# and Antigravity setups refuse instead of reading an unrelated manifest.
# Every run uses a temp HOME, XDG_CONFIG_HOME, CLAUDE_CONFIG_DIR and CODEX_HOME and a stub `claude`.
# Usage: tests/skills/check.sh [path/to/plugins/ai-workflow]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SRC=${1:-$HERE/../../plugins/ai-workflow}
SRC=$(cd "$SRC" && pwd -P)
REFS=$HERE/refs.py
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/skills-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
[ "${KEEP:-0}" = 1 ] || trap 'rm -rf "$ROOT"' EXIT
REAL_CFG=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
passes=0; fails=0
check() { # $1 label, $2 0 when the case passed
  if [ "$2" = 0 ]; then echo "PASS  $1"; passes=$((passes + 1)); else echo "FAIL  $1"; fails=$((fails + 1)); fi
}

echo "## R. no skill names a path outside the skill folders, except the allowed ones"
python3 -I "$REFS" "$SRC/skills" > "$ROOT/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && ok=0
check "R1 refs.py passes on the plugin's skills" $ok
[ $ok = 0 ] || cat "$ROOT/out"

# R2: each mutation, in a fresh copy, must fail refs.py and be named at its file.
mutate() { # $1 label, $2 file relative to skills/, $3 text the failure must hold, $4 line to append (or "name:<new>")
  rm -rf "$ROOT/m"; mkdir -p "$ROOT/m"; cp -R "$SRC/." "$ROOT/m/"
  local f=$ROOT/m/skills/$2
  case $4 in
    name:*) sed "s/^name: .*/name: ${4#name:}/" "$f" > "$f.new" && mv "$f.new" "$f" ;;
    *) printf '%s\n' "$4" >> "$f" ;;
  esac
  python3 -I "$REFS" "$ROOT/m/skills" > "$ROOT/mout" 2>&1; local r=$?
  local ok=1; [ $r = 1 ] && grep -q "^refs: $2: .*$3" "$ROOT/mout" && ok=0
  check "R2 refs.py fails on $1" $ok
  [ $ok = 0 ] || cat "$ROOT/mout"
}
mutate "a ../../rules/core.md read from SKILL.md" shared-stack/SKILL.md "outside the skill folders (rules/core.md)" \
  'Read `<skill dir>/../../rules/core.md` first.'
mutate "a \${CLAUDE_PLUGIN_ROOT}/templates path" setup-project/SKILL.md "outside the skill folders (templates/INDEX.md)" \
  'Seed it from `${CLAUDE_PLUGIN_ROOT}/templates/INDEX.md`.'
mutate "an os.path.join up to the plugin root in Python" setup-project/setup_project.py "outside the skill folders (hooks/session-start.sh)" \
  'HOOK = os.path.join(HERE, "..", "..", "hooks", "session-start.sh")'
mutate "the old stack-lock path in tidy.sh" tidy/scripts/tidy.sh "outside the skill folders (scripts/stack-lock.sh)" \
  'lock="$SELF_DIR/../../../scripts/stack-lock.sh"'
mutate "a PLUGIN_ROOT join that is not allowed" setup-machine/cursor_setup.py "outside the skill folders (rules/core.md)" \
  'RULES = os.path.join(PLUGIN_ROOT, "rules", "core.md")'
mutate "a sibling path to a skill that does not exist" model-setting/SKILL.md "which is no ai-workflow skill" \
  'Run `<skill dir>/../no-such-skill/x.py`.'
mutate "a sibling path to a file that does not exist" model-setting/SKILL.md "which does not exist" \
  'Run `<skill dir>/../setup-machine/gone.py`.'
mutate "an unbraced \$CLAUDE_PLUGIN_ROOT/templates path" setup-project/SKILL.md "outside the skill folders (templates/INDEX.md)" \
  'Read `$CLAUDE_PLUGIN_ROOT/templates/INDEX.md`.'
mutate "an os.path.join from a bare dirname(__file__) up to the plugin root" setup-project/setup_project.py "outside the skill folders (templates)" \
  'T2 = os.path.join(os.path.dirname(__file__), "..", "..", "templates")'
mutate "a nested dirname(dirname(abspath(__file__))) join to the plugin's rules" setup-machine/setup_machine.py "outside the skill folders (rules/core.md)" \
  'X = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "..", "rules", "core.md")'
mutate "a skill whose name installs under another folder" tidy/SKILL.md "installs as 'tidy-up', not 'tidy'" 'name:Tidy Up'

echo "## L. a copy laid out as npx skills lays it out: <skills dir>/<name>, nothing from the plugin root"
H=$ROOT/home; I=$H/.agents/skills; CFG=$H/.claude; X=$H/.config; BIN=$ROOT/bin
mkdir -p "$I" "$CFG" "$X" "$BIN" "$H/.codex" "$H/.cursor" "$H/.gemini/config"
[ "$CFG" != "$REAL_CFG" ] || { echo "ABORT: config dir is the real one"; exit 1; }
for d in "$SRC"/skills/*/; do
  [ -f "$d/SKILL.md" ] || continue
  n=$(basename "$d"); cp -R "$d" "$I/$n"; find "$I/$n" -name __pycache__ -prune -exec rm -rf {} +
done
python3 -I "$REFS" "$I" --installed > "$ROOT/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && ok=0
check "L1 every path a skill names exists in the skills-only copy" $ok
[ $ok = 0 ] || cat "$ROOT/out"
ok=1; [ ! -e "$H/.agents/rules" ] && [ ! -e "$H/.agents/templates" ] && [ ! -e "$H/.agents/scripts" ] && ok=0
check "L2 the copy holds no plugin-root folder, so L1 proves the skills need none" $ok

cat > "$BIN/claude" <<'STUB'
#!/bin/sh
[ "$1 $2 $3" = "plugin list --json" ] && { cat "$STUB_STATE"; exit 0; }
echo "stub: unknown $*" >&2; exit 9
STUB
chmod +x "$BIN/claude"
run() { # runs "$@" with only the temp profile in its environment
  env -i PATH="$BIN:/usr/bin:/bin" HOME="$H" CLAUDE_CONFIG_DIR="$CFG" XDG_CONFIG_HOME="$X" CODEX_HOME="$H/.codex" \
    TMPDIR="${TMPDIR:-/tmp}" STUB_STATE="$ROOT/plugins.json" "$@"
}
echo '[]' > "$ROOT/plugins.json"
SM=$I/setup-machine/setup_machine.py
run python3 -I "$SM" plan --core-rules-only > "$ROOT/out" 2>&1; rc=$?
D=$(sed -n 's/^plan digest: //p' "$ROOT/out")
run python3 -I "$SM" apply --plan "$D" --core-rules-only > "$ROOT/out2" 2>&1; rc2=$?
V=$(head -1 "$I/setup-machine/core-rules.md" | sed -n 's/^<!-- ai-workflow:core-rules-copy v\([^:]*\): .*/\1/p')
ok=1; [ $rc = 0 ] && [ $rc2 = 0 ] && head -1 "$CFG/rules/ai-workflow-core.md" | grep -q "^<!-- ai-workflow:core-rules v$V: " \
  && tail -n +2 "$CFG/rules/ai-workflow-core.md" | cmp -s - "$SRC/rules/core.md" && ok=0
check "L3 from the copy, setup-machine writes rules/core.md (v$V) to rules/ai-workflow-core.md" $ok
[ $ok = 0 ] || cat "$ROOT/out" "$ROOT/out2"
run python3 -I "$SM" plan --core-rules-only > "$ROOT/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q 'nothing to change' "$ROOT/out" && ok=0
check "L4 a second run changes nothing" $ok
# After `npx skills update` the copy carries a new version; the orchestrator's pre-dispatch check must see the old file.
cp "$I/setup-machine/core-rules.md" "$ROOT/copy.bak"
sed '1s/core-rules-copy v[^:]*:/core-rules-copy v9.9.9:/' "$ROOT/copy.bak" > "$I/setup-machine/core-rules.md"
run python3 -I "$SM" plan --core-rules-only > "$ROOT/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[replace\] rules/ai-workflow-core.md' "$ROOT/out" && grep -q '^+<!-- ai-workflow:core-rules v9.9.9: ' "$ROOT/out" && ok=0
check "L4b after a skills update the plan is not [unchanged], so the pre-dispatch check stops dispatch" $ok
cp "$ROOT/copy.bak" "$I/setup-machine/core-rules.md"

mkdir -p -m 700 "$X/ai-workflow"
printf '{"version": 1, "harnesses": {"claude-code": {"default": {"model": "opus", "effort": "medium"}}}}\n' > "$X/ai-workflow/model-setting.json"
chmod 600 "$X/ai-workflow/model-setting.json"
run python3 -I "$I/model-setting/model_setting.py" resolve claude-code implement > "$ROOT/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -qx 'model=opus' "$ROOT/out" && grep -qx 'effort=medium' "$ROOT/out" && ok=0
check "L5 model-setting resolves from the copy (it loads its sibling setup_machine.py)" $ok
[ $ok = 0 ] || cat "$ROOT/out"

# A foreign plugin.json where a plugin install would hold ai-workflow's: two folders above setup-machine.
mkdir -p "$H/.agents/.cursor-plugin" "$H/.agents/.codex-plugin"
for m in plugin.json .cursor-plugin/plugin.json .codex-plugin/plugin.json; do
  printf '{"name": "someone-else", "version": "9.9.9"}\n' > "$H/.agents/$m"
done
for s in codex cursor antigravity; do
  run python3 -I "$I/setup-machine/${s}_setup.py" plan > "$ROOT/out" 2>&1; rc=$?
  ok=1; [ $rc = 1 ] && grep -q "^${s}_setup: .*plugin.json is not ai-workflow's .* manifest" "$ROOT/out" && ! grep -q Traceback "$ROOT/out" && ok=0
  check "L6 $s setup refuses a skills-only copy with someone else's manifest above it" $ok
  [ $ok = 0 ] || cat "$ROOT/out"
done
rm -rf "$H/.agents/.cursor-plugin" "$H/.agents/.codex-plugin" "$H/.agents/plugin.json"
for s in codex cursor antigravity; do
  run python3 -I "$I/setup-machine/${s}_setup.py" plan > "$ROOT/out" 2>&1; rc=$?
  ok=1; [ $rc = 1 ] && grep -qi "manifest .*missing\|cannot read the codex manifest" "$ROOT/out" && grep -q 'README' "$ROOT/out" && ! grep -q Traceback "$ROOT/out" && ok=0
  check "L7 $s setup with no manifest names the plugin install it needs" $ok
  [ $ok = 0 ] || cat "$ROOT/out"
done

echo "## O. the orchestrator never does the person's task itself, however small"
# On Codex 0.177.4 an orchestrator read "one-line config edits" and "Anything bigger than one line goes to a stage
# session" as leave to make a one-line chore edit itself, on develop, with no stage (006 evidence/C8.md, run 1).
yours=$(awk '/^## What you do yourself$/ {f = 1; next} f && /^## / {exit} f' "$SRC/skills/orchestrate/SKILL.md" | tr '\n' ' ')
ok=1; printf '%s' "$yours" | grep -q 'your own records' && printf '%s' "$yours" | grep -q 'however small' \
  && printf '%s' "$yours" | grep -q 'do it here' && printf '%s' "$yours" | grep -q 'orchestrator: off' \
  && ! printf '%s' "$yours" | grep -q 'bigger than one line' && ok=0
check "O1 orchestrate 'What you do yourself' limits one-line edits to its own records and sends every task, however small, through its stages" $ok
core=$(tr '\n' ' ' < "$SRC/rules/core.md")
ok=1; printf '%s' "$core" | grep -q 'one-line edits to its own records' && printf '%s' "$core" | grep -q 'Every task, however small, runs as stages' && ok=0
check "O2 core.md says the orchestrator's one-line edits are its own records, and the task goes to stages however small" $ok

# On Codex 0.177.4 a chore route "through verify" ran verify inside the orchestrator: the route table had no Chore verify
# row (006 evidence/C8.md, run 2).
ok=1; grep -q '^| Chore | verify.* | stage session |' "$SRC/skills/orchestrate/SKILL.md" && ok=0
check "O3 the route table gives a chore's verify, when the route line adds it, to a stage session" $ok

# On Codex 0.177.4, with O1 in place, an orchestrator made a feature folder and INDEX line for a chore, committed them on
# develop, then ran git reset --hard in the main checkout to undo it (006 evidence/C8.md, run 3). The records exist only
# where the route has them, and the orchestrator never commits on, resets or rewrites the base branch.
ok=1; printf '%s' "$yours" | grep -q 'chore or bug .*no feature folder' && printf '%s' "$yours" | grep -q 'Never commit on the base branch' \
  && printf '%s' "$yours" | grep -q 'reset' && ok=0
check "O4 'What you do yourself' gives a chore no feature folder or INDEX line, and never commits on or resets the base branch" $ok

# With "never commit on the base branch" (O4), grill.md and the INDEX line need a branch of their own that the spec stage
# starts from (006 verify, fix round). The Grill commits them on <NNN>-grill, the spec brief and every harness file start
# spec from it, the lows-round line goes there too, and the prune lists it.
O=$SRC/skills/orchestrate
grill=$(awk '/^## Grill$/ {f = 1; next} f && /^## / {exit} f' "$O/SKILL.md" | tr '\n' ' ')
ok=1; printf '%s' "$grill" | grep -q '`<NNN>-grill`' && printf '%s' "$grill" | grep -qi 'commit' && printf '%s' "$grill" | grep -q 'spec' && ok=0
check "O5 the Grill commits the feature folder and INDEX line on <NNN>-grill, cut from the base, and spec starts there" $ok
specv=$(awk '/^## Spec \+ tickets$/ {f = 1; next} f && /^## / {exit} f' "$O/briefs.md")
ok=1; printf '%s' "$specv" | grep -q '^- Start ref: .*`<NNN>-grill`' && ! printf '%s' "$specv" | grep -q '^- Start ref: the base branch' && ok=0
check "O6 the Spec + tickets brief starts from <NNN>-grill, not the base branch" $ok
ok=0; for h in claude-code codex cursor antigravity; do
  grep -i 'spec + tickets' "$O/harness/$h.md" | grep -q '<NNN>-grill' || { ok=1; echo "  missing in $h.md"; }
done
check "O7 every harness file starts spec + tickets from <NNN>-grill" $ok
ok=1; grep '^2\. List the targets yourself' "$O/SKILL.md" | grep -q '<NNN>-grill' \
  && grep "^- \*\*Record the lows round\.\*\*" "$O/SKILL.md" | grep -q '<NNN>-grill' && ok=0
check "O8 the prune lists <NNN>-grill, and the lows-round line goes on it" $ok

# The <NNN>-grill flow only holds if implement chains from spec, so grill.md, spec.md, the tickets and the INDEX line reach
# the PR (006 re-verify, fix round 2). No implement start ref names the base; repro + fix and tidy say why they use it.
implv=$(awk '/^## Implement$/ {f = 1; next} f && /^## / {exit} f' "$O/briefs.md")
ok=1; printf '%s' "$implv" | grep -q '^- Start ref: .*spec branch' && printf '%s' "$implv" | grep -q '^- Start ref: .*previous ticket' \
  && ! printf '%s' "$implv" | grep -q '^- Start ref: the base branch' && ok=0
check "O9 the Implement brief starts from the spec branch tip or the previous ticket's branch, never the base" $ok
reprov=$(awk '/^## Bug repro \+ fix$/ {f = 1; next} f && /^## / {exit} f' "$O/briefs.md")
tidyv=$(awk '/^## Tidy$/ {f = 1; next} f && /^## / {exit} f' "$O/briefs.md")
ok=1; printf '%s' "$reprov" | grep -q '^- Start ref: the base branch `<base>`: .*no grill' \
  && printf '%s' "$tidyv" | grep -q '^- Start ref: the base branch `<base>`: .*after the merge' && ok=0
check "O10 repro + fix and tidy start from the base and say why" $ok
ok=0; for h in claude-code codex cursor antigravity; do
  f=$O/harness/$h.md
  grep -i 'implement' "$f" | grep -q "the spec branch.s tip" && grep -i 'implement' "$f" | grep -q "previous ticket.s branch" \
    && ! grep -q 'Implement, repro + fix, tidy: the base branch' "$f" || { ok=1; echo "  $h.md disagrees"; }
done
grep -q "the spec branch.s tip" "$O/SKILL.md" && grep -q "previous ticket.s branch" "$O/SKILL.md" || ok=1
check "O11 SKILL.md and all four harness files start implement from the spec branch's tip or the previous ticket's branch" $ok

# The PR branch must hold every ticket and the grill branch, or the feature folder and parallel tickets miss the PR and
# tidy holds <NNN>-grill (tests/tidy/check.sh G2).
prv=$(awk '/^## PR$/ {f = 1; next} f && /^## / {exit} f' "$O/briefs.md")
ok=1; printf '%s' "$prv" | grep -q 'parallel' && printf '%s' "$prv" | grep -q '`refs/heads/<NNN>-grill`' && printf '%s' "$prv" | grep -qi 'merge' && ok=0
check "O12 the PR brief merges parallel ticket branches and <NNN>-grill into its branch before opening" $ok

echo; echo "$passes passed, $fails failed"
[ $fails = 0 ]
