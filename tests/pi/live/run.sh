#!/bin/bash
# Pi live checks P1-P5 (docs/work/008-pi-harness/checks-pi.md) with no model sign-in: a real `pi` talks to
# mock_llm.py, a scripted OpenAI-compatible server on 127.0.0.1, in a temp HOME, agent folder and git repo.
# It proves the plumbing (install, setup, dispatch, session resume, nested processes), not what a real model
# decides. Needs `pi` on PATH and network for setup's three git clones. Not in CI; run it locally.
# Usage: tests/pi/live/run.sh [repo-root]   (KEEP=1 keeps the temp folder)
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
REPO=$(cd "${1:-$HERE/../../..}" && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/pi-live.XXXXXX"); T=$(cd "$T" && pwd -P)
PORT=${PORT:-18765}
command -v pi >/dev/null || { echo "pi-live: pi is not on PATH" >&2; exit 2; }
export HOME=$T/home PI_CODING_AGENT_DIR=$T/agent XDG_CONFIG_HOME=$T/xdg LOG_DIR=$T/logs PI_OFFLINE=1
export NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost GIT_CONFIG_GLOBAL=$T/gitconfig
unset AI_WORKFLOW_PARENT
mkdir -p "$HOME" "$PI_CODING_AGENT_DIR" "$XDG_CONFIG_HOME"
git config --global user.name live; git config --global user.email live@example.invalid
python3 -I "$HERE/mock_llm.py" "$PORT" > "$T/mock.log" 2>&1 & MOCK=$!
trap 'kill $MOCK 2>/dev/null; [ "${KEEP:-0}" = 1 ] && echo "kept $T" || rm -rf "$T"' EXIT
cat > "$PI_CODING_AGENT_DIR/models.json" <<J
{"providers":{"mock":{"baseUrl":"http://127.0.0.1:$PORT/v1","api":"openai-completions","apiKey":"mock",
 "compat":{"thinkingFormat":"openai","supportsReasoningEffort":true},
 "models":[{"id":"stage-model","reasoning":true,"thinkingLevelMap":{"xhigh":"xhigh","max":"max"}},{"id":"orch-model","reasoning":true}]}}}
J
fails=0
check() { if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi; }
req() { ls "$LOG_DIR" | tail -${1:-1} | head -1; }  # Nth-from-last request file
q() { python3 -I -c "import json,sys,re; d=json.load(open(sys.argv[1])); b=d['body']; $2" "$LOG_DIR/$1"; }
sleep 1

# P1 install from this checkout and run setup for real
pi install "$REPO" > "$T/out" 2>&1
K=$(pi list | awk '/^User packages:/{u=1;next} /^[^ ]/{u=0} u && /^    /{print $1; exit}')
PS=$K/plugins/ai-workflow/skills/setup-machine/pi_setup.py; MS=$K/plugins/ai-workflow/skills/model-setting/model_setting.py
A=(pi --model mock/orch-model --effort medium --override implement.model=mock/stage-model --override implement.effort=xhigh)
python3 -I "$MS" plan "${A[@]}" > "$T/ms" && python3 -I "$MS" apply "${A[@]}" --plan "$(sed -n 's/^plan digest: //p' "$T/ms")" > /dev/null
python3 -I "$PS" plan > "$T/plan"; python3 -I "$PS" apply --plan "$(sed -n 's/^plan digest: //p' "$T/plan")" > "$T/out" 2>&1
python3 -I "$PS" check > "$T/out" 2>&1; check "P1a pi install, then pi_setup.py apply, then check exits 0" $?

R=$T/repo; B=$R/.ai-workflow-worktrees/.briefs
mkdir -p "$R" && git -C "$R" init -q -b develop && echo hi > "$R/README.md" && git -C "$R" add . && git -C "$R" commit -qm init
echo '/.ai-workflow-worktrees/' >> "$R/.git/info/exclude"; mkdir -p "$B"
wt() { git -C "$R" worktree add -q -b "$1" "$R/.ai-workflow-worktrees/$1" develop; }
dispatch() { # id model thinking input-file: the harness/pi.md start command
  (cd "$R/.ai-workflow-worktrees/${5:-$1}" && AI_WORKFLOW_PARENT=pi pi -p --model "$2" --thinking "$3" --session-id "$1" < "$4" 2>/dev/null); }

# P2 a stage runs on its model and thinking level, with the core rules and the skills in its context
wt 999-t01
printf '%s\n' '[ai-workflow stage: implement 999-t01 v0]' \
  'MOCK-BASH: echo hello > hello.txt && git add hello.txt && git commit -qm t01 && printf "parent=%s branch=%s\n" "$AI_WORKFLOW_PARENT" "$(git rev-parse --abbrev-ref HEAD)"' > "$B/999-t01.md"
out=$(dispatch 999-t01 mock/stage-model xhigh "$B/999-t01.md")
[ "$out" = "REPORT: parent=pi branch=999-t01" ] && git -C "$R" log --oneline -1 999-t01 | grep -q t01; check "P2a the stage ran in its worktree, committed, and its report is pi -p's stdout" $?
first=$(ls "$LOG_DIR" | head -1)
q "$first" "assert b['model']=='stage-model' and b['reasoning_effort']=='xhigh'"; check "P2b the request carries the stage's model and thinking level" $?
q "$first" "s=json.dumps(b['messages'][0]); assert 'ai-workflow:core-rules v' in s and '<name>orchestrate</name>' in s and '<name>diagram-design</name>' in s and 'mattpocock-skills/skills/engineering/tdd' in s and '<name>poteto-mode</name>' not in s"
check "P2c its system prompt holds the core-rules block and the skills (Matt's tdd; disable-model-invocation hidden)" $?
grep -q '"thinkingLevel":"xhigh"' "$PI_CODING_AGENT_DIR"/sessions/*999-t01*/*.jsonl && grep -q '"modelId":"stage-model"' "$PI_CODING_AGENT_DIR"/sessions/*999-t01*/*.jsonl
check "P2d the session file records the model and thinking level" $?

# P3 a question round trip continues the same session
printf '[ai-workflow stage: implement 999-t02 v0]\nMOCK-ASK\n' > "$B/999-t02.md"
out=$(dispatch 999-t02 mock/stage-model high "$B/999-t02.md" 999-t01); [ "${out#QUESTION:}" != "$out" ]; check "P3a the stage ends with its question" $?
printf 'The person answered: "A"\n' > "$B/999-t02-answer-1.md"; dispatch 999-t02 mock/stage-model high "$B/999-t02-answer-1.md" 999-t01 > /dev/null
q "$(req)" "r=[m['role'] for m in b['messages'][1:]]; assert r==['user','assistant','user'], r; assert 'MOCK-ASK' in str(b['messages'][1]) and 'answered' in str(b['messages'][3])"
check "P3b the answer continues the session: brief, question and answer reach the model" $?
dispatch 999-t02-2 mock/stage-model high "$B/999-t02.md" 999-t01 > /dev/null
q "$(req)" "assert [m['role'] for m in b['messages'][1:]]==['user']"; check "P3c a new id starts fresh" $?

# P4 every pi a stage starts inherits AI_WORKFLOW_PARENT; --tools read,grep,find,ls leaves no bash
wt 999-t03
printf 'MOCK-BASH: printf "child=%%s\\n" "$AI_WORKFLOW_PARENT"\n' > "$B/sub.md"
printf '%s\n' '[ai-workflow stage: implement 999-t03 v0]' "MOCK-BASH: pi -p --no-session --model mock/stage-model < $B/sub.md; pi -p --no-session --model mock/stage-model --tools read,grep,find,ls < $B/sub.md" > "$B/999-t03.md"
out=$(dispatch 999-t03 mock/stage-model high "$B/999-t03.md")
printf '%s' "$out" | grep -q 'child=pi'; check "P4a a subagent the stage starts sees AI_WORKFLOW_PARENT=pi" $?
printf '%s' "$out" | grep -q 'Tool bash not found'; check "P4b a readonly subagent has no bash" $?

# P5 a top-level pi dispatches a stage through its bash tool, which waits for it
wt 999-t04
printf '[ai-workflow stage: implement 999-t04 v0]\nMOCK-BASH: echo four > four.txt && git add four.txt && git commit -qm t04\n' > "$B/999-t04.md"
printf 'Run it.\nMOCK-BASH: cd "%s" && AI_WORKFLOW_PARENT=pi pi -p --model mock/stage-model --thinking xhigh --session-id 999-t04 < "%s"\n' "$R/.ai-workflow-worktrees/999-t04" "$B/999-t04.md" > "$T/orch.md"
(cd "$R" && pi -p --model mock/orch-model --thinking medium --session-id orch < "$T/orch.md" > /dev/null 2>&1)
git -C "$R" log --oneline -1 999-t04 | grep -q t04 && q "$(req 4)" "assert b['model']=='orch-model'" && q "$(req 3)" "assert b['model']=='stage-model' and b['reasoning_effort']=='xhigh'" \
  && q "$(req)" "assert b['model']=='orch-model' and 'REPORT' in str(b['messages'][-1])"
check "P5 the orchestrator's bash ran the stage on its own model, waited, and got its report back" $?

echo; [ $fails = 0 ] && echo "pi live: ALL PASS" || echo "pi live: $fails failed"
[ $fails = 0 ]
