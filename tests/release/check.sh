#!/bin/sh
# Self-check for .github/scripts/release-version.sh, the version gate of the release workflow.
# Builds throwaway plugin trees under a temp dir whose path holds spaces and runs the script against each.
# Usage: sh tests/release/check.sh   (KEEP=1 keeps the temp folder)
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
S="$here/.github/scripts/release-version.sh"
SYNC="$here/.github/scripts/sync-core-rules.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/release-check.XXXXXX"); T=$(cd "$T" && pwd -P)
[ "${KEEP:-0}" = 1 ] || trap 'rm -rf "$T"' EXIT
fails=0
ok()  { echo "PASS $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
expect() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (got '$1', want '$2')"; fi; }
# Paths from the repo root: the four plugin manifests plus the root package.json that Pi reads.
MANIFESTS="plugins/ai-workflow/.claude-plugin/plugin.json plugins/ai-workflow/.codex-plugin/plugin.json plugins/ai-workflow/.cursor-plugin/plugin.json plugins/ai-workflow/plugin.json package.json"

# tree <name> <version>: a repo root whose five manifests all carry <version>.
tree() {
  r="$T/$1 root"
  for m in $MANIFESTS; do
    mkdir -p "$(dirname "$r/$m")"
    printf '{\n  "name": "ai-workflow",\n  "version": "%s"\n}\n' "$2" > "$r/$m"
  done
  mkdir -p "$r/plugins/ai-workflow/rules" "$r/plugins/ai-workflow/skills/setup-machine"
  printf '# rules\nline two\n' > "$r/plugins/ai-workflow/rules/core.md"
  sh "$SYNC" "$r" >/dev/null 2>&1
  echo "$r"
}
run() { out=$(sh "$S" "$1" 2>"$T/err"); rc=$?; err=$(cat "$T/err"); }

echo "## 1. all five manifests match"
r=$(tree match 1.2.3); run "$r"
expect "$rc" 0 "matching manifests exit 0"
expect "$out" "v1.2.3" "stdout is exactly the vX.Y.Z tag"
expect "$err" "" "nothing on stderr"
r=$(tree pre 2.0.0-rc.1); run "$r"
expect "$out" "v2.0.0-rc.1" "a pre-release version keeps its suffix"

echo "## 2. one manifest differs"
for m in $MANIFESTS; do
  r=$(tree "differ $(echo "$m" | tr './' '__')" 1.2.3)
  sed 's/1\.2\.3/1.2.4/' "$r/$m" > "$T/x" && mv "$T/x" "$r/$m"
  run "$r"
  expect "$rc" 1 "$m at 1.2.4 fails"
  expect "$out" "" "$m mismatch prints no tag"
  echo "$err" | grep -qF "  $m: 1.2.4" && ok "$m mismatch names the file and version" || bad "stderr for $m: $err"
done

echo "## 3. a missing manifest"
for m in $MANIFESTS; do
  r=$(tree "missing $(echo "$m" | tr './' '__')" 1.2.3); rm "$r/$m"; run "$r"
  expect "$rc" 1 "missing $m fails"
  expect "$out" "" "missing $m prints no tag"
  echo "$err" | grep -qF "missing manifest $m" && ok "missing $m is named" || bad "stderr: $err"
done

echo "## 4. bad manifest content"
r=$(tree noversion 1.2.3); printf '{ "name": "ai-workflow" }\n' > "$r/plugins/ai-workflow/plugin.json"; run "$r"
expect "$rc" 1 "a manifest without a version fails"
echo "$err" | grep -q "plugin.json has no version field" && ok "missing version field is named" || bad "stderr: $err"
r=$(tree broken 1.2.3); printf '{ broken\n' > "$r/plugins/ai-workflow/.codex-plugin/plugin.json"; run "$r"
expect "$rc" 1 "invalid JSON fails"
r=$(tree notsemver '1.2; rm -rf x'); run "$r"
expect "$rc" 1 "a non-X.Y.Z version fails even when all five match"
expect "$out" "" "a non-X.Y.Z version prints no tag"

echo "## 4b. setup-machine's copy of the core rules (read by a skills-only install)"
r=$(tree copyok 1.2.3); C="$r/plugins/ai-workflow/skills/setup-machine/core-rules.md"
expect "$(head -1 "$C" | grep -c 'ai-workflow:core-rules-copy v1.2.3: ')" 1 "the copy's first line names the version"
expect "$(tail -n +2 "$C" | cmp -s - "$r/plugins/ai-workflow/rules/core.md" && echo same)" same "the rest of the copy is rules/core.md byte for byte"
r=$(tree copystale 1.2.3)
for m in $MANIFESTS; do sed 's/1\.2\.3/1.2.4/' "$r/$m" > "$T/x" && mv "$T/x" "$r/$m"; done
run "$r"
expect "$rc" 1 "a copy left at the old version fails after a bump"
echo "$err" | grep -q 'core-rules.md is not rules/core.md at v1.2.4; run: sh .github/scripts/sync-core-rules.sh' && ok "a stale copy names the fix" || bad "stderr: $err"
sh "$SYNC" "$r"; run "$r"
expect "$rc$out" "0v1.2.4" "running sync-core-rules.sh fixes it"
r=$(tree copyedit 1.2.3); printf 'edited\n' >> "$r/plugins/ai-workflow/skills/setup-machine/core-rules.md"; run "$r"
expect "$rc" 1 "an edited copy fails"
r=$(tree rulesedit 1.2.3); printf 'new rule\n' >> "$r/plugins/ai-workflow/rules/core.md"; run "$r"
expect "$rc" 1 "rules/core.md changed without re-syncing the copy fails"
r=$(tree copymissing 1.2.3); rm "$r/plugins/ai-workflow/skills/setup-machine/core-rules.md"; run "$r"
expect "$rc" 1 "a missing copy fails"
echo "$err" | grep -q 'missing plugins/ai-workflow/skills/setup-machine/core-rules.md' && ok "a missing copy is named" || bad "stderr: $err"

echo "## 5. the real repo"
run "$here"
expect "$rc" 0 "this repo's manifests agree"
echo "$out" | LC_ALL=C grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+' && ok "this repo's tag is $out" || bad "tag: $out"
expect "$(cd "$T" && sh "$S" 2>/dev/null)" "$out" "default root is the repo holding the script, whatever the cwd"

# CI_YML=<path> checks another copy of the workflow (used to prove each bypass below fails this check).
# Suites are tests/*/check.sh and tests/*.test.sh, one level deep only; a deeper script is not a suite.
echo "## 6. ci.yml runs every suite, and every suite step gates"
CI=${CI_YML:-$here/.github/workflows/ci.yml}
if [ -f "$CI" ]; then ok "ci.yml exists"; else bad "no workflow at $CI"; fi
GATE="\${{ !cancelled() && steps.checkout.outcome == 'success' }}"
# One line per step: <run>, a tab, <if>. A step without run: or if: has that field empty.
steps=$(awk '
  function flush() { if (inside) printf "%s\t%s\n", run, cond; inside = 0; run = ""; cond = "" }
  /^[[:space:]]*- / && seen { flush(); inside = 1 }
  /^[[:space:]]*steps:[[:space:]]*$/ { seen = 1; next }
  inside {
    line = $0; sub(/^[[:space:]]*(- )?/, "", line)
    if (line ~ /^run:/) { sub(/^run:[[:space:]]*/, "", line); run = line }
    if (line ~ /^if:/)  { sub(/^if:[[:space:]]*/, "", line); cond = line }
  }
  END { flush() }' "$CI" 2>/dev/null)
TAB=$(printf '\t')
# A suite step is exactly "[env -u VAR | env VAR=value ...] <shell> tests/<suite>", gated by $GATE.
ENVP='(env( -u [A-Z_]+| [A-Z_]+=[^ ]*)+ )?'
for p in "$here"/tests/*/check.sh "$here"/tests/*.test.sh; do
  [ -f "$p" ] || continue
  rel=${p#"$here"/}
  sh_=sh; head -1 "$p" | grep -q bash && sh_=bash
  re=$(printf '%s' "$rel" | sed 's/\./\\./g')
  echo "$steps" | grep -Eq "^$ENVP$sh_ $re$TAB" && ok "ci.yml runs $rel with $sh_" \
    || bad "ci.yml has no step whose single-line run: is '$sh_ $rel' (block-style run: | is not accepted)"
done
echo "$steps" | grep 'tests/' > "$T/suite-steps"
while IFS="$TAB" read -r run cond; do
  echo "$run" | grep -Eq "^$ENVP(bash|sh) tests/[A-Za-z0-9_./-]+\.sh$" && ok "step '$run' runs only the suite" \
    || bad "step '$run' must be only '[env ...] bash|sh tests/<suite>'"
  [ "$cond" = "$GATE" ] && ok "step '$run' gates on checkout" || bad "step '$run' has if: '$cond', want '$GATE'"
done < "$T/suite-steps"
echo "$steps" | cut -f1 | grep -Eq '^[|>]' && bad "ci.yml has a block-style run:; suite steps must use single-line run:" || ok "every run: is single-line"
for rel in $(cut -f1 "$T/suite-steps" | grep -oE 'tests/[A-Za-z0-9_./-]+\.sh' | sort -u); do
  [ -f "$here/$rel" ] && ok "$rel in ci.yml exists" || bad "ci.yml runs $rel, which is not on disk"
done
grep -q 'mutations\.sh' "$T/suite-steps" && bad "ci.yml runs autoupdate/mutations.sh (slow, local only)" || ok "ci.yml leaves mutations.sh to local runs"
grep -Eq '^    if:' "$CI" && bad "ci.yml has a job-level if:, which can skip every suite" || ok "the job has no if: of its own"
grep -q 'continue-on-error' "$CI" && bad "ci.yml has continue-on-error, which lets a failing suite pass" || ok "ci.yml has no continue-on-error"
grep -q '^permissions: {}$' "$CI" && ok "ci.yml starts from no permissions" || bad "ci.yml lacks top-level 'permissions: {}'"
extra=$(grep -E '^[[:space:]]+[a-z-]+: (read|write)$|permissions: *(read-all|write-all)' "$CI" | grep -Ev '^[[:space:]]+contents: read$')
expect "$extra" "" "the job gets contents: read and nothing more"
grep -Eq '^[[:space:]]+contents: read$' "$CI" && ok "the job grants contents: read" || bad "ci.yml grants no contents: read"
grep -q 'pull_request_target' "$CI" && bad "ci.yml uses pull_request_target" || ok "ci.yml never uses pull_request_target"
unpinned=$(grep -E '^[[:space:]]*(- )?uses:' "$CI" | grep -Ev 'uses: [^@[:space:]]+@[0-9a-f]{40} # v[0-9]')
expect "$unpinned" "" "every action in ci.yml is pinned to a commit SHA with its version"
expect "$(grep -c 'persist-credentials: false' "$CI")" "$(grep -cE 'uses: actions/checkout@' "$CI")" "every checkout sets persist-credentials: false"

# Only for the real ci.yml (CI_YML unset): each broken copy below must fail section 6.
if [ -z "${CI_YML-}" ]; then
  echo "## 7. section 6 fails on each way to drop or loosen a suite step"
  TIDY='run: bash tests\/tidy\/check.sh$'
  bypass() { # $1 name, $2 text the FAIL line must hold, $3 awk program that breaks a copy of ci.yml
    awk "$3" "$CI" > "$T/ci-$1.yml"
    o=$(CI_YML="$T/ci-$1.yml" sh "$here/tests/release/check.sh" 2>&1); r=$?
    if [ "$r" = 1 ] && echo "$o" | grep '^FAIL' | grep -qF -- "$2"; then ok "$1 fails the check"; else bad "$1 (rc $r): $(echo "$o" | grep '^FAIL')"; fi
  }
  bypass "tidy step removed" "is 'bash tests/tidy/check.sh'" "!/$TIDY/"
  bypass "continue-on-error" "continue-on-error" "/$TIDY/ { print \"        continue-on-error: true\" } { print }"
  bypass "if: false" "has if: 'false'" "{ l[NR] = \$0 } END { for (i = 1; i <= NR; i++) { if (l[i+1] ~ /$TIDY/) sub(/if: .*/, \"if: false\", l[i]); print l[i] } }"
  bypass "run: echo" "must be only" "{ sub(/run: bash tests\/tidy/, \"run: echo bash tests/tidy\"); print }"
  bypass "run: true ||" "must be only" "{ sub(/run: bash tests\/tidy/, \"run: true || bash tests/tidy\"); print }"
  bypass "block-style run" "block-style" "/$TIDY/ { print \"        run: |\"; print \"          bash tests/tidy/check.sh\"; next } { print }"
  bypass "contents: write" "contents: read and nothing more" "{ sub(/contents: read\$/, \"contents: write\"); print }"
  bypass "persist-credentials dropped" "persist-credentials" "!/persist-credentials: false/"
  bypass "pull_request_target" "pull_request_target" "{ sub(/^  pull_request:/, \"  pull_request_target:\"); print }"
  bypass "tag-pinned checkout" "pinned to a commit SHA" "{ sub(/checkout@[0-9a-f]+ # v[0-9.]+/, \"checkout@v4\"); print }"
  bypass "job-level if: false" "job-level if:" "{ print } /^  suites:\$/ { print \"    if: false\" }"
  bypass "mutations.sh step" "mutations.sh" "{ print } END { print \"      - name: m\"; print \"        run: bash tests/autoupdate/mutations.sh\" }"
fi

# The tree is published: no private names (tests/release/private-terms.sha256), home folders or webmail addresses.
if [ -z "${CI_YML-}" ]; then
  echo "## 8. no tracked file names a private term, a home folder or a webmail address"
  P="$here/tests/release/public-tree.py"; H="$here/tests/release/private-terms.sha256"
  o=$(python3 -I "$P" "$here" "$H" 2>&1); r=$?
  expect "$r" 0 "this repo's tracked files are clean"; [ -n "$o" ] && echo "$o"
  expect "$(grep -cE '^[0-9a-f]{64}$' "$H")" "$(grep -cv '^#' "$H")" "every line of private-terms.sha256 is a comment or a sha256 digest"
  # A throwaway repo with its own term list proves each kind of hit fails, without naming a real term.
  F="$T/public tree"; mkdir -p "$F"; (cd "$F" && git init -q)
  printf '%s\n' "$(printf %s zzplanted | python3 -I -c 'import hashlib,sys;print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')" \
    "$(printf %s zz-pair | python3 -I -c 'import hashlib,sys;print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')" \
    "$(printf %s cafe | python3 -I -c 'import hashlib,sys;print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest())')" > "$T/fake.sha256"
  U=Us; U="${U}ers"
  planted() { # $1 name, $2 file text, $3 kind the hit must name ("" = must pass)
    printf '%s\n' "$2" > "$F/f.txt"; (cd "$F" && git add f.txt)
    o=$(python3 -I "$P" "$F" "$T/fake.sha256" 2>&1); r=$?
    if [ -z "$3" ]; then expect "$r" 0 "$1 passes"
    elif [ "$r" = 1 ] && echo "$o" | grep -q "^f.txt:1: $3 "; then ok "$1 fails"; else bad "$1 (rc $r): $o"; fi
  }
  planted "a planted term, any case, inside an identifier" "export ZZPLANTED_DIR=x" private-term
  planted "a planted term in camelCase" "ZzplantedLock" private-term
  planted "a planted term with digits attached" "zzplanted1x" private-term
  planted "a planted term as a mail host" "x@zzplanted.co.th" private-term
  planted "a planted hyphen-joined term" "see ~/zz-pair/notes" private-term
  planted "a hyphen-joined term inside a longer run" "see my-zz-pair-notes" private-term
  planted "a hyphen-joined term with underscores, upper case" "ZZ_PAIR_DIR=x" private-term
  planted "a hyphen-joined term with a suffix" "zz-pair-v2" private-term
  planted "a hyphen-joined term with a dot" "zz.pair.halves" private-term
  planted "a term only as part of a longer word" "zzplantedx and pair-zz and zz pair" ""
  # "cafe" is a planted term made only of hex letters: inside a hex id it is not a term, on its own it still is.
  planted "a hex-letter term between digits in a 7-char SHA" "folder in 1cafe23" ""
  planted "a hex-letter term in a 40-char SHA" "commit 0123cafe456789abcdef0123456789abcdef01" ""
  planted "a hex-letter term in a UUID's long groups" "id 1cafe2d4-5e6f-4a7b-8c9d-0e1f2cafe345" ""
  planted "a hex-letter term in an upper-case UUID's long groups" "id 1CAFE2D4-5E6F-4A7B-8C9D-0E1F2CAFE345" ""
  planted "a SHA between the halves of a hyphen-joined term" "zz-1cafe23-pair" ""
  planted "a hex-letter term on its own" "see the cafe" private-term
  planted "a hex-letter term glued to digits, under 7 chars" "1cafe2" private-term
  planted "a hex-letter term in a hex-letter word with no digit" "CafeBead" private-term
  planted "a hex-letter term glued to a year" "cafe2025" private-term
  planted "a year glued to a hex-letter term" "2025cafe" private-term
  planted "a hex-letter term in a mixed-case hex run" "CafeBeef1a2" private-term
  planted "an upper-case SHA" "commit 0123CAFE456789ABCDEF0123456789ABCDEF01" ""
  planted "a home folder path" "/$U/someone/project" home-path
  planted "a home folder in a scratch path" "/tmp/x/-$U-someone-project/" home-path
  planted "a Windows home folder" "C:\\$U\\someone\\x" home-path
  planted "a linux home folder" "/ho""me/someone/project" home-path
  planted "a linux home folder, no slash" "cd /ho""me/Someone" home-path
  planted "the fake home paths" "/$U/example/project and /ho""me/example/x" ""
  planted "a webmail address" "someone@gm""ail.com" webmail
  planted "a proton address" "someone@pro""ton.me" webmail
  planted "a googlemail address" "Someone@Google""Mail.com" webmail
  planted "a fixture address" "t@example.invalid" ""
  printf '\377\376' > "$F/f.txt"; printf 'see zzplanted\n' | python3 -I -c 'import sys;sys.stdout.buffer.write(sys.stdin.read().encode("utf-16-le"))' >> "$F/f.txt"
  (cd "$F" && git add f.txt); o=$(python3 -I "$P" "$F" "$T/fake.sha256" 2>&1); r=$?
  { [ "$r" = 1 ] && echo "$o" | grep -q '^f.txt:1: private-term zzplanted$'; } && ok "a UTF-16 file is scanned" || bad "UTF-16 (rc $r): $o"
  printf 'zzplanted\0\n' > "$F/b.bin"; (cd "$F" && git add b.bin); planted "a binary file" "clean" ""
  mkdir -p "$F/my-zz-pair-notes"; : > "$F/my-zz-pair-notes/a.txt"; (cd "$F" && git add my-zz-pair-notes/a.txt)
  o=$(python3 -I "$P" "$F" "$T/fake.sha256" 2>&1); r=$?
  { [ "$r" = 1 ] && echo "$o" | grep -q '^my-zz-pair-notes/a.txt:path: private-term zz-pair$'; } && ok "a term in a tracked path fails" || bad "path (rc $r): $o"
  mkdir -p "$T/not a repo"; o=$(python3 -I "$P" "$T/not a repo" "$T/fake.sha256" 2>&1); r=$?
  { [ "$r" = 2 ] && echo "$o" | grep -q '^public-tree: .* is not a git work tree'; } && ok "outside a git repo it says so (exit 2)" || bad "no repo (rc $r): $o"
fi

echo; [ $fails = 0 ] && echo "release check: ALL PASS" || echo "release check: $fails FAILED"
exit $(( fails > 0 ))
