#!/bin/sh
# stack-lock.sh: mutex plus first-come-first-served queue for a shared stack, shared by every worktree of one repo.
# usage: stack-lock.sh wait|take <lock> "<tag>" | release <lock> "<tag>" | release <lock> --force-unattributed
#        | leave <lock> "<tag>" | status [<lock>...] | queued <lock> | dirty <lock> "<tag>" | clean <lock> "<tag>"
#        | claim "<tag>" "<text>" | unclaim "<tag>" [--unless-held]
# <lock> is a lower-case name such as stack or ship. <tag> names the holder (the ticket, e.g. "t-10", optionally
# "t-10 verify"); keep it the same for a whole wait. State lives in $(git rev-parse --git-common-dir)/ai-workflow/, so
# every worktree sees it and git never tracks it.
# Take: the lock dir is built complete (tag, since, nonce) under a temp name and renamed into place, so a lock dir
# always names its holder. A holder that takes again gets "already held" without joining the queue.
# Queue: a failed "take" joins <lock>.queue. While the lock is free only the head of the queue may take it. Every "take"
# refreshes the caller's entry (position kept); an entry not refreshed for STACK_LOCK_QUEUE_TTL seconds (default 300) is
# dropped, so a loop that stopped can't block the lock. "leave" drops an entry at once.
# Coordination file: every write to it (claim lines, the overdue line) happens under one mutex, _coord.qm.
# A "stack" hold past STACK_LOCK_OVERDUE_SECS (default 2700 = 45 min) appends one line to it, once per hold.
# "dirty" leaves a handover note next to the lock that the next taker sees; "clean" drops it when the tag matches.
# Env: STACK_LOCK_DIR (state dir), STACK_LOCK_COORD_FILE, STACK_LOCK_QUEUE_TTL, STACK_LOCK_OVERDUE_SECS, STACK_LOCK_POLL.
set -u
# Bracket ranges, awk, sort and wc follow the locale; under a UTF-8 collation [a-z] can match upper case. Every
# pattern here is meant byte-wise, so pin the C locale. Multi-byte text such as the status '·' passes through as bytes.
export LC_ALL=C
me=$(basename "$0")
die() { echo "$me: $*" >&2; exit 2; }
usage() { echo "usage: $me wait|take <lock> \"<tag>\" | release <lock> \"<tag>\" | release <lock> --force-unattributed | leave <lock> \"<tag>\" | status [<lock>...] | queued <lock> | dirty <lock> \"<tag>\" | clean <lock> \"<tag>\" | claim \"<tag>\" \"<text>\" | unclaim \"<tag>\" [--unless-held]" >&2; exit 2; }

if [ -n "${STACK_LOCK_DIR:-}" ]; then
  D=$STACK_LOCK_DIR
else
  common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || die "not inside a git repo (or set STACK_LOCK_DIR)"
  D="$common/ai-workflow"
fi
mkdir -p "$D" 2>/dev/null || die "cannot create $D"
TTL="${STACK_LOCK_QUEUE_TTL:-300}"
OVERDUE="${STACK_LOCK_OVERDUE_SECS:-2700}"
POLL="${STACK_LOCK_POLL:-60}"
COORD="${STACK_LOCK_COORD_FILE:-$D/coord.md}"
STALE=5   # seconds after which a mutex dir counts as left behind by a killed caller
for n in "$TTL" "$OVERDUE" "$POLL"; do case "$n" in ''|*[!0-9]*) die "TTL, overdue and poll settings must be whole seconds" ;; esac; done
seq_=0

name_ok() { case "$1" in ''|-*|*[!a-z0-9-]*) die "lock name must be lower-case letters, digits and dashes: '$1'" ;; esac; }
# Tags reach awk only through ENVIRON, but backslashes and control characters are still refused outright.
tag_ok()  { [ -n "$1" ] || usage
            [ "$(printf '%s' "$1" | LC_ALL=C tr -d '\000-\037\177\\')" = "$1" ] || die "tag must not contain a backslash or control characters"; }
mtime()   { stat -f %m "$1" 2>/dev/null || stat -c %Y "$1" 2>/dev/null; }

