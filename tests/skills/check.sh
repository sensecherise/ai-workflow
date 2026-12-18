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
# Pi's manifest is the repo root's package.json, two folders above the plugin root: here $ROOT.
printf '{"name": "someone-else", "version": "9.9.9", "pi": {"skills": ["./skills"]}}\n' > "$ROOT/package.json"
for s in codex cursor antigravity pi; do
  run python3 -I "$I/setup-machine/${s}_setup.py" plan > "$ROOT/out" 2>&1; rc=$?
  ok=1; [ $rc = 1 ] && grep -q "^${s}_setup: .*p[a-z]*\.json is not ai-workflow's .* manifest" "$ROOT/out" && ! grep -q Traceback "$ROOT/out" && ok=0
  check "L6 $s setup refuses a skills-only copy with someone else's manifest above it" $ok
  [ $ok = 0 ] || cat "$ROOT/out"
done
rm -rf "$H/.agents/.cursor-plugin" "$H/.agents/.codex-plugin" "$H/.agents/plugin.json" "$ROOT/package.json"
for s in codex cursor antigravity pi; do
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
# base_only FILE HEADING: every "- Start ref" line of that briefs.md section is BASE_REF, there is at least one, and the
# section names no grill branch, spec branch or previous ticket's branch.
base_only() {
  local v; v=$(sec "$1" "$2")
  printf '%s\n' "$v" | grep -q '^- Start ref' && ! printf '%s\n' "$v" | grep '^- Start ref' | grep -qvxF -- "$BASE_REF" \
    && ! printf '%s\n' "$v" | grep -qi '<NNN>-grill\|spec branch\|previous ticket'
}
f_m1() { # AC-M1: implement, which a chore uses too, starts from the base on every harness
  local O=$1 r=0 h
  base_only "$O/briefs.md" '## Implement' || { echo "  briefs.md Implement start ref"; r=1; }
  stage_base "$(row "$O")" implement chore || { echo "  claude-code.md source_branch: implement (feature and chore)"; r=1; }
  for h in codex cursor antigravity pi; do
    stage_base "$(step2 "$O" $h)" implement chore || { echo "  $h.md worktree step: implement (feature and chore)"; r=1; }
  done
  return $r
}
f_d5() { # AC-D5: bug repro + fix and tidy start from the base on every harness
  local O=$1 r=0 h v
  for v in '## Bug repro + fix' '## Tidy'; do
    base_only "$O/briefs.md" "$v" || { echo "  briefs.md $v start ref"; r=1; }
  done
  for v in 'repro + fix' tidy; do
    stage_base "$(row "$O")" "$v" || { echo "  claude-code.md source_branch: $v"; r=1; }
    for h in codex cursor antigravity pi; do
      stage_base "$(step2 "$O" $h)" "$v" || { echo "  $h.md worktree step: $v"; r=1; }
    done
  done
  return $r
}
f_s() { # AC-S: spec + tickets starts from the grill branch on every harness
  local O=$1 r=0 h
  sec "$O/briefs.md" '## Spec + tickets' | grep '^- Start ref: ' | grep -qF '`refs/heads/<NNN>-grill`' || { echo "  briefs.md Spec + tickets start ref"; r=1; }
  stage_grill "$(row "$O")" 'spec + tickets' || { echo "  claude-code.md source_branch: spec + tickets"; r=1; }
  for h in codex cursor antigravity pi; do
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
fx "F1d AC-M1 fails on an extra Implement start-ref line naming the previous ticket or <NNN>-grill" f_m1 briefs.md '## Implement' '- Start ref:' <<'EOF'
- Start ref: the base branch `<base>`.
- Start ref, for a later ticket: the previous ticket's branch, or `refs/heads/<NNN>-grill`.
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
fx "F2e AC-D5 fails on an extra Bug repro + fix start-ref line naming the previous ticket or <NNN>-grill" f_d5 briefs.md '## Bug repro + fix' '- Start ref:' <<'EOF'
- Start ref: the base branch `<base>`.
- Start ref, for a later ticket: the previous ticket's branch, or `refs/heads/<NNN>-grill`.
EOF
fx "F2f AC-D5 fails on a Tidy section naming the spec branch" f_d5 briefs.md '## Tidy' '- Start ref:' <<'EOF'
- Start ref: the base branch `<base>`.
- Start ref, when the docs are not merged yet: the spec branch.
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

GRILL_ADD='git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"'
f_m3() { # AC-M3 text: the orchestrator stops writing to <NNN>-grill once spec starts, and the lows-round line is never there
  local O=$1 r=0 y l
  y=$(sec "$O/SKILL.md" '## What you do yourself' | tr '\n' ' ')
  printf '%s' "$y" | grep -qF 'only until the spec stage starts' && printf '%s' "$y" | grep -qF 'never write to `<NNN>-grill`' \
    || { echo "  What you do yourself: grill records on <NNN>-grill only until spec starts, never written after"; r=1; }
  l=$(grep '^- \*\*Record the lows round\.\*\*' "$O/SKILL.md")
  printf '%s' "$l" | grep -qF 'in the route line' && printf '%s' "$l" | grep -qF 'on every route' \
    && printf '%s' "$l" | grep -qF 'never in `grill.md` or on `<NNN>-grill`' && ! printf '%s' "$l" | grep -qiF 'commit it on' \
    && ! printf '%s' "$l" | grep -qF "feature folder's" \
    && ! printf '%s' "$l" | sed 's/never in `grill.md` or on `<NNN>-grill`//' | grep -qi 'grill\|feature folder\|commit\|ticket' \
    || { echo "  Record the lows round: the route line on every route, and no other place"; r=1; }
  return $r
}
f_grill() { # Grill step 1: the orchestrator's own worktree on <NNN>-grill, the same path on every harness
  local O=$1 r=0 g h
  g=$(sec "$O/SKILL.md" '## Grill' | tr '\n' ' ')
  for want in "$GRILL_ADD" '/.ai-workflow-worktrees/` to `.git/info/exclude` once' 'never switched or dirtied' 'commit'; do
    printf '%s' "$g" | grep -qF -- "$want" || { echo "  Grill: [$want]"; r=1; }
  done
  for h in claude-code codex cursor antigravity pi; do
    grep -qF -- "$GRILL_ADD" "$O/harness/$h.md" || { echo "  $h.md names no grill worktree path"; r=1; }
  done
  return $r
}
f_relay() { # a decision answered mid-route goes to the asking stage, which appends it to grill.md on its own branch
  local O=$1 r=0 v
  sec "$O/SKILL.md" '## While stages run' | tr '\n' ' ' | grep -qF 'appends it to `grill.md` on its own branch' \
    || { echo "  While stages run"; r=1; }
  for v in '## Spec + tickets' '## Implement' '## Fix round'; do
    sec "$O/briefs.md" "$v" | grep -qF 'a decision the orchestrator relays from the person' || { echo "  briefs.md $v"; r=1; }
  done
  return $r
}
f_m3 "$O"; check "F4 AC-M3 text: no write to <NNN>-grill once spec starts, and the lows-round line goes in the route line on every route" $?
fx "F4a AC-M3 fails on 7058e02's lows-round line (commit it on <NNN>-grill)" f_m3 SKILL.md '## Fix rounds' '- **Record the lows round.**' <<'EOF'
- **Record the lows round.** When you start it, write `lows round: <branch> at <sha>` as a line in the feature folder's `grill.md` and commit it on `<NNN>-grill` (your own one-line edit), or, for a route with no feature folder, in the route line you show the person. Check that record before you start a lows round, so a resumed orchestrator never runs a second one.
EOF
fx "F4b AC-M3 fails on 7058e02's 'What you do yourself' (records on <NNN>-grill with no end)" f_m3 SKILL.md '## What you do yourself' 'You grill,' <<'EOF'
You grill, answer questions, read, and make one-line edits to your own records only: the INDEX line, the feature folder's `grill.md`, and the lows-round line. Those exist only where the route has them, and you commit them on the `<NNN>-grill` branch: the Grill makes the feature folder and its INDEX line, so a chore or bug route has no feature folder and no INDEX line of yours, and its lows-round line goes in the route line (see Fix rounds). Never commit on the base branch, and never reset or rewrite it. You also merge a route's PRs once they pass the merge gate and CI (see Merging and branches), and after tidy's PR merges you run the `tidy.sh branch` prune (see Tidy). Feature code is never yours: source, tests, and feature docs a stage owns (`spec.md`, `tickets/`). The person's task always goes through its route's stages, however small, even a one-line change, unless they say "do it here" or the project's `CLAUDE.md` sets `orchestrator: off` (Guard item 3).
EOF
fx "F4c AC-M3 fails when the lows-round bullet adds a second place to write the line" f_m3 SKILL.md '## Fix rounds' '- **Record the lows round.**' <<'EOF'
- **Record the lows round.** When you start it, write `lows round: <branch> at <sha>` in the route line you show the person, on every route, feature included: never in `grill.md` or on `<NNN>-grill`. On a feature route also append it to `grill.md` on `<NNN>-grill`. Check that record before you start a lows round, so a resumed orchestrator never runs a second one.
EOF
f_grill "$O"; check "F5 Grill step 1 cuts <NNN>-grill in the orchestrator's own worktree, and every harness names its path" $?
fx "F5a the Grill check fails on 7058e02's Grill step 1 (no path, no exclude step)" f_grill SKILL.md '## Grill' '1. ' <<'EOF'
1. Cut the branch `<NNN>-grill` from the base branch in a worktree of its own (`git worktree add -b <NNN>-grill <path> <base>`), never on the base checkout. There, create the feature folder `docs/work/<NNN-slug>/` and add its INDEX line. These are your own one-line edits. Commit them, and each later change to `grill.md` and the visuals, on `<NNN>-grill`. The spec stage starts from that branch; each later stage chains from the one before it.
EOF
f_relay "$O"; check "F6 a mid-route decision is relayed to the asking stage, which appends it to grill.md on its own branch" $?

echo "## G. feature docs reach every stage (007): the docs PR lands the feature folder on the base before implement"
# 006's PR stage merged parallel ticket branches and <NNN>-grill into its branch (M2), and its route had no docs PR, so
# chained ticket branches each carried the folder's add commits (M4). Same fixture style as F: literal reverted lines.
ssec() { awk -v h="$2" '$0 == h {f = 1; next} f && /^#{1,3} / {exit} f' "$1"; } # $1 file, $2 its exact "##"/"###" heading
f_m2() { # AC-M2: one ticket per PR, a docs-PR case, and no PR line that merges other branches in ($2: pr-flow's SKILL.md)
  local O=$1 r=0 v z
  v=$(sec "$O/briefs.md" '## PR')
  ! printf '%s\n' "$v" | grep -i 'merge into\|merges* them\|in ticket order\|other ticket branches' | grep -qv 'merge no other branch' \
    && ! printf '%s\n' "$v" | grep -qF 'refs/heads/<NNN>-grill' \
    || { echo "  briefs.md PR: a line merges other ticket branches or <NNN>-grill into the PR branch"; r=1; }
  printf '%s\n' "$v" | grep -q '^- Docs PR, on a feature route only: the PR stage opens the docs PR; the spec + tickets stage never' \
    && printf '%s\n' "$v" | grep '^  - Task: open the docs PR' | grep -qF 'feature folder' \
    && printf '%s\n' "$v" | grep '^  - Task: open the docs PR' | grep -qF 'INDEX line' \
    && printf '%s\n' "$v" | grep '^  - Start ref: the spec branch' | grep -qF 'merge no other branch' \
    && printf '%s\n' "$v" | grep -qF 'delete the known-lows line' \
    || { echo "  briefs.md PR: the docs-PR case (feature folder, INDEX line, spec branch, no known lows)"; r=1; }
  z=$(grep '^- \*\*Size:\*\*' "${2:-$SRC/skills/pr-flow/SKILL.md}")
  printf '%s' "$z" | grep -qF 'one ticket or one chore per PR' && printf '%s' "$z" | grep -qF "one feature's docs per docs PR" \
    || { echo "  pr-flow Size: one ticket, one chore or one feature's docs per PR"; r=1; }
  return $r
}
ROUTE='grill → spec + tickets → docs PR → merge (auto) → prune → implement → '
f_m4() { # AC-M4 text: the feature route line and Auto-advance put docs PR → merge → prune before implement
  local O=$1 r=0
  sec "$O/SKILL.md" '## Routes' | grep -qF -- "$ROUTE" || { echo "  Routes: the feature route line"; r=1; }
  sec "$O/SKILL.md" '## Routes' | grep -q '^| Feature | docs PR | ' || { echo "  Routes: the route table's docs PR row"; r=1; }
  ssec "$O/SKILL.md" '### Auto-advance' | grep -qF 'spec + tickets → docs PR → merge → prune (see Prune after the docs PR merges) → implement' \
    || { echo "  Auto-advance: docs PR → merge → prune before implement"; r=1; }
  return $r
}
f_docs() { # the docs PR: no verify, the spec report recheck is its gate, no tidy, its prune, then implement; on every harness
  local O=$1 r=0 m t p h
  m=$(ssec "$O/SKILL.md" '### Merge the docs PR' | tr '\n' ' ')
  for want in 'The docs PR has no verify' 'recheck of the spec stage'"'"'s report at the PR'"'"'s head stands in for the merge gate, as for tidy'"'"'s PR' \
              'the rest of Merge the PR applies' 'No tidy stage runs for the docs PR' 'run Prune after the docs PR merges, then dispatch the first implement stage'; do
    printf '%s' "$m" | grep -qF -- "$want" || { echo "  Merge the docs PR: [$want]"; r=1; }
  done
  ssec "$O/SKILL.md" '### Merge the PR' | grep -qF 'dispatch tidy; after the docs PR, run Prune after the docs PR merges instead' \
    || { echo "  Merge the PR: after the docs PR, the prune instead of tidy"; r=1; }
  sec "$O/SKILL.md" '## Tidy' | grep -qF 'never after the docs PR' || { echo "  Tidy: never after the docs PR"; r=1; }
  p=$(ssec "$O/SKILL.md" '### Prune after the docs PR merges' | tr '\n' ' ')
  for want in '`<NNN>-grill`' 'the spec branch' 'the branch of the PR stage that opened the docs PR' 'run the steps of Prune after the tidy PR merges' \
              '`--pr-head <docs PR head sha>`' 'dispatch the first implement stage'; do
    printf '%s' "$p" | grep -qF -- "$want" || { echo "  Prune after the docs PR merges: [$want]"; r=1; }
  done
  sec "$O/SKILL.md" '## What you do yourself' | grep -qF "after the docs PR or tidy's PR merges you run the \`tidy.sh branch\` prune" \
    || { echo "  What you do yourself: the prune after the docs PR"; r=1; }
  t=$(sec "$O/SKILL.md" '## Routes' | grep '^Implement order:')
  for want in 'every implement stage starts from the base, once the docs PR has merged' 'starts only after its blocker'"'"'s PR has merged' \
              'Unblocked tickets that touch disjoint files may run in parallel' 'partial tidy' 'the last one gets the full tidy'; do
    printf '%s' "$t" | grep -qF -- "$want" || { echo "  Implement order: [$want]"; r=1; }
  done
  row "$O" | sentences | grep -qx 'Docs PR: the spec branch\.' || { echo "  claude-code.md source_branch: docs PR"; r=1; }
  grep -qF 'or, for the docs PR, at the spec branch'"'"'s tip' "$O/harness/claude-code.md" || { echo "  claude-code.md: the docs-PR stage's start"; r=1; }
  for h in claude-code codex cursor antigravity pi; do
    grep -qi 'after the docs PR.*never .*tidy\|never start tidy' "$O/harness/$h.md" || { echo "  $h.md: after the docs PR, the prune, never tidy"; r=1; }
  done
  for h in codex cursor antigravity pi; do
    step2 "$O" $h | sentences | grep -qx 'For the docs PR, it is the spec branch\.' || { echo "  $h.md worktree step: docs PR"; r=1; }
  done
  return $r
}
f_m2 "$O"; check "G1 AC-M2: the PR variant merges no other branch in and has a docs-PR case; pr-flow keeps one ticket or chore per PR" $?
fx "G1a AC-M2 fails on 5707656's PR start ref (merge in ticket branches and <NNN>-grill)" f_m2 briefs.md '## PR' '- Start ref:' <<'EOF'
- Start ref: the last code stage's branch (the fix-round branch when a fresh fix-round session ran). Before you open the PR, merge into it, in ticket order, any branch it does not yet hold: the other ticket branches that ran in parallel, then `refs/heads/<NNN>-grill` (it may have gained the lows-round line).
EOF
fx "G1b AC-M2 fails when the PR variant has no docs-PR case" f_m2 briefs.md '## PR' '- Docs PR, on a feature route only:' <<'EOF'
EOF
sed 's/^- \*\*Size:\*\*.*/- **Size:** one ticket or one chore per PR./' "$SRC/skills/pr-flow/SKILL.md" > "$ROOT/prflow.md"
ok=1; f_m2 "$O" "$ROOT/prflow.md" > /dev/null || ok=0
check "G1c AC-M2 fails on a pr-flow Size that names no docs PR" $ok
f_m4 "$O"; check "G2 AC-M4 text: the feature route line, route table and Auto-advance put docs PR → merge → prune before implement" $?
fx "G2a AC-M4 fails on the 006 Auto-advance chain (no docs PR)" f_m4 SKILL.md '' 'Once the recheck confirms the report,' <<'EOF'
Once the recheck confirms the report, dispatch the next stage on the route straight away, without asking: implement → verify → fix round (as the severity bar says) → re-verify → PR → merge → tidy → tidy's PR → merge → prune, each merge only when the route line shows `merge (auto)`. The person's go-ahead on the route line already covers each of these. Tell the person in one line what you confirmed and which stage you started.
EOF
fx "G2b AC-M4 fails on the 006 feature route line (no docs PR)" f_m4 SKILL.md '## Routes' 'A feature route lands its docs' <<'EOF'
A feature route: `grill → spec + tickets → implement → verify → fix round if needed → PR → merge (auto) → tidy → tidy PR → merge (auto) → prune`.
EOF
f_docs "$O"; check "G3 the docs PR has no verify and no tidy: its gate is the spec report recheck, then its prune, then the first implement, on every harness" $?
fx "G3a the docs-PR check fails when Merge the PR always dispatches tidy" f_docs SKILL.md '## Merging and branches' 'Merge pinned to the verified head' <<'EOF'
Merge pinned to the verified head, with the repo's own merge style. Tell the person the PR is merged, with its merge commit, and dispatch tidy.
EOF
fx "G3b the docs-PR check fails on a source_branch row that folds the docs PR into implement's sentence" f_docs harness/claude-code.md '' '| `source_branch` |' <<'EOF'
| `source_branch` | spec + tickets: the `<NNN>-grill` branch the Grill made. Implement (feature and chore), repro + fix, tidy: the base branch. PR: the branch of the last code stage (the fix-round branch when a fresh fix-round session ran). Verify: omit, and name that same branch in its brief. |
EOF

echo; echo "$passes passed, $fails failed"
[ $fails = 0 ]
