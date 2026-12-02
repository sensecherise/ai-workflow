#!/bin/sh
# Self-check for plugins/ai-workflow/skills/shared-stack/stack-lock.sh, ported from an earlier project's lock test.
# Builds a throwaway repo with two worktrees under a temp dir whose path holds spaces, copies the script to a path with
# spaces too, and runs every check from inside the worktrees, so state resolves through the shared git common dir.
# Usage: sh tests/stack-lock/check.sh   (KEEP=1 keeps the temp folder)
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
T=$(mktemp -d "${TMPDIR:-/tmp}/stack-lock-check.XXXXXX"); T=$(cd "$T" && pwd -P)
[ "${KEEP:-0}" = 1 ] || trap 'rm -rf "$T"' EXIT
fails=0
ok()  { echo "PASS $1"; }
# A VAR=x prefix on a function call outlives the call in sh, so every section starts from the defaults.
fresh_env() { unset STACK_LOCK_QUEUE_TTL STACK_LOCK_OVERDUE_SECS STACK_LOCK_POLL; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
expect() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (got '$1', want '$2')"; fi; }
g() { git -c core.hooksPath=/dev/null -c commit.gpgsign=false -c init.defaultBranch=main "$@"; }
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
unset STACK_LOCK_DIR STACK_LOCK_COORD_FILE STACK_LOCK_QUEUE_TTL STACK_LOCK_OVERDUE_SECS STACK_LOCK_POLL
# Where timeout(1) is missing (older macOS, CI images), a stand-in kills the command with perl's alarm instead.
if ! command -v timeout >/dev/null 2>&1; then
  mkdir -p "$T/bin"; PATH="$T/bin:$PATH"
  printf '%s\n' '#!/bin/sh' 'exec perl -e '\''alarm shift; exec @ARGV or die "timeout: $ARGV[0]: $!\n"'\'' "$@"' > "$T/bin/timeout"
  chmod +x "$T/bin/timeout"
fi

# Script copy under a path with spaces, run through its own shebang.
mkdir -p "$T/plugin copy/scripts"; cp "$here/plugins/ai-workflow/skills/shared-stack/stack-lock.sh" "$T/plugin copy/scripts/"
L="$T/plugin copy/scripts/stack-lock.sh"; chmod +x "$L"
# Throwaway repo and two worktrees, all with spaces in their paths.
R="$T/my repo"; mkdir -p "$R"; g -C "$R" init -q; echo x > "$R/f"; g -C "$R" add -A; g -C "$R" commit -qm init
A="$T/wt one"; B="$T/wt two"
g -C "$R" worktree add -q "$A" -b t-a; g -C "$R" worktree add -q "$B" -b t-b
STATE="$R/.git/ai-workflow"; COORD="$STATE/coord.md"
a() { (cd "$A" && "$L" "$@"); }    # run from worktree one
b() { (cd "$B" && "$L" "$@"); }    # run from worktree two
yes_() { "$@" >/dev/null 2>&1 || bad "expected success: $*"; }
no_()  { "$@" >/dev/null 2>&1 && bad "expected refusal: $*"; true; }
lines() { [ -f "$COORD" ] && grep -c 'held > ' "$COORD" || echo 0; }

fresh_env; echo "## 1. state is shared through the git common dir"
yes_ a status
[ -d "$STATE" ] && ok "state dir is \$(git rev-parse --git-common-dir)/ai-workflow" || bad "no state dir at $STATE"
expect "$(a status | tail -1)" "coordination file: $COORD" "worktree one reports the shared coordination file"
expect "$(b status | tail -1)" "coordination file: $COORD" "worktree two reports the same file"
expect "$(cd "$A" && mkdir -p sub/dir && cd sub/dir && "$L" status | tail -1)" "coordination file: $COORD" "a subdirectory resolves the same dir"
(cd "$T" && "$L" status >/dev/null 2>&1); expect $? 2 "outside a git repo it refuses (exit 2)"

fresh_env; echo "## 2. FIFO order across worktrees (P1, P2, P2b sequence)"
yes_ a take stack "P1 #1"; no_ b take stack "P2 #2"; no_ a take stack "P2b #3"      # P2 queued first, P2b second
expect "$(a status | grep '^  queue' | sed 's/ (polled.*//')" "$(b status | grep '^  queue' | sed 's/ (polled.*//')" "both worktrees see the same queue"
a status | grep '^  queue' | sed 's/ (polled.*//' | tr '\n' '|' | grep -q '^  queue 1: P2 #2|  queue 2: P2b #3|$' && ok "queue order is P2 then P2b" || bad "queue order: $(a status)"
expect "$(b queued stack)" 2 "queued counts two waiters from the other worktree"
yes_ a release stack "P1 #1"
no_ a take stack "P2b #3"                      # free, but P2 is first in line
no_ a take stack "P1 #4"                       # releaser goes to the back
b take stack "P2 #2" | grep -q '^took stack$' && ok "head of the queue (worktree two) takes it" || bad "P2 did not take"
no_ a take stack "P1 #4"; yes_ b release stack "P2 #2"
no_ a take stack "P1 #4"; yes_ a take stack "P2b #3"                                 # P2b before P1
no_ b release stack "P1 #4"
yes_ a release stack "P2b #3"; yes_ b take stack "P1 #4"; yes_ b release stack "P1 #4"
expect "$(a queued stack)" 0 "queue empty after the sequence"

fresh_env; echo "## 3. release with another tag is refused"
yes_ a take stack "t-10"
out=$(b release stack "t-11" 2>&1); rc=$?
expect "$rc" 1 "release with another tag exits 1"
echo "$out" | grep -q "^REFUSED: stack is held by 't-10', not 't-11'$" && ok "refusal names holder and caller" || bad "refusal text: $out"
no_ b release stack "t-1"                      # a prefix of the holder's tag is not the holder
no_ b release stack ""                         # the tag is mandatory
no_ b release stack
a status | grep -q '^stack: t-10 ' && ok "lock still held after refused releases" || bad "lock lost"
yes_ a release stack "t-10"
expect "$(a release stack t-10)" "stack already free" "releasing a free lock is a no-op"

fresh_env; echo "## 4. real race: background wait loops from both worktrees"
log="$T/order.log"; : > "$log"
yes_ a take stack "holder"
waiter() {  # dir tag -> waits, logs, holds briefly, releases
  ( cd "$1" && STACK_LOCK_POLL=1 "$L" wait stack "$2" >/dev/null && echo "$2" >> "$log" && sleep 1 && "$L" release stack "$2" >/dev/null ) &
}
waiter "$B" "w1-two"; p1=$!; sleep 1.5
waiter "$A" "w2-one"; p2=$!; sleep 1.5
waiter "$B" "w3-two"; p3=$!; sleep 1.5
( sleep 30; kill "$p1" "$p2" "$p3" 2>/dev/null ) & dog=$!
expect "$(b status | grep -c '^  queue')" 3 "three live waiters seen from worktree two"
expect "$(a queued stack)" 3 "three live waiters seen from worktree one"
yes_ a release stack "holder"
wait "$p1" "$p2" "$p3"; kill "$dog" 2>/dev/null; wait "$dog" 2>/dev/null
expect "$(tr '\n' ' ' < "$log")" "w1-two w2-one w3-two " "waiters took the lock first come first served"
expect "$(a status | head -2 | tr '\n' '|')" "stack: free|ship: free|" "every waiter released"

fresh_env; echo "## 5. atomic take: ten simultaneous takes on a free lock, one wins"
for i in 0 1 2 3 4 5 6 7 8 9; do
  d=$A; [ $((i % 2)) = 1 ] && d=$B
  ( cd "$d" && "$L" take race "r$i" > "$T/race.$i" 2>&1 ) &
done
wait
expect "$(cat "$T"/race.* | grep -c '^took race$')" 1 "exactly one simultaneous take won"
expect "$(ls "$STATE" | grep -c '^race\.lock$')" 1 "one lock dir"
holder=$(cat "$STATE/race.lock/tag"); yes_ a release race "$holder"
for i in 0 1 2 3 4 5 6 7 8 9; do a leave race "r$i" >/dev/null; done

fresh_env; echo "## 6. TTL: a waiter that stops polling drops out"
yes_ a take ship "A #1"; STACK_LOCK_QUEUE_TTL=2 no_ b take ship "B #2"; sleep 3
STACK_LOCK_QUEUE_TTL=2 no_ a take ship "C #3"
expect "$(STACK_LOCK_QUEUE_TTL=2 b queued ship)" 1 "the stale waiter is gone, the live one stays"
yes_ a release ship "A #1"; STACK_LOCK_QUEUE_TTL=2 yes_ b take ship "C #3"; yes_ b release ship "C #3"
# a killed wait loop drops out too
yes_ a take stack "K #0"
( cd "$B" && STACK_LOCK_POLL=1 exec "$L" wait stack "killed #1" >/dev/null ) & kp=$!
sleep 1.5; expect "$(a queued stack)" 1 "the wait loop is queued"
kill "$kp"; wait "$kp" 2>/dev/null; sleep 3
expect "$(STACK_LOCK_QUEUE_TTL=2 a queued stack)" 0 "a killed wait loop drops out after the TTL"
yes_ a release stack "K #0"

fresh_env; echo "## 7. leave removes a waiter at once"
yes_ a take ship "A #1"; no_ b take ship "B #2"; no_ a take ship "C #3"
yes_ b leave ship "B #2"
expect "$(a queued ship)" 1 "leave drops the entry immediately"
yes_ a release ship "A #1"; yes_ a take ship "C #3"
a status | grep -q '^ship: C #3 ' && ok "next in line took it after leave" || bad "status after leave"
yes_ a release ship "C #3"

fresh_env; echo "## 8. hold time"
yes_ a take stack "H #1"
a status | grep -q '^stack: H #1 · taken .* · held 0 min$' && ok "status shows holder and hold time" || bad "hold time: $(a status)"
b take stack "W #2" | grep -q '^busy stack: H #1 · taken .* · held 0 min · queue 1/1$' && ok "busy take shows hold and queue position" || bad "busy line"
yes_ b leave stack "W #2"; yes_ a release stack "H #1"

fresh_env; echo "## 9. overdue: one coordination line per hold, stack only"
yes_ a take stack "O #1"; yes_ a status
expect "$(lines)" 0 "nothing under the threshold"
STACK_LOCK_OVERDUE_SECS=0 yes_ a status
STACK_LOCK_OVERDUE_SECS=0 no_ b take stack "Q #2"
STACK_LOCK_OVERDUE_SECS=0 yes_ b status; STACK_LOCK_OVERDUE_SECS=0 yes_ a status
expect "$(lines)" 1 "four overdue checks in one hold write exactly one line"
grep -q ' · stack-lock · stack held > 0 min by O #1 (taken ' "$COORD" && ok "line wording" || bad "wording: $(cat "$COORD")"
yes_ a release stack "O #1"; STACK_LOCK_OVERDUE_SECS=0 yes_ b take stack "Q #2"; STACK_LOCK_OVERDUE_SECS=0 yes_ b status
expect "$(lines)" 2 "a new hold warns again"
yes_ b release stack "Q #2"
yes_ a take ship "S #1"; STACK_LOCK_OVERDUE_SECS=0 yes_ a status; yes_ a release ship "S #1"
expect "$(lines)" 2 "ship never warns"

fresh_env; echo "## 10. dirty and clean handover note"
yes_ a take stack "A #1"; yes_ a dirty stack "A #1"; no_ a dirty stack
yes_ a release stack "A #1"
b take stack "D #4" | grep -q '^stack dirty: A #1 images' && ok "next taker sees the note" || bad "take lacks the dirty note"
a status | grep -q '^  stack dirty: A #1 images' && ok "status shows the note" || bad "status lacks the note"
yes_ b clean stack "A #1"
a status | grep -q dirty && bad "note survives clean" || ok "clean drops the note"
yes_ b release stack "D #4"

fresh_env; echo "## 11. bad input"
no_ a clean; no_ a queued; no_ a dirty "" "X #1"; no_ a take "../evil" "x"; no_ a take Stack "x"; no_ a take stack ""
no_ a take stack "$(printf 'a\tb')"; no_ a frobnicate
[ ! -e "$T/evil.lock" ] && ok "a path-like lock name creates nothing" || bad "path traversal"
(cd "$A" && STACK_LOCK_QUEUE_TTL=abc "$L" status >/dev/null 2>&1); expect $? 2 "a non-numeric TTL is refused (exit 2)"

fresh_env; echo "## 12. fix round 1 (verify findings)"
echo "# F1 coordination file writes go through one mutex"
: > "$COORD"
i=0; while [ $i -lt 20 ]; do d=$A; [ $((i % 2)) = 1 ] && d=$B
  ( cd "$d" && "$L" claim "t-$i" "../wt-$i · claims: f$i · holds: none" >/dev/null 2>&1 ) & i=$((i + 1)); done
( cd "$A" && "$L" claim "t-10 verify" "../wt-10v · claims: e2e · holds: none" >/dev/null 2>&1 ) &
wait
expect "$(grep -c '^- t-[0-9]* · ' "$COORD")" 20 "twenty parallel claims from both worktrees all land"
yes_ a take stack "t-11"
( cd "$B" && "$L" unclaim "t-10" > "$T/unclaim.out" 2>&1 ) & up=$!
STACK_LOCK_OVERDUE_SECS=0 yes_ b status; wait "$up"; fresh_env
expect "$(grep -c 'held > ' "$COORD")" 1 "the overdue line survives a concurrent unclaim"
expect "$(grep -c '^- t-10 \(verify \)\{0,1\}· ' "$COORD")" 0 "unclaim removes t-10 and t-10 verify claim lines"
expect "$(grep -c '^- t-1[0-9]* · \|^- t-[0-9] · ' "$COORD")" 19 "the other nineteen claims stay (t-1, t-11 to t-19 are not t-10)"
expect "$(grep -c '^- t-10 ' "$T/unclaim.out")" 2 "unclaim prints the lines it removed"
yes_ a claim "t-3" "../wt-3 · claims: g · holds: stack"
expect "$(grep -c '^- t-3 · ' "$COORD")" 1 "claim replaces the tag's own line"
grep -q '^- t-3 · ../wt-3 · claims: g · holds: stack$' "$COORD" && ok "claim writes the new text" || bad "claim text: $(grep 't-3 ' "$COORD")"
yes_ a release stack "t-11"
echo "# F2 unattributed lock dir"
mkdir "$STATE/stack.lock"
a status | grep -q '^stack: unattributed' && ok "status shows an unattributed lock" || bad "status: $(a status | head -1)"
no_ b take stack "t-20"; yes_ b leave stack "t-20"
no_ a release stack "t-10"
no_ a release stack --force-unattributed t-10
yes_ a release stack --force-unattributed
[ ! -e "$STATE/stack.lock" ] && ok "--force-unattributed clears it" || bad "unattributed lock left"
yes_ a take stack "t-21"; no_ a release stack --force-unattributed
[ -d "$STATE/stack.lock" ] && ok "--force-unattributed refuses an attributed lock" || bad "attributed lock forced"
expect "$(ls -a "$STATE/stack.lock" | grep -vc '^\.\{1,2\}$')" 3 "lock dir holds exactly tag, since and its nonce"
yes_ a release stack "t-21"
echo "# F3 the holder taking again"
yes_ a take stack "t-30"
out=$(b take stack "t-30"); rc=$?
expect "$rc" 0 "holder's second take succeeds"
expect "$out" "already held stack by t-30" "and says so"
expect "$(a queued stack)" 0 "without joining the queue"
out=$(cd "$B" && STACK_LOCK_POLL=1 timeout 10 "$L" wait stack "t-30"); expect "$out" "already held stack by t-30" "wait returns at once for the holder"
yes_ a release stack "t-30"
echo "# F4 tag characters and string comparison"
no_ a take stack 'back\slash'
no_ a take stack "$(printf 'bell\007')"
yes_ a take stack "holder"
no_ a take stack "1"; no_ a take stack "1.0"; no_ b take stack "01"
expect "$(a queued stack)" 3 "numeric-looking tags 1, 1.0 and 01 stay three entries"
yes_ a leave stack "1.0"
expect "$(a queued stack)" 2 "leave 1.0 removes only 1.0"
yes_ a leave stack "1"; yes_ a leave stack "01"; yes_ a release stack "holder"
echo "# F5 a stale queue mutex broken by many waiters at once"
for n in 6 20; do
  yes_ a take stack "hold-$n"
  mkdir "$STATE/stack.qm"; touch -t 202001010000 "$STATE/stack.qm"
  i=0; while [ $i -lt $n ]; do d=$A; [ $((i % 2)) = 1 ] && d=$B
    ( cd "$d" && "$L" take stack "w$n-$i" >/dev/null 2>&1 ) & i=$((i + 1)); done
  wait
  expect "$(a queued stack)" "$n" "N=$n concurrent takes on a stale mutex: the queue keeps all $n"
  [ ! -e "$STATE/stack.qm" ] && ok "N=$n: no mutex left behind" || bad "N=$n: mutex left"
  i=0; while [ $i -lt $n ]; do a leave stack "w$n-$i" >/dev/null; i=$((i + 1)); done
  yes_ a release stack "hold-$n"
done
echo "# F6 clean takes the note's tag"
yes_ a take stack "t-40"; yes_ a dirty stack "t-40"; yes_ a release stack "t-40"
no_ b clean stack
yes_ b clean stack "t-41"
[ -s "$STATE/stack.dirty" ] && ok "clean with another tag keeps the note" || bad "note removed by another tag"
yes_ b clean stack "t-40"
[ ! -e "$STATE/stack.dirty" ] && ok "clean with the note's tag removes it" || bad "note kept"
echo "# F7 wait refuses a poll interval longer than the queue TTL"
(cd "$A" && STACK_LOCK_POLL=400 timeout 10 "$L" wait stack "t-50" >/dev/null 2>&1); expect $? 2 "STACK_LOCK_POLL above the TTL is refused"
expect "$(a queued stack)" 0 "and nothing joined the queue"
: > "$COORD"

echo "# R2 unclaim reports only what it really removed"
yes_ a claim "t-60" "../wt-60 · claims: x · holds: none"
mkdir "$COORD.unclaim.tmp"
out=$(a unclaim "t-60" 2>/dev/null); rc=$?
[ "$rc" != 0 ] && ok "unclaim exits nonzero when the rewrite fails" || bad "unclaim rc=$rc on a failed rewrite"
expect "$out" "" "and prints no removed line"
grep -q '^- t-60 · ' "$COORD" && ok "the claim is still there" || bad "claim lost on a failed rewrite"
rmdir "$COORD.unclaim.tmp"
yes_ b take stack "t-60 verify"
(cd "$A" && "$L" unclaim "t-60" --unless-held >/dev/null 2>&1); expect $? 3 "unclaim --unless-held refuses while the ticket holds a lock (exit 3)"
grep -q '^- t-60 · ' "$COORD" && ok "and keeps the claim" || bad "claim removed while held"
yes_ b release stack "t-60 verify"
expect "$(a unclaim "t-60" --unless-held)" "- t-60 · ../wt-60 · claims: x · holds: none" "unclaim --unless-held removes it once the lock is free"
: > "$COORD"

fresh_env; echo "## 13. a UTF-8 locale changes nothing"
U=$(locale -a 2>/dev/null | grep -ixE 'en_US\.UTF-?8|C\.UTF-?8' | head -1)
if [ -z "$U" ]; then bad "no UTF-8 locale on this machine to test with"; else
  u() { (cd "$A" && LC_ALL=$U LANG=$U "$L" "$@"); }
  no_ u take Stack x
  no_ u take "stAck" x
  expect "$(u queued stack)" 0 "under $U the refused upper-case names left the queue empty"
  yes_ u take stack "t-70"
  u status | grep -q '^stack: t-70 · taken ' && ok "under $U status prints the holder with its '·' intact" || bad "status under $U: $(u status)"
  expect "$(u take stack t-70)" "already held stack by t-70" "under $U the holder's second take says already held"
  yes_ u release stack "t-70"
  expect "$(u queued stack)" 0 "under $U the queue is empty after release"
fi

fresh_env; echo "## 14. git status stays clean"
rm -rf "$A/sub"
expect "$(g -C "$A" status --porcelain --ignored)" "" "worktree one: git status empty"
expect "$(g -C "$B" status --porcelain --ignored)" "" "worktree two: git status empty"
expect "$(g -C "$R" status --porcelain --ignored)" "" "main checkout: git status empty"

echo; [ $fails = 0 ] && echo "stack-lock check: ALL PASS" || echo "stack-lock check: $fails FAILED"
exit $(( fails > 0 ))