# mkdir mutex. A mutex dir older than STALE seconds was left by a killed caller. Breakers take turns through a second
# mkdir (<mutex>.break), re-check the age under it, then rename the stale dir to a unique name and remove it: the
# re-check and the rename happen while no other breaker can act, so a fresh mutex is never broken. A .break left by a
# killed breaker is itself dropped after twice STALE.
mlock() {
  m="$D/$1"; i=0
  until mkdir "$m" 2>/dev/null; do
    i=$((i+1))
    if [ $((i % 10)) = 0 ]; then
      t=$(mtime "$m")
      if [ -n "$t" ] && [ $(( $(date +%s) - t )) -ge "$STALE" ]; then
        if mkdir "$m.break" 2>/dev/null; then
          t=$(mtime "$m")
          if [ -n "$t" ] && [ $(( $(date +%s) - t )) -ge "$STALE" ]; then
            seq_=$((seq_+1)); g="$m.broken.$$.$seq_"
            mv "$m" "$g" 2>/dev/null && rm -rf "$g"
          fi
          rmdir "$m.break" 2>/dev/null
        else
          t=$(mtime "$m.break")
          [ -n "$t" ] && [ $(( $(date +%s) - t )) -ge $((STALE * 2)) ] && rmdir "$m.break" 2>/dev/null
        fi
      fi
    fi
    sleep 0.1
  done
}
munlock() { rmdir "$D/$1" 2>/dev/null; }
qlock()   { mlock "$1.qm"; }
qunlock() { munlock "$1.qm"; }

