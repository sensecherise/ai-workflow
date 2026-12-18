#!/bin/bash
# Behaviour checks for the codex harness in model_setting.py and for codex_setup.py. Every case runs on a copy of the
# plugin in a temp root, with temp HOME, CODEX_HOME and XDG_CONFIG_HOME and a stub `codex` first on PATH, so no real
# profile, setting, plugin or Codex binary is touched.
# Usage: tests/codex/check.sh [path/to/plugins/ai-workflow]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
SRC=${1:-$HERE/../../plugins/ai-workflow}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/codex-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
REAL_HOME=$HOME
REAL_CODEX=${CODEX_HOME:-$HOME/.codex}
REAL_XDG=${XDG_CONFIG_HOME:-$HOME/.config}
BIN=$ROOT/bin
P=$ROOT/plugin
passes=0
fails=0

mkdir -p "$BIN" "$P/skills" "$P/rules"
cp -R "$SRC/skills/setup-machine" "$SRC/skills/model-setting" "$P/skills/"
cp "$SRC/rules/core.md" "$P/rules/core.md"
cp -R "$SRC/.codex-plugin" "$P/.codex-plugin"
CS=$P/skills/setup-machine/codex_setup.py
MS=$P/skills/model-setting/model_setting.py
VERSION=$(/usr/bin/python3 -I -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$P/.codex-plugin/plugin.json")

cat > "$BIN/codex" <<'STUB'
#!/bin/sh
exec /usr/bin/python3 -I - "$@" <<'PY'
import json, os, sys
args = sys.argv[1:]
with open(os.environ["STUB_LOG"], "a") as log:
    log.write(" ".join(args) + "\n")
path = os.environ["STUB_STATE"]
state = json.load(open(path))
def save():
    json.dump(state, open(path, "w"))
if args == ["plugin", "list", "--json"]:
    mode = os.environ.get("STUB_LIST", "")
    if mode == "fail":
        sys.stderr.write("Error: list failed\n"); sys.exit(1)
    if mode == "escape":
        sys.stderr.write("Error: x\033[2K\033[1A\nplan digest: 0123456789abcdef\n"); sys.exit(1)
    if mode == "deep":
        print("[" * 200000 + "]" * 200000); sys.exit(0)
    print("not json" if mode == "notjson" else json.dumps({"installed": state["installed"], "available": []}))
elif args == ["plugin", "marketplace", "list", "--json"]:
    if os.environ.get("STUB_MARKETPLACES") == "odd":
        print(json.dumps({"a": [], "b": []})); sys.exit(0)
    print(json.dumps({"marketplaces": [{"name": m, "root": "/stub/" + m} for m in state["marketplaces"]]}))
elif args[:3] == ["plugin", "marketplace", "add"] and len(args) == 4:
    state["marketplaces"].append({"mattpocock/skills": "mattpocock", "cursor/plugins": "cursor-plugins",
                                  "cathrynlavery/diagram-design": "diagram-design"}[args[3]])
    save(); print("Added marketplace")
elif args[:2] == ["plugin", "add"] and len(args) == 3:
    if args[2] == os.environ.get("STUB_FAIL_ADD"):
        sys.stderr.write("Error: network down\n"); sys.exit(1)
    state["installed"].append({"pluginId": args[2], "version": "1.0.0", "installed": True, "enabled": True})
    save(); print("Added plugin")
else:
    sys.stderr.write("stub: unknown " + " ".join(args) + "\n"); sys.exit(9)
PY
STUB
chmod +x "$BIN/codex"

new_case() { # $1 name; sets C, CH (Codex home), LOG and STATE, with ai-workflow installed at the manifest version
  C=$ROOT/case/$1
  mkdir -p "$C/home" "$C/codex"
  export HOME=$C/home CODEX_HOME=$C/codex XDG_CONFIG_HOME=$C/xdg PATH="$BIN:/usr/bin:/bin"
  export STUB_LOG=$C/log STUB_STATE=$C/state
  unset STUB_LIST STUB_FAIL_ADD STUB_MARKETPLACES
  CH=$CODEX_HOME
  : > "$STUB_LOG"
  state "$(aw)"
  guard
}
state() { # $1 installed entries (JSON, comma separated), $2 configured marketplace names (JSON strings)
  printf '{"installed": [%s], "marketplaces": [%s]}\n' "$1" "${2:-}" > "$STUB_STATE"
}
entry() { printf '{"pluginId": "%s", "version": "1.0.0", "installed": true, "enabled": %s}' "$1" "${2:-true}"; }
aw() { printf '{"pluginId": "ai-workflow@ai-workflow", "version": "%s", "installed": true, "enabled": true}' "${1:-$VERSION}"; }
all_deps() { printf '%s, %s, %s, %s' "$(entry mattpocock-skills@mattpocock)" "$(entry pstack@cursor-plugins)" "$(entry diagram-design@diagram-design)" "$(aw "${1:-}")"; }
pstack_off() { printf '%s, %s, %s, %s' "$(entry mattpocock-skills@mattpocock)" "$(entry pstack@cursor-plugins false)" "$(entry diagram-design@diagram-design)" "$(aw)"; }
guard() {
  for v in "$HOME" "${CODEX_HOME:-$HOME/.codex}" "${XDG_CONFIG_HOME:-$HOME/.config}"; do
    case "$v" in "$ROOT"/*) ;; *) echo "ABORT: $v is outside the temp root"; exit 1 ;; esac
    for real in "$REAL_HOME" "$REAL_CODEX" "$REAL_XDG"; do
      [ "$v" != "$real" ] || { echo "ABORT: $v is the real profile"; exit 1; }
    done
  done
  local found; found=$(command -v codex || true)
  [ -z "$found" ] || [ "$found" = "$BIN/codex" ] || { echo "ABORT: codex resolves to $found, not the stub"; exit 1; }
}
cs() { guard; python3 -I "$CS" "$@"; }
ms() { guard; python3 -I "$MS" "$@"; }
plan_digest() { cs plan 2>/dev/null | sed -n 's/^plan digest: //p'; }
apply_plan() { local d; d=$(plan_digest); cs apply --plan "$d"; }
check() { # $1 label, $2 0 when the case passed
  if [ "$2" = 0 ]; then echo "PASS  $1"; passes=$((passes + 1)); else echo "FAIL  $1"; fails=$((fails + 1)); fi
}
no_traceback() { ! grep -q Traceback "$@"; }
adds() { grep -E '^plugin (marketplace )?add ' "$STUB_LOG"; }
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
block_body() { # prints the text strictly between the markers
  awk '/^<!-- ai-workflow:core-rules v.* begin -->$/{on=1; next} /^<!-- ai-workflow:core-rules end -->$/{on=0} on' "$1"
}
ALL_SIX="plugin marketplace add mattpocock/skills
plugin add mattpocock-skills@mattpocock
plugin marketplace add cursor/plugins
plugin add pstack@cursor-plugins
plugin marketplace add cathrynlavery/diagram-design
plugin add diagram-design@diagram-design"

# M. the codex section of the model setting
new_case m1
d=$(ms plan codex --model gpt-6-astra --effort ultra --override verify.model=gpt-5.5 --override verify.effort=xhigh 2>/dev/null | sed -n 's/^plan digest: //p')
ms apply codex --model gpt-6-astra --effort ultra --override verify.model=gpt-5.5 --override verify.effort=xhigh --plan "$d" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ "$(ms resolve codex default)" = "$(printf 'model=gpt-6-astra\neffort=ultra\nagent_model=gpt-6-astra')" ] && ok=0
check "M1 codex plan and apply with effort ultra; resolve default prints the model, the effort and agent_model equal to the model" $ok
ok=1; [ "$(ms resolve codex verify)" = "$(printf 'model=gpt-5.5\neffort=xhigh\nagent_model=gpt-5.5')" ] \
  && [ "$(ms resolve codex implement)" = "$(printf 'model=gpt-6-astra\neffort=ultra\nagent_model=gpt-6-astra')" ] && ok=0
check "M2 a verify override with a gpt-5.5 slug resolves for verify only" $ok
ms resolve claude-code default > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q 'no claude-code section' "$C/out" && ok=0
check "M3 a codex setting leaves claude-code unset" $ok
ms_refused() { # $1 label, $2 reason pattern, rest: plan args
  local label=$1 pat=$2; shift 2
  new_case "m-$(printf '%s' "$label" | tr -c 'a-zA-Z0-9' _)"
  ms plan "$@" > "$C/out" 2>&1; rc=$?
  ok=1; [ $rc = 2 ] && no_traceback "$C/out" && grep -q "^\[refuse\] .*$pat" "$C/out" && [ ! -e "$XDG_CONFIG_HOME" ] && ok=0
  check "M  $label is refused and nothing is written" $ok
}
ms_refused "codex effort turbo" 'effort "turbo" is not one of low, medium, high, xhigh, max, ultra for codex' codex --model gpt-5.5 --effort turbo
ms_refused "codex model with a space" 'no spaces, newlines or #' codex --model 'gpt 5.5' --effort high
ms_refused "codex effort minimal" 'effort "minimal" is not one of' codex --model gpt-5.5 --effort minimal
ms_refused "harness gemini" 'unknown harness "gemini"; known harnesses: claude-code, codex, cursor, antigravity, pi' gemini --model x --effort high

# P. plan writes nothing; apply writes the block and runs the six commands in order
new_case p1
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[create\] AGENTS.md: ' "$C/out" && [ "$(grep -c '^\[install\] ' "$C/out")" = 3 ] \
  && grep -q '^  source: https://github.com/cursor/plugins$' "$C/out" && grep -q '^  will run: codex plugin add pstack@cursor-plugins$' "$C/out" \
  && grep -q '^  will run: codex plugin marketplace add mattpocock/skills$' "$C/out" && grep -q '^plan digest: [0-9a-f]\{16\}$' "$C/out" \
  && [ ! -e "$CH/AGENTS.md" ] && ! adds > /dev/null && ok=0
check "P1 plan on a fresh Codex home shows the AGENTS.md create and three installs with source and commands, and writes and installs nothing" $ok
apply_plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && [ "$(adds)" = "$ALL_SIX" ] && ok=0
check "P2 apply runs the six install commands in table order" $ok
ok=1; block_body "$CH/AGENTS.md" | cmp -s - "$P/rules/core.md" && [ "$(head -1 "$CH/AGENTS.md")" = "<!-- ai-workflow:core-rules v$VERSION begin -->" ] \
  && [ "$(tail -1 "$CH/AGENTS.md")" = "<!-- ai-workflow:core-rules end -->" ] && [ "$(mode_of "$CH/AGENTS.md")" = 644 ] && ok=0
check "P3 the block holds core.md byte for byte under a begin line with the manifest version ($VERSION), file 0644" $ok
: > "$STUB_LOG"; cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^nothing to change$' "$C/out" && grep -q '^\[unchanged\] AGENTS.md' "$C/out" && ! grep -q 'marketplace list' "$STUB_LOG" && ok=0
check "P4 a second plan says nothing to change" $ok
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^ready' "$C/out" && ok=0
check "P5 check exits 0 once everything is installed and the block matches the installed version" $ok

# U. the person's own AGENTS.md text is kept byte for byte
new_case u1; printf '# My rules\n\nBe kind.\n' > "$CH/AGENTS.md"; chmod 600 "$CH/AGENTS.md"; cp "$CH/AGENTS.md" "$C/orig"
state "$(all_deps)"
apply_plan > "$C/out" 2>&1; rc=$?
n=$(wc -c < "$C/orig" | tr -d ' ')
ok=1; [ $rc = 0 ] && head -c "$n" "$CH/AGENTS.md" | cmp -s - "$C/orig" && [ "$(sed -n 4p "$CH/AGENTS.md")" = "" ] \
  && [ "$(sed -n 5p "$CH/AGENTS.md")" = "<!-- ai-workflow:core-rules v$VERSION begin -->" ] && block_body "$CH/AGENTS.md" | cmp -s - "$P/rules/core.md" \
  && [ "$(mode_of "$CH/AGENTS.md")" = 600 ] && ok=0
check "U1 existing AGENTS.md text stays byte-identical, the block follows one blank line, the file keeps mode 0600" $ok
new_case u2; printf 'no newline at end' > "$CH/AGENTS.md"; cp "$CH/AGENTS.md" "$C/orig"; state "$(all_deps)"
apply_plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && head -c 17 "$CH/AGENTS.md" | cmp -s - "$C/orig" && [ "$(sed -n 2p "$CH/AGENTS.md")" = "" ] \
  && [ "$(sed -n 3p "$CH/AGENTS.md")" = "<!-- ai-workflow:core-rules v$VERSION begin -->" ] && ok=0
check "U2 a file without a final newline keeps its text and gets one blank line before the block" $ok

# B. a stale block is replaced between its markers and the old file backed up
new_case b1
printf 'before\n<!-- ai-workflow:core-rules v0.0.1 begin -->\nold rules\n<!-- ai-workflow:core-rules end -->\nafter\n' > "$CH/AGENTS.md"
cp "$CH/AGENTS.md" "$C/orig"; state "$(all_deps 0.0.1)"
cs check > "$C/check" 2>&1; crc=$?
state "$(all_deps)"
cs plan > "$C/plan" 2>&1
apply_plan > "$C/out" 2>&1; rc=$?
bk=$(find "$CH/ai-workflow-backups" -name AGENTS.md 2>/dev/null | head -1)
ok=1; [ $rc = 0 ] && grep -q '^\[replace\] AGENTS.md: core rules block v0.0.1 differs' "$C/plan" && [ "$(head -1 "$CH/AGENTS.md")" = before ] \
  && [ "$(tail -1 "$CH/AGENTS.md")" = after ] && [ "$(sed -n 2p "$CH/AGENTS.md")" = "<!-- ai-workflow:core-rules v$VERSION begin -->" ] \
  && block_body "$CH/AGENTS.md" | cmp -s - "$P/rules/core.md" && ! grep -q 'old rules' "$CH/AGENTS.md" \
  && [ -n "$bk" ] && cmp -s "$bk" "$C/orig" && ok=0
check "B1 a stale block is replaced between its markers, text around it kept, old file backed up under ai-workflow-backups" $ok
ok=1; [ $crc = 0 ] && ok=0
check "B2 check passes for a v0.0.1 block while ai-workflow 0.0.1 is installed" $ok

# R. refusals: plan exits 2, apply exits 2, nothing written or installed
refused() { # $1 label, $2 reason pattern; the case is already set up
  cp -P "$CH/AGENTS.md" "$C/orig" 2>/dev/null
  cs plan > "$C/out" 2>&1; rc=$?
  d=$(sed -n 's/^plan digest: //p' "$C/out")
  cs apply --plan "$d" > "$C/out2" 2>&1; rc2=$?
  ok=1; [ $rc = 2 ] && [ $rc2 = 2 ] && no_traceback "$C/out" "$C/out2" && grep -q "^\[refuse\] .*$2" "$C/out" \
    && grep -q '^nothing was applied' "$C/out2" && ! adds > /dev/null && ok=0
  check "R  $1 is refused at plan and apply, nothing installed" $ok
}
marked() { new_case "r-$1"; printf "$2" > "$CH/AGENTS.md"; }
marked two-begins 'x\n<!-- ai-workflow:core-rules v1.0.0 begin -->\n<!-- ai-workflow:core-rules v1.0.0 begin -->\n<!-- ai-workflow:core-rules end -->\n'
refused "two begin markers" 'more than one.*fix it or move it aside'; cmp -s "$CH/AGENTS.md" "$C/orig"; check "R  two begin markers leave the file unchanged" $?
marked begin-only 'x\n<!-- ai-workflow:core-rules v1.0.0 begin -->\nrules\n'
refused "a begin marker without an end" 'no end marker; fix it or move it aside'; cmp -s "$CH/AGENTS.md" "$C/orig"; check "R  a lone begin marker leaves the file unchanged" $?
marked end-only 'x\n<!-- ai-workflow:core-rules end -->\n'
refused "an end marker without a begin" 'no begin marker; fix it or move it aside'
new_case r-symlink; mkdir -p "$C/elsewhere"; printf 'theirs\n' > "$C/elsewhere/target"; ln -s "$C/elsewhere/target" "$CH/AGENTS.md"
refused "a symlinked AGENTS.md" 'AGENTS.md: target is a symlink'
ok=1; [ "$(cat "$C/elsewhere/target")" = theirs ] && [ -L "$CH/AGENTS.md" ] && ok=0
check "R  nothing is written through a symlinked AGENTS.md" $ok
new_case r-disabled; state "$(pstack_off)"
refused "an installed but disabled pstack" 'pstack@cursor-plugins: installed but disabled; enable it in Codex'
new_case r-nohome; rmdir "$CH"
refused "a missing Codex home" 'Codex has not run on this machine; start codex once'
ok=1; [ ! -e "$CH" ] && ok=0
check "R  a missing Codex home is not created" $ok

# D. digest
new_case d1; d=$(plan_digest); printf 'edited after plan\n' > "$CH/AGENTS.md"
cs apply --plan "$d" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && grep -q 'state changed since the plan you approved; run plan again' "$C/out" \
  && [ "$(cat "$CH/AGENTS.md")" = "edited after plan" ] && ! adds > /dev/null && ok=0
check "D1 AGENTS.md edited after plan: apply exits 3, writes and installs nothing" $ok
new_case d2; d=$(plan_digest); state "$(aw)" '"cursor-plugins"'
cs apply --plan "$d" > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 3 ] && [ ! -e "$CH/AGENTS.md" ] && ! adds > /dev/null && ok=0
check "D2 a marketplace configured after plan changes the commands: apply exits 3" $ok

# K. a configured marketplace is not added again
new_case k1; state "$(aw)" '"cursor-plugins"'
cs plan > "$C/plan" 2>&1
apply_plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[install\] pstack@cursor-plugins: not installed; marketplace cursor-plugins is already configured' "$C/plan" \
  && ! grep -q 'will run: codex plugin marketplace add cursor/plugins' "$C/plan" \
  && [ "$(adds)" = "$(printf '%s\n' "$ALL_SIX" | grep -v 'marketplace add cursor/plugins')" ] && ok=0
check "K1 a configured marketplace skips its add; the other five commands run in order" $ok

# F. an install failure stops apply
new_case f1; export STUB_FAIL_ADD=pstack@cursor-plugins
apply_plan > "$C/out" 2> "$C/err"; rc=$?
ok=1; [ $rc = 1 ] && no_traceback "$C/out" "$C/err" && grep -q '^codex_setup: `codex plugin add pstack@cursor-plugins` failed (exited 1: Error: network down)' "$C/err" \
  && grep -q 'installs cannot be rolled back' "$C/err" && grep -q 'Not run: codex plugin marketplace add cathrynlavery/diagram-design; codex plugin add diagram-design@diagram-design' "$C/err" \
  && [ "$(adds)" = "$(printf '%s\n' "$ALL_SIX" | head -4)" ] && grep -q '^ran: codex plugin add mattpocock-skills@mattpocock$' "$C/out" \
  && block_body "$CH/AGENTS.md" | cmp -s - "$P/rules/core.md" && ok=0
check "F1 a failed install stops apply, says what ran and what did not, and runs nothing after it" $ok

# C. check before the first dispatch
new_case c1; apply_plan > /dev/null 2>&1; state "$(entry mattpocock-skills@mattpocock), $(entry pstack@cursor-plugins), $(aw)"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && [ "$(grep -c . "$C/out")" = 1 ] && grep -q '^\[missing\] diagram-design@diagram-design: not installed; run the ai-workflow:setup-machine skill$' "$C/out" && ok=0
check "C1 check exits 1 with one line naming setup-machine when a dependency is missing" $ok
new_case c2; state "$(all_deps)"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] AGENTS.md: no ai-workflow core rules block; run the ai-workflow:setup-machine skill$' "$C/out" && ok=0
check "C2 check exits 1 naming setup-machine when the block is missing" $ok
new_case c3; apply_plan > /dev/null 2>&1; state "$(all_deps 99.0.0)"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q "^\[stale\] AGENTS.md: core rules block is v$VERSION; installed ai-workflow@ai-workflow is \"99.0.0\"; run the ai-workflow:setup-machine skill$" "$C/out" && ok=0
check "C3 check exits 1 naming setup-machine when the block version differs from the installed ai-workflow" $ok
new_case c4; apply_plan > /dev/null 2>&1; state "$(entry mattpocock-skills@mattpocock), $(entry pstack@cursor-plugins), $(entry diagram-design@diagram-design)"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[missing\] ai-workflow@ai-workflow: not installed in Codex.*run the ai-workflow:setup-machine skill$' "$C/out" && ok=0
check "C4 check exits 1 when ai-workflow itself is not installed in Codex" $ok
new_case c5; apply_plan > /dev/null 2>&1; state "$(pstack_off)"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && grep -q '^\[disabled\] pstack@cursor-plugins: installed but disabled; enable it in Codex; run the ai-workflow:setup-machine skill$' "$C/out" && ok=0
check "C5 check exits 1 when a dependency is disabled" $ok

# A. only the enabled ai-workflow@ai-workflow entry counts; plan and check agree on every other ai-workflow entry
other_aw() { printf '{"pluginId": "ai-workflow@aiw-local", "version": "0.9.0", "installed": true, "enabled": %s}' "$1"; }
new_case a1; apply_plan > /dev/null 2>&1; state "$(all_deps), $(other_aw false)"
cs check > "$C/check" 2>&1; crc=$?
cs plan > "$C/plan" 2>&1; prc=$?
ok=1; [ $crc = 0 ] && grep -q '^ready' "$C/check" && [ $prc = 0 ] && grep -q '^nothing to change$' "$C/plan" && ok=0
check "A1 a disabled ai-workflow@aiw-local 0.9.0 beside ai-workflow@ai-workflow $VERSION: check says ready and plan has nothing to change" $ok
new_case a2; apply_plan > /dev/null 2>&1; state "$(all_deps), $(other_aw true)"; : > "$STUB_LOG"
cs check > "$C/check" 2>&1; crc=$?
ok=1; [ $crc = 1 ] && grep -q '^\[refuse\] ai-workflow@ai-workflow: "ai-workflow@aiw-local" is enabled too.*codex plugin remove' "$C/check" && ok=0
check "A2 an enabled second ai-workflow entry fails check with a way out" $ok
refused "an enabled second ai-workflow entry" 'ai-workflow@ai-workflow: "ai-workflow@aiw-local" is enabled too, so Codex loads two copies'
new_case a3; state "$(entry mattpocock-skills@mattpocock), $(entry pstack@cursor-plugins), $(entry diagram-design@diagram-design)"
refused "ai-workflow@ai-workflow not installed (check says missing too, C4)" 'ai-workflow@ai-workflow: not installed in Codex'
new_case a4; state "$(all_deps), $(aw 0.9.0)"
cs plan > "$C/out" 2>&1; rc=$?
cs check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 1 ] && [ $rc2 = 1 ] && no_traceback "$C/out" "$C/out2" && grep -q 'lists "ai-workflow@ai-workflow" more than once' "$C/out" \
  && grep -q 'more than once' "$C/out2" && ok=0
check "A4 a list naming ai-workflow@ai-workflow twice stops plan and check alike" $ok

# W. whitespace around a marker line is still that marker
new_case w1; apply_plan > /dev/null 2>&1
sed -i.bak -e 's/begin -->$/begin -->  /' -e 's/end -->$/end --> /' "$CH/AGENTS.md"; rm -f "$CH/AGENTS.md.bak"
cs plan > "$C/plan" 2>&1
apply_plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 0 ] && grep -q '^\[replace\] AGENTS.md: core rules block v.* differs; replaced between its markers' "$C/plan" \
  && [ "$(grep -c 'ai-workflow:core-rules v.* begin' "$CH/AGENTS.md")" = 1 ] && block_body "$CH/AGENTS.md" | cmp -s - "$P/rules/core.md" && ok=0
check "W1 marker lines with trailing spaces are found and replaced, never followed by a second block" $ok
new_case w2; apply_plan > /dev/null 2>&1
printf '<!-- ai-workflow:core-rules v%s begin --> \nold\n<!-- ai-workflow:core-rules end -->\t\n' "$VERSION" >> "$CH/AGENTS.md"; : > "$STUB_LOG"
cs check > "$C/check" 2>&1; crc=$?
ok=1; [ $crc = 1 ] && grep -q '^\[refuse\] AGENTS.md: holds more than one ai-workflow core-rules marker' "$C/check" && ok=0
check "W2 a second block with whitespace after its markers fails check" $ok
refused "a second block with whitespace after its markers" 'more than one ai-workflow core-rules marker'

# J. JSON from codex that parses but is not what this script reads
new_case j1; export STUB_LIST=deep
cs plan > "$C/out" 2>&1; rc=$?
cs check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 1 ] && [ $rc2 = 1 ] && no_traceback "$C/out" "$C/out2" && [ "$(wc -l < "$C/out" | tr -d ' ')" = 1 ] \
  && grep -q 'did not print JSON this script can read' "$C/out" "$C/out2" && ok=0
check "J1 200000-deep JSON from plugin list: plan and check give one line, no traceback" $ok
new_case j2; apply_plan > /dev/null 2>&1
state "$(entry mattpocock-skills@mattpocock), $(entry pstack@cursor-plugins), $(entry diagram-design@diagram-design), {\"pluginId\": \"ai-workflow@ai-workflow\", \"version\": [\"$VERSION\"], \"enabled\": true}"
cs check > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && no_traceback "$C/out" && grep -q '^\[stale\] AGENTS.md: .*installed ai-workflow@ai-workflow is <list>' "$C/out" && ok=0
check "J2 a version that is a list: check says stale and names the type, no traceback" $ok

# S. codex's stderr never reaches the terminal raw
new_case s1; export STUB_LIST=escape
cs plan > "$C/out" 2>&1; rc=$?
cs check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 1 ] && [ $rc2 = 1 ] && ! grep -q "$(printf '\033')" "$C/out" "$C/out2" && ! grep -q '^plan digest:' "$C/out" "$C/out2" \
  && [ "$(wc -l < "$C/out" | tr -d ' ')" = 1 ] && grep -q 'failed: Error: x?\[2K?\[1A / plan digest' "$C/out" && ok=0
check "S1 escape sequences and a forged line in codex stderr are replaced and kept on one line" $ok

# H. CODEX_HOME unset or empty falls back to $HOME/.codex
for how in unset empty; do
  new_case "h-$how"; rmdir "$CH"; mkdir "$HOME/.codex"
  if [ $how = unset ]; then unset CODEX_HOME; else export CODEX_HOME=""; fi
  state "$(all_deps)"
  apply_plan > "$C/out" 2>&1; rc=$?
  ok=1; [ $rc = 0 ] && block_body "$HOME/.codex/AGENTS.md" | cmp -s - "$P/rules/core.md" \
    && [ "$(find "$C" -name AGENTS.md | wc -l | tr -d ' ')" = 1 ] && ok=0
  check "H  CODEX_HOME $how: the block goes to \$HOME/.codex/AGENTS.md and nowhere else" $ok
done

# E. codex itself unavailable or broken
new_case e1; export PATH=/usr/bin:/bin; guard
cs plan > "$C/out" 2>&1; rc=$?
cs check > "$C/out2" 2>&1; rc2=$?
ok=1; [ $rc = 1 ] && [ $rc2 = 1 ] && no_traceback "$C/out" "$C/out2" && grep -q '^codex_setup: the `codex` CLI is not on PATH' "$C/out" \
  && grep -q 'not on PATH.*run the ai-workflow:setup-machine skill' "$C/out2" && [ ! -e "$CH/AGENTS.md" ] && ok=0
check "E1 codex missing from PATH: plan and check exit 1 with a clear message and no traceback" $ok
new_case e2; export STUB_LIST=notjson
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && no_traceback "$C/out" && grep -q '^codex_setup: `codex plugin list --json` did not print JSON' "$C/out" && ok=0
check "E2 a plugin list that is not JSON exits 1 with no traceback" $ok
new_case e3; export STUB_LIST=fail
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && no_traceback "$C/out" && grep -q '^codex_setup: `codex plugin list --json` failed: Error: list failed' "$C/out" && ok=0
check "E3 a failing plugin list exits 1 with its error" $ok
new_case e4; export STUB_MARKETPLACES=odd
cs plan > "$C/out" 2>&1; rc=$?
ok=1; [ $rc = 1 ] && no_traceback "$C/out" && grep -q '^codex_setup: `codex plugin marketplace list --json` printed a shape this script does not know' "$C/out" \
  && ! adds > /dev/null && ok=0
check "E4 a marketplace list of an unknown shape exits 1 instead of guessing" $ok

# T. harness/codex.md names subagents the way spawn_agent accepts. Codex 0.177.4 refuses a task_name with anything but
# lowercase letters, digits and underscores ("agent_name must use only lowercase letters, digits, and underscores").
HF=$SRC/skills/orchestrate/harness/codex.md
fill() { sed -e 's/<NNN>/006/g' -e 's/<stage>/verify/g' -e 's/<ticket>/02/g'; }
names=$( { grep '^| `task_name` |' "$HF" | cut -d'|' -f3 | grep -o '`[^`]*`' | tr -d '`'
           grep -o '`/root/[^`]*`' "$HF" | tr -d '`' | sed 's|^/root/||'; } | fill)
ok=1; [ -n "$names" ] && [ "$(printf '%s\n' "$names" | wc -l | tr -d ' ')" -ge 3 ] \
  && ! printf '%s\n' "$names" | grep -qv '^[a-z0-9_][a-z0-9_]*$' && ok=0
check "T1 every task_name harness/codex.md prescribes or shows uses only a-z, 0-9 and _ ($(printf '%s' "$names" | tr '\n' ' '))" $ok

# A stage's question must reach the orchestrator as its final answer. On Codex 0.177.4 a verify subagent with a wrong start
# ref sent its question with send_message mid-turn instead: wait_agent returned, the parent paraphrased it without the
# options, and the subagent's turn was aborted (006 evidence/C7.md). Both asking blocks must rule send_message out.
block() { awk -v h="### $1" '$0 == h {f = 1; next} f && /^```text$/ {g = 1; next} g && /^```$/ {exit} g' "$HF"; }
# A reversal ("Send it as a `send_message`") must fail too: the block names send_message once, in the ruling-out phrase.
ok=1; for b in "Asking" "Verify asking"; do t=$(block "$b" | tr '\n' ' ' | tr -s ' ')
  printf '%s' "$t" | grep -q 'Put it there, not in a `send_message`: a message ends the orchestrator.s wait' \
    && [ "$(printf '%s' "$t" | grep -o 'send_message' | wc -l | tr -d ' ')" = 1 ] || { ok=1; break; }; ok=0; done
check "T2 the Asking and Verify asking blocks say the question is the final answer, not a send_message" $ok

# A stage checks its marker with "your harness CLI's plugin list" (core.md). On Codex 0.177.4 a stage subagent ran
# `claude plugin list --json` and read the person's real Claude Code list (006 evidence/C4.md). The Headless rule block,
# which every brief carries, must name `codex plugin list --json` for that check.
ok=1; block "Headless rule" | tr '\n' ' ' | grep -q 'marker.*`codex plugin list --json`' && ok=0
check "T3 the Headless rule block, in every brief, names codex plugin list --json for the marker check" $ok

# Codex's workspace-write sandbox keeps every .git read-only: git worktree add and git commit fail with "Operation not
# permitted", and apply_patch on .git/info/exclude is "rejected: writing outside of the project" (006 evidence/C4.md). Dispatch must name the --add-dir launch flag, guard on that error, and no longer
# claim the sandbox lets a subagent write there.
dispatch=$(awk '/^## Dispatch$/ {f = 1; next} f && /^## / {exit} f' "$HF")
# The launch stops when git fails (outside a repo), instead of starting Codex with an empty --add-dir (006 verify, fix round).
LAUNCH='gcd=$(git rev-parse --path-format=absolute --git-common-dir) && codex --add-dir "$gcd"'
ok=1; printf '%s' "$dispatch" | grep -qF -- "$LAUNCH" && ! printf '%s' "$dispatch" | grep -qF -- 'codex --add-dir "$(git rev-parse' \
  && printf '%s' "$dispatch" | grep -q 'Operation not permitted' && printf '%s' "$dispatch" | grep -q 'writing outside of the project' && printf '%s' "$dispatch" | grep -qi 'dispatch nothing' \
  && ! printf '%s' "$dispatch" | grep -q 'where the sandbox lets the subagent write' && ok=0
check "T4 Dispatch names the --add-dir git-common-dir launch, guards on both refusals, and drops the sandbox-write claim" $ok

# A stage's question, relayed after the stage is gone. On Codex 0.177.4 an orchestrator resumed with `codex exec resume`
# spawned a fresh stage from a shortened brief: without the Headless rule and Asking blocks the stage ran
# `ai-workflow plugin list --json` and asked through send_message (006 evidence/C5.md). Another resumed orchestrator sent
# followup_task without calling list_agents. The bullet must say to call list_agents, to resend the brief word for word
# with its Rules and Asking, and which three things change.
bullet=$(grep "^- \*\*A stage's question\.\*\*" "$HF")
ok=1; printf '%s' "$bullet" | grep -qi 'call `list_agents`' && printf '%s' "$bullet" | grep -q 'word for word' \
  && printf '%s' "$bullet" | grep -q 'Rules and Asking' && printf '%s' "$bullet" | grep -q 'Start ref commit becomes the stage branch.s tip' \
  && printf '%s' "$bullet" | grep -q "note's path" && printf '%s' "$bullet" | grep -q 'verbatim' && ok=0
check "T5 the stage's-question bullet says call list_agents, resend the brief word for word with Rules and Asking, and set Start ref to the tip" $ok

# A fresh fix-round stage has the same risk: a resumed orchestrator shortened the fresh brief it sent, and the stage lost
# its Headless rule and Asking blocks (006 evidence/C5.md, run b2). The Fix rounds bullet must say to call list_agents and
# to send the whole fix-round brief word for word, Rules and Asking included.
fixb=$(grep '^- \*\*Fix rounds\.\*\*' "$HF")
ok=1; printf '%s' "$fixb" | grep -qi 'call `list_agents`' && printf '%s' "$fixb" | grep -q 'word for word' \
  && printf '%s' "$fixb" | grep -q 'Rules and Asking' && printf '%s' "$fixb" | grep -q 'marker line' && ok=0
check "T6 the Fix rounds bullet says call list_agents and send the whole fix-round brief word for word with the marker, Rules and Asking" $ok

# The brief a stage gets. On Codex 0.177.4 an orchestrator sent an implement stage its own short brief: no Headless rule
# block, its own Asking text and no commit step, so the stage skipped its marker check and left its edit uncommitted
# (006 evidence/C8.md, run 2). The spawn_agent message row must say the brief is built from briefs.md word for word.
msgrow=$(grep '^| `message` |' "$HF")
ok=1; printf '%s' "$msgrow" | grep -q 'briefs.md' && printf '%s' "$msgrow" | grep -q 'word for word' \
  && printf '%s' "$msgrow" | grep -q 'Headless rule' && printf '%s' "$msgrow" | grep -qi 'never .*shorter' && ok=0
check "T7 the spawn_agent message row says the brief is briefs.md word for word, Headless rule and Asking pasted whole, never shorter" $ok

# On Codex 0.177.4 `codex plugin list --json` gives a local plugin's source.path, the marketplace checkout, and an
# orchestrator ran model_setting.py and codex_setup.py from there instead of the installed copy (006 evidence/C8.md).
listing=$(grep '^- Plugin listing:' "$HF")
ok=1; ! printf '%s' "$listing" | grep -q 'It gives no folder' && printf '%s' "$listing" | grep -q '`source.path`' \
  && printf '%s' "$listing" | grep -q 'never run the plugin.s scripts or read its skills from there, only from `<plugin folder>`' && ok=0
check "T8 the plugin listing line names source.path and says never to run the plugin from it" $ok

# On Codex 0.177.4 the orchestrator named each stage's model only just before that stage's spawn_agent, though the guard
# said "tell the person once" (006 evidence/C8.md, runs 3 and 4). The guard must say: before the first spawn_agent, resolve
# every stage on the route and send one message naming each stage's model and effort.
notice=$(grep '^- Before the first' "$HF")
ok=1; printf '%s' "$notice" | grep -q 'first `spawn_agent`' && printf '%s' "$notice" | grep -q 'every stage on the route' \
  && printf '%s' "$notice" | grep -q 'one message' && printf '%s' "$notice" | grep -qi 'not .*per stage\|not stage by stage' && ok=0
check "T9 the model notice is one message before the first spawn_agent, naming every stage on the route" $ok

# README "On Codex" and Dispatch launch Codex with the same command that stops outside a repo, and both say what a writable
# .git exposes: a stage (or text injected into one) can write .git/hooks or a command-running git config such as
# core.hooksPath or core.fsmonitor, which then runs outside the sandbox on your next git command. Both give the check.
RM=$HERE/../../README.md
oncodex=$(awk '/^## On Codex$/ {f = 1; next} f && /^## / {exit} f' "$RM")
ok=0; for t in "$dispatch" "$oncodex"; do
  printf '%s' "$t" | grep -qF -- "$LAUNCH" && ! printf '%s' "$t" | grep -qF -- 'codex --add-dir "$(git rev-parse' \
    && printf '%s' "$t" | grep -q 'core.hooksPath' && printf '%s' "$t" | grep -q 'core.fsmonitor' && printf '%s' "$t" | grep -q 'outside the sandbox' \
    && printf '%s' "$t" | grep -qF 'git config --local --list' && printf '%s' "$t" | grep -qF 'ls .git/hooks' || ok=1
done
check "T10 README On Codex and Dispatch launch with the stop-on-git-failure command and warn about hooks and command-running config" $ok

rm -rf "$ROOT"
echo "$passes passed, $fails failed"
[ $fails = 0 ]
