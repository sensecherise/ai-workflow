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
# where the route has them, and the orchestrator never resets or rewrites the base branch (core.md forbids committing on it).
ok=1; printf '%s' "$yours" | grep -q 'chore or bug .*no feature folder' && printf '%s' "$yours" | grep -q 'Never reset or rewrite the base branch' && ok=0
check "O4 'What you do yourself' gives a chore no feature folder or INDEX line, and never resets or rewrites the base branch" $ok

echo "## F. feature docs reach every stage (007): the grill branch and each stage's start ref"
# 006 wrote a branch chain into the plugin (grill -> spec -> t01 -> ...), and its re-verify found that the chore route lost
# its implement start ref (M1) and that a prune could delete <NNN>-grill while the orchestrator still wrote to it (M3).
# Each check below runs on the plugin's text, then on a fixture copy carrying the reverted 006 line as a literal string,
# where it must fail. No check reads git history, which a shallow CI clone lacks.
sec() { awk -v h="$2" '$0 == h {f = 1; next} f && /^## / {exit} f' "$1"; } # $1 file, $2 its exact "## " heading line
sentences() { awk '{gsub(/\. /, ".\n"); print}'; }
row() { grep '^| `source_branch` |' "$1/harness/claude-code.md"; }
step2() { grep '^2\. `git worktree add -b' "$1/harness/$2.md"; }
# stage_base TEXT STAGE [MUST]: some sentence of TEXT names STAGE, and every one that does names the base branch, holds
# MUST when given, and names no grill branch, spec branch or previous ticket.
stage_base() {
  local s; s=$(printf '%s\n' "$1" | sentences | grep -iF -- "$2")
  [ -n "$s" ] && ! printf '%s\n' "$s" | grep -qv 'the base branch' && ! printf '%s\n' "$s" | grep -qi 'grill\|spec branch\|previous ticket' \
    && { [ -z "${3:-}" ] || ! printf '%s\n' "$s" | grep -qv -- "$3"; }
}
# stage_grill TEXT STAGE: some sentence of TEXT names STAGE, and every one that does names `<NNN>-grill`.
stage_grill() {
  local s; s=$(printf '%s\n' "$1" | sentences | grep -iF -- "$2")
  [ -n "$s" ] && ! printf '%s\n' "$s" | grep -qvF '`<NNN>-grill`'
}
BASE_REF='- Start ref: the base branch `<base>`.'
f_m1() { # AC-M1: implement, which a chore uses too, starts from the base on every harness
  local O=$1 r=0 h
  sec "$O/briefs.md" '## Implement' | grep -qxF -- "$BASE_REF" || { echo "  briefs.md Implement start ref"; r=1; }
  stage_base "$(row "$O")" implement chore || { echo "  claude-code.md source_branch: implement (feature and chore)"; r=1; }
  for h in codex cursor antigravity; do
    stage_base "$(step2 "$O" $h)" implement chore || { echo "  $h.md worktree step: implement (feature and chore)"; r=1; }
  done
  return $r
}
f_d5() { # AC-D5: bug repro + fix and tidy start from the base on every harness
  local O=$1 r=0 h v
  for v in '## Bug repro + fix' '## Tidy'; do
    sec "$O/briefs.md" "$v" | grep -qxF -- "$BASE_REF" || { echo "  briefs.md $v start ref"; r=1; }
  done
  for v in 'repro + fix' tidy; do
    stage_base "$(row "$O")" "$v" || { echo "  claude-code.md source_branch: $v"; r=1; }
    for h in codex cursor antigravity; do
      stage_base "$(step2 "$O" $h)" "$v" || { echo "  $h.md worktree step: $v"; r=1; }
    done
  done
  return $r
}
f_s() { # AC-S: spec + tickets starts from the grill branch on every harness
  local O=$1 r=0 h
  sec "$O/briefs.md" '## Spec + tickets' | grep '^- Start ref: ' | grep -qF '`refs/heads/<NNN>-grill`' || { echo "  briefs.md Spec + tickets start ref"; r=1; }
  stage_grill "$(row "$O")" 'spec + tickets' || { echo "  claude-code.md source_branch: spec + tickets"; r=1; }
  for h in codex cursor antigravity; do
    stage_grill "$(step2 "$O" $h)" 'spec + tickets' || { echo "  $h.md worktree step: spec + tickets"; r=1; }
  done
  return $r
}
# fx LABEL FN FILE HEADING PREFIX: copy the orchestrate skill, replace the first line under "## " heading HEADING ('' for
# any) that starts with PREFIX by the line on stdin, and require FN to fail on the copy.
fx() {
  rm -rf "$ROOT/fx"; cp -R "$O" "$ROOT/fx"
  python3 -I -c '
import sys
p, h, pre = sys.argv[1:4]
new = sys.stdin.read().rstrip("\n")
L = open(p).read().split("\n"); sec = ""; done = 0
for i, l in enumerate(L):
    if l.startswith("## "): sec = l
    if not done and (h == "" or sec == h) and l.startswith(pre): L[i] = new; done = 1
if not done: sys.exit(3)
open(p, "w").write("\n".join(L))
' "$ROOT/fx/$3" "$4" "$5" || { check "$1 (fixture did not apply)" 1; return; }
  local ok=1; "$2" "$ROOT/fx" > /dev/null && ok=1 || ok=0
  check "$1" $ok
}
O=$SRC/skills/orchestrate
f_m1 "$O"; check "F1 AC-M1: implement (feature and chore) starts from the base branch in briefs.md and on every harness" $?
fx "F1a AC-M1 fails on 5707656's Implement start ref" f_m1 briefs.md '## Implement' '- Start ref:' <<'EOF'
- Start ref: for the first ticket, the spec branch's tip. For a later ticket run in order, the previous ticket's branch. Tickets run in parallel (disjoint files) each start from the spec branch's tip. So `grill.md`, `spec.md`, the tickets and the INDEX line ride along to the PR.
EOF
fx "F1b AC-M1 fails on 5707656's source_branch row" f_m1 harness/claude-code.md '' '| `source_branch` |' <<'EOF'
| `source_branch` | spec + tickets: the `<NNN>-grill` branch. Implement: the spec branch's tip for the first ticket and for tickets run in parallel, else the previous ticket's branch. Repro + fix, tidy: the base branch. PR: the branch of the last code stage (the fix-round branch when a fresh fix-round session ran). Verify: omit, and name that same branch in its brief. |
EOF
fx "F1c AC-M1 fails on 5707656's codex.md worktree step" f_m1 harness/codex.md '' '2. `git worktree add -b' <<'EOF'
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`. The folder sits under your workspace root, so the subagent can write its files there. Its commits write to the repo's `.git`, which Codex's `workspace-write` sandbox keeps read-only (Codex 0.177.4, ADR 0008). The guard below covers that. For spec + tickets, `<start branch>` is the `<NNN>-grill` branch the Grill made. For implement, it is the spec branch's tip for the first ticket and for tickets run in parallel, else the previous ticket's branch. For repro + fix and tidy, it is the base branch.
EOF
f_d5 "$O"; check "F2 AC-D5: bug repro + fix and tidy start from the base branch in briefs.md and on every harness" $?
fx "F2a AC-D5 fails on 5707656's Bug repro + fix start ref" f_d5 briefs.md '## Bug repro + fix' '- Start ref:' <<'EOF'
- Start ref: the base branch `<base>`: a bug route has no grill, so there is no feature branch to start from.
EOF
fx "F2b AC-D5 fails on a Bug repro + fix start ref naming <NNN>-grill" f_d5 briefs.md '## Bug repro + fix' '- Start ref:' <<'EOF'
- Start ref: `refs/heads/<NNN>-grill`.
EOF
fx "F2c AC-D5 fails on a source_branch row giving repro + fix the spec branch" f_d5 harness/claude-code.md '' '| `source_branch` |' <<'EOF'
| `source_branch` | spec + tickets: the `<NNN>-grill` branch. Implement (feature and chore), tidy: the base branch. Repro + fix: the spec branch. PR: the branch of the last code stage (the fix-round branch when a fresh fix-round session ran). Verify: omit, and name that same branch in its brief. |
EOF
fx "F2d AC-D5 fails on a cursor.md worktree step giving repro + fix <NNN>-grill" f_d5 harness/cursor.md '' '2. `git worktree add -b' <<'EOF'
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`. For spec + tickets and repro + fix, `<start branch>` is `<NNN>-grill`. For implement (feature and chore) and tidy, it is the base branch.
EOF
f_s "$O"; check "F3 AC-S: spec + tickets starts from <NNN>-grill in briefs.md and on every harness" $?
fx "F3a AC-S fails on the base-branch Spec + tickets start ref" f_s briefs.md '## Spec + tickets' '- Start ref:' <<'EOF'
- Start ref: the base branch `<base>`.
EOF
fx "F3b AC-S fails on a source_branch row giving spec + tickets the base" f_s harness/claude-code.md '' '| `source_branch` |' <<'EOF'
| `source_branch` | implement, spec + tickets, repro + fix, tidy: the base branch. PR: the branch of the last code stage (the fix-round branch when a fresh fix-round session ran). Verify: omit, and name that same branch in its brief. |
EOF
fx "F3c AC-S fails on an antigravity.md worktree step that names no spec start branch" f_s harness/antigravity.md '' '2. `git worktree add -b' <<'EOF'
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`.
EOF

echo; echo "$passes passed, $fails failed"
[ $fails = 0 ]