# Prune stale entries; with a tag, refresh it in place or append it at the back. Tags compare as strings.
qsync()   { touch "$D/$1.queue"; ME="${2:-}" awk -F'\t' -v now="$(date +%s)" -v ttl="$TTL" 'BEGIN{OFS="\t"; me=ENVIRON["ME"]}
            ($2 "") == me && me != "" {$1=now; seen=1; print; next} $1>=now-ttl {print}
            END{ if (me!="" && !seen) print now, me }' "$D/$1.queue" > "$D/$1.queue.tmp" && mv "$D/$1.queue.tmp" "$D/$1.queue"; }
owner()   { cat "$D/$1.lock/tag" 2>/dev/null; }
since()   { cat "$D/$1.lock/since" 2>/dev/null; }
stamp()   { date -r "$1" '+%F %T' 2>/dev/null || date -d "@$1" '+%F %T' 2>/dev/null; }
held()    { s=$(since "$1"); [ -n "$s" ] && echo " · taken $(stamp "$s") · held $(( ($(date +%s) - s) / 60 )) min"; }
holder()  { o=$(owner "$1"); if [ -n "$o" ]; then echo "$o"; else echo "unattributed (no holder tag; if no session holds it: $me release $1 --force-unattributed)"; fi; }
# Once per hold: the marker lives inside the lock dir, so release clears it and the next hold can warn again.
overdue() { [ "$1" = stack ] && [ -d "$D/$1.lock" ] || return 0
            s=$(since "$1"); [ -n "$s" ] && [ $(( $(date +%s) - s )) -ge "$OVERDUE" ] || return 0
            mkdir "$D/$1.lock/warned" 2>/dev/null || return 0
            line="$(date '+%F %H:%M') · stack-lock · $1 held > $((OVERDUE / 60)) min by $(owner "$1") (taken $(stamp "$s"))"
            mlock _coord.qm; printf '%s\n' "$line" >> "$COORD"; munlock _coord.qm; }
dirtynote() { [ -s "$D/$1.dirty" ] && cat "$D/$1.dirty"; return 0; }
# The tag a handover note names: "<lock> dirty: <tag> images <date> <time>".
notetag() { sed -n "s/^$1 dirty: \\(.*\\) images [0-9-]* [0-9:]*\$/\\1/p" "$D/$1.dirty" 2>/dev/null | head -n 1; }
# Claim lines: the tag is the text before the first " · ", after an optional "- " or "* " list marker. A line belongs
# to a tag when its tag is the tag itself or starts with the tag and a space ("t-10 verify" belongs to t-10).
CLAIM_AWK='function mine(l,  i, f) { sub(/^[-*] /, "", l); i = index(l, " · "); if (i == 0) return 0; f = substr(l, 1, i - 1); return f == t || index(f, t " ") == 1 }'
coord_ok() { [ ! -L "$COORD" ] || { echo "$me: $COORD is a symlink; edit it by hand" >&2; exit 1; }; }

take() {  # lock tag -> 0 when this call took the lock or already holds it
  if [ "$(owner "$1")" = "$2" ]; then echo "already held $1 by $2"; return 0; fi
  qlock "$1"; qsync "$1" "$2"; q="$D/$1.queue"
  head=$(head -1 "$q" | cut -f2-)
  if [ "$head" = "$2" ] && [ ! -e "$D/$1.lock" ]; then
    seq_=$((seq_+1)); nonce="$$.$seq_.$(date +%s)"; tmp="$D/.$1.lock.new.$nonce"
    mkdir "$tmp" && printf '%s\n' "$2" > "$tmp/tag" && date +%s > "$tmp/since" && printf '%s\n' "$nonce" > "$tmp/nonce"
    # mv onto an existing dir would move inside it: check the nonce to know whether the rename put ours in place.
    mv "$tmp" "$D/$1.lock" 2>/dev/null
    if [ "$(cat "$D/$1.lock/nonce" 2>/dev/null)" = "$nonce" ]; then
      tail -n +2 "$q" > "$q.tmp" && mv "$q.tmp" "$q"; qunlock "$1"; echo "took $1"
      dirtynote "$1" | sed 's/$/ (put the stack back on :latest before your run)/'; return 0
    fi
    rm -rf "$tmp" "$D/$1.lock/.$1.lock.new.$nonce"
  fi
  pos=$(ME="$2" awk -F'\t' '($2 "") == ENVIRON["ME"] {print NR}' "$q"); n=$(wc -l < "$q" | tr -d ' '); qunlock "$1"
  if [ -d "$D/$1.lock" ]; then echo "busy $1: $(holder "$1")$(held "$1") · queue $pos/$n"; overdue "$1"
  else echo "waiting $1: free, but '$head' is first in line · queue $pos/$n"; fi
  return 1
}

cmd=${1:-}; [ $# -gt 0 ] && shift
case "$cmd" in
  wait)    [ $# = 2 ] || usage; name_ok "$1"; tag_ok "$2"
           [ "$POLL" -lt "$TTL" ] || die "STACK_LOCK_POLL ($POLL s) must be shorter than STACK_LOCK_QUEUE_TTL ($TTL s), or the wait drops out of its own queue"
           # Never returns without the lock, so `stack-lock.sh wait stack "<tag>" && <run>` is safe.
           until take "$1" "$2"; do sleep "$POLL"; done; exit 0 ;;
  take)    [ $# = 2 ] || usage; name_ok "$1"; tag_ok "$2"; take "$1" "$2"; exit $? ;;
  leave)   [ $# = 2 ] || usage; name_ok "$1"; tag_ok "$2"
           qlock "$1"; qsync "$1"; ME="$2" awk -F'\t' '($2 "") != ENVIRON["ME"]' "$D/$1.queue" > "$D/$1.queue.tmp" && mv "$D/$1.queue.tmp" "$D/$1.queue"
           qunlock "$1"; echo "left $1 queue" ;;
  release) [ $# = 2 ] || usage; name_ok "$1"
           [ -d "$D/$1.lock" ] || { echo "$1 already free"; exit 0; }
           o=$(owner "$1")
           if [ "$2" = --force-unattributed ]; then
             [ -z "$o" ] || { echo "REFUSED: $1 is held by '$o'; --force-unattributed clears only a lock with no holder tag" >&2; exit 1; }
             rm -rf "$D/$1.lock"; echo "released unattributed $1"; exit 0
           fi
           tag_ok "$2"
           [ -n "$o" ] || { echo "REFUSED: $1 has no holder tag; if no session holds it: $me release $1 --force-unattributed" >&2; exit 1; }
           [ "$o" = "$2" ] || { echo "REFUSED: $1 is held by '$o', not '$2'" >&2; exit 1; }
           rm -rf "$D/$1.lock"; echo "released $1" ;;
  queued)  [ $# = 1 ] || usage; name_ok "$1"
           qlock "$1"; qsync "$1"; n=$(wc -l < "$D/$1.queue" | tr -d ' '); qunlock "$1"; echo "$n" ;;
  dirty)   [ $# = 2 ] || usage; name_ok "$1"; tag_ok "$2"
           qlock "$1"; echo "$1 dirty: $2 images $(date '+%F %T')" > "$D/$1.dirty"; qunlock "$1"; echo "marked $1 dirty" ;;
  clean)   [ $# = 2 ] || usage; name_ok "$1"; tag_ok "$2"
           qlock "$1"
           if [ ! -e "$D/$1.dirty" ]; then qunlock "$1"; echo "$1 has no handover note"; exit 0; fi
           nt=$(notetag "$1")
           if [ "$nt" = "$2" ]; then rm -f "$D/$1.dirty"; qunlock "$1"; echo "cleaned $1"; exit 0; fi
           qunlock "$1"; echo "kept $1 handover note: it names '${nt:-?}', not '$2'"; exit 0 ;;
  claim)   [ $# = 2 ] || usage; tag_ok "$1"
           case "$2" in *"
"*) die "claim text must be one line" ;; esac
           coord_ok; mlock _coord.qm; touch "$COORD"
           # Replace this exact tag's line (not "t-10 verify" when the tag is "t-10"), keeping its place; else append.
           ME="$1" TEXT="$2" awk 'BEGIN{t=ENVIRON["ME"]; line="- " t " · " ENVIRON["TEXT"]}
             { l=$0; sub(/^[-*] /, "", l); i=index(l, " · ") }
             i > 0 && substr(l, 1, i-1) == t { if (!done) print line; done=1; next } { print }
             END{ if (!done) print line }' "$COORD" > "$COORD.claim.tmp" && mv "$COORD.claim.tmp" "$COORD"
           munlock _coord.qm; echo "claimed: - $1 · $2" ;;
  unclaim) # --unless-held (tidy): refuse with exit 3 while any lock is held by this tag (or "<tag> <stage>"), or names
           # no holder; checked under the coordination-file mutex, so a lock taken just before the call counts.
           [ $# = 1 ] || { [ $# = 2 ] && [ "$2" = --unless-held ]; } || usage; tag_ok "$1"
           [ -e "$COORD" ] || exit 0
           coord_ok; mlock _coord.qm
           if [ $# = 2 ]; then
             for l in "$D"/*.lock; do
               [ -d "$l" ] || continue
               o=$(cat "$l/tag" 2>/dev/null) || o=""
               case "$o" in ""|"$1"|"$1 "*) munlock _coord.qm; echo "HELD: $(basename "$l" .lock) is held by '${o:-no holder tag}'" >&2; exit 3 ;; esac
             done
           fi
           gone=$(ME="$1" awk "BEGIN{t=ENVIRON[\"ME\"]} $CLAIM_AWK mine(\$0)" "$COORD")
           if ME="$1" awk "BEGIN{t=ENVIRON[\"ME\"]} $CLAIM_AWK !mine(\$0)" "$COORD" > "$COORD.unclaim.tmp" 2>/dev/null && mv "$COORD.unclaim.tmp" "$COORD" 2>/dev/null; then
             munlock _coord.qm; [ -z "$gone" ] || printf '%s\n' "$gone"; exit 0
           fi
           [ -d "$COORD.unclaim.tmp" ] || rm -f "$COORD.unclaim.tmp"
           munlock _coord.qm; echo "$me: could not rewrite $COORD; nothing removed" >&2; exit 1 ;;
  status)  [ $# -gt 0 ] || set -- stack ship
           for l in "$@"; do
             name_ok "$l"
             if [ -d "$D/$l.lock" ]; then echo "$l: $(holder "$l")$(held "$l")"; else echo "$l: free"; fi
             overdue "$l"; dirtynote "$l" | sed 's/^/  /'
             [ -s "$D/$l.queue" ] && awk -F'\t' -v now="$(date +%s)" -v ttl="$TTL" '$1>=now-ttl{printf "  queue %d: %s (polled %ds ago)\n", ++i, $2, now-$1}' "$D/$l.queue"
           done
           echo "coordination file: $COORD"; exit 0 ;;
  *)       usage ;;
esac
