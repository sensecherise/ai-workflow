#!/bin/sh
# End-to-end check of setup-project on throwaway repos under a fresh mktemp -d folder.
# Usage: sh tests/setup-project.test.sh   (KEEP=1 keeps the temp folder)
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd -P)
S="$here/plugins/ai-workflow/skills/setup-project/setup_project.py"
T=$(mktemp -d "${TMPDIR:-/tmp}/setup-project-test.XXXXXX")
T=$(cd "$T" && pwd -P)
[ "${KEEP:-0}" = 1 ] || trap 'rm -rf "$T"' EXIT
fails=0
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
g() { git -c core.hooksPath=/dev/null -c commit.gpgsign=false -c init.defaultBranch=main "$@"; }
ok() { echo "PASS $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
expect() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (got '$1', want '$2')"; fi; }

answers() {  # dir layout contexts_json create_develop base git_init
  python3 -I - "$@" <<'PY'
import json, sys
d, layout, ctx, dev, base, gi = sys.argv[1:7]
json.dump({"layout": layout, "stack": "TypeScript, Node 22, Postgres 16",
           "verify": ["pnpm test", "pnpm typecheck"], "base_branch": base,
           "create_develop": dev == "1", "ui_widths": [1280, 1440, 1920],
           "verify_skill": None, "contexts": json.loads(ctx), "git_init": gi == "1"},
          open(f"{d}.answers.json", "w"))
PY
}

run_setup() {  # dir -> runs plan, apply, then a second plan; prints all three
  dir=$1
  echo "\$ setup_project.py plan  ($dir)"
  out=$(cd "$dir" && python3 -I "$S" plan --answers "$dir.answers.json"); rc=$?
  echo "$out"
  [ $rc = 0 ] || { bad "plan exit $rc in $dir"; return; }
  digest=$(echo "$out" | sed -n 's/^digest: //p')
  echo "\$ setup_project.py apply --plan $digest"
  (cd "$dir" && python3 -I "$S" apply --answers "$dir.answers.json" --plan "$digest") || bad "apply in $dir"
}

second_run() {  # dir -> second plan must report nothing to change, tree must stay clean
  dir=$1
  g -C "$dir" add -A && g -C "$dir" commit -qm "setup-project run 1"
  (cd "$dir" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; a=json.load(sys.stdin)["previous_answers"]; assert a, "no previous_answers"; json.dump(a, open(sys.argv[1], "w"))' "$dir.answers.json" \
    && ok "second run answers rebuilt from detect previous_answers ($dir)" || bad "previous_answers missing ($dir)"
  echo "\$ second run: setup_project.py plan  ($dir)"
  out=$(cd "$dir" && python3 -I "$S" plan --answers "$dir.answers.json")
  echo "$out"
  echo "$out" | grep -q '^nothing to change$' && ok "second run: nothing to change ($dir)" || bad "second run changed something ($dir)"
  digest=$(echo "$out" | sed -n 's/^digest: //p')
  (cd "$dir" && python3 -I "$S" apply --answers "$dir.answers.json" --plan "$digest") >/dev/null
  expect "$(g -C "$dir" status --porcelain)" "" "second apply leaves git status empty ($dir)"
}

echo "## 1. single repo"
R=$T/single; mkdir -p "$R"; g -C "$R" init -q
printf '# my-app\n\nOur own notes above.\n' > "$R/CLAUDE.md"; echo '{"name":"my-app"}' > "$R/package.json"
g -C "$R" add -A; g -C "$R" commit -qm init
(cd "$R" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print("detect:", d["layout_detected"], d["contexts_detected"], d["block"])'
answers "$R" single '[]' 1 develop 0
run_setup "$R"
head -3 "$R/CLAUDE.md" | diff - "$(printf '# my-app\n\nOur own notes above.\n' > "$T/head"; echo "$T/head")" >/dev/null && ok "text above the block kept" || bad "text above the block changed"
grep -q '^<!-- ai-workflow:project begin -->$' "$R/CLAUDE.md" && ok "CLAUDE.md block written" || bad "no block"
[ -f "$R/docs/work/INDEX.md" ] && ok "docs/work/INDEX.md created" || bad "no INDEX"
[ ! -e "$R/GLOSSARY-MAP.md" ] && ok "no GLOSSARY-MAP in a single repo" || bad "GLOSSARY-MAP in single repo"
expect "$(g -C "$R" branch --list develop | tr -d ' *')" develop "develop created locally"
echo "Our own notes below." >> "$R/CLAUDE.md"
second_run "$R"
tail -1 "$R/CLAUDE.md" | grep -q '^Our own notes below.$' && ok "text below the block kept" || bad "text below changed"
echo "\$ find single -type f (no .git)"; (cd "$R" && find . -path ./.git -prune -o -type f -print | sort)

echo; echo "## 2. monorepo"
R=$T/mono; mkdir -p "$R/packages/api/src" "$R/packages/web/src"; g -C "$R" init -q
printf "packages:\n  - 'packages/*'\n" > "$R/pnpm-workspace.yaml"; echo x > "$R/packages/api/src/a.ts"; echo x > "$R/packages/web/src/w.ts"
for d in api web; do echo '{}' > "$R/packages/$d/package.json"; done
g -C "$R" add -A; g -C "$R" commit -qm init
(cd "$R" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print("detect:", d["layout_detected"], d["contexts_detected"])'
answers "$R" monorepo '[{"name":"api","path":"packages/api","scope":"REST API"},{"name":"web","path":"packages/web","scope":"Next.js front end"}]' 0 main 0
run_setup "$R"
grep -c '^- \[.*\](\./packages/.*/GLOSSARY.md): ' "$R/GLOSSARY-MAP.md" | grep -q '^2$' && ok "GLOSSARY-MAP has a line per package" || bad "GLOSSARY-MAP lines"
grep -q 'packages/web/`' "$R/CLAUDE.md" && ok "block lists packages" || bad "block packages"
second_run "$R"
echo "\$ cat mono/GLOSSARY-MAP.md"; cat "$R/GLOSSARY-MAP.md"

echo; echo "## 3. multi-repo workspace"
R=$T/workspace; mkdir -p "$R"
for r in portal-backend um-frontend; do mkdir "$R/$r"; g -C "$R/$r" init -q; echo x > "$R/$r/f"; g -C "$R/$r" add -A; g -C "$R/$r" commit -qm init; done
echo 'NOT_A_REAL_VALUE=1' > "$R/.env"
(cd "$R" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print("detect:", d["layout_detected"], d["contexts_detected"], "is_repo:", d["git"]["is_repo"])'
answers "$R" workspace '[{"name":"portal-backend","path":"portal-backend","scope":"portal API"},{"name":"um-frontend","path":"um-frontend","scope":"user management UI"}]' 0 main 1
run_setup "$R"
[ -d "$R/.git" ] && ok "workspace folder is now a git repo" || bad "no git init"
mkdir -p "$R/docs/sub" "$R/contracts"; for f in .env.local docs/.env docs/sub/.env.production contracts/.env key.pem .env.example; do echo 'PLACEHOLDER' > "$R/$f"; done
echo "\$ git check-ignore -v (must be ignored)"
for p in portal-backend um-frontend .env .env.local docs/.env docs/sub/.env.production contracts/.env key.pem; do
  if line=$(g -C "$R" check-ignore -v "$p"); then echo "  $line"; ok "ignored: $p"; else bad "not ignored: $p"; fi
done
echo "\$ git check-ignore (must be tracked)"
for p in .gitignore CLAUDE.md GLOSSARY-MAP.md docs/work/INDEX.md contracts/README.md .env.example; do
  if g -C "$R" check-ignore -q "$p"; then bad "ignored but should be tracked: $p"; else ok "tracked: $p"; fi
done
echo "\$ git status --porcelain --ignored"; g -C "$R" status --porcelain --ignored
rm "$R/.env.example"
(cd "$R" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print("detect after git init:", d["layout_detected"])'
second_run "$R"

echo; echo "## 3b. repo with two submodules is not a workspace"
R=$T/withsubs; mkdir -p "$R"; g -C "$R" init -q; echo x > "$R/README.md"; g -C "$R" add -A; g -C "$R" commit -qm init
for m in lib-a lib-b; do mkdir "$T/$m"; g -C "$T/$m" init -q; echo x > "$T/$m/f"; g -C "$T/$m" add -A; g -C "$T/$m" commit -qm init
  g -C "$R" -c protocol.file.allow=always submodule add -q "$T/$m" "$m"; done
g -C "$R" commit -qm subs
expect "$( (cd "$R" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["layout_detected"])')" single "submodules do not make a workspace"

echo; echo "## 4. refusals"
R=$T/refuse; mkdir -p "$R"; g -C "$R" init -q; echo x > "$T/elsewhere.md"; ln -s "$T/elsewhere.md" "$R/CLAUDE.md"
answers "$R" single '[]' 0 main 0
out=$(cd "$R" && python3 -I "$S" plan --answers "$R.answers.json" 2>&1); rc=$?
echo "$out" | tail -3; expect "$rc" 2 "symlinked CLAUDE.md refused"
expect "$(cat "$T/elsewhere.md")" x "symlink target untouched"
rm "$R/CLAUDE.md"
python3 -I -c 'import json,sys; p=sys.argv[1]; a=json.load(open(p)); a["stack"]="x --> y"; json.dump(a,open(p,"w"))' "$R.answers.json"
(cd "$R" && python3 -I "$S" plan --answers "$R.answers.json") >/dev/null 2>&1; expect "$?" 2 "answer containing --> refused"
answers "$R" monorepo '[{"name":"x","path":"../escape","scope":"s"}]' 0 main 0
(cd "$R" && python3 -I "$S" plan --answers "$R.answers.json") >/dev/null 2>&1; expect "$?" 2 "context path with .. refused"
answers "$R" single '[]' 0 main 0
(cd "$R" && python3 -I "$S" apply --answers "$R.answers.json" --plan 0000) >/dev/null 2>&1; expect "$?" 3 "stale digest refused"
printf '<!-- ai-workflow:project begin -->\n<!-- ai-workflow:project begin -->\n' > "$R/CLAUDE.md"
(cd "$R" && python3 -I "$S" plan --answers "$R.answers.json") >/dev/null 2>&1; expect "$?" 2 "duplicate markers refused"
mkdir -p "$T/fakehome/.claude"
for root in "$T/fakehome" "$T/fakehome/.claude"; do
  r=$(env -u CLAUDE_CONFIG_DIR HOME="$T/fakehome" python3 -I "$S" detect --root "$root" | python3 -I -c 'import json,sys; print(len(json.load(sys.stdin)["refuse"]))')
  [ "$r" -gt 0 ] && ok "root refused: ${root#$T/}" || bad "root not refused: ${root#$T/}"
done

echo; echo "## 5. verify round 2 findings"
detf() {  # dir python-expression-over-d
  (cd "$1" && python3 -I "$S" detect 2>&1) | python3 -I -c "import json,sys
try: d=json.load(sys.stdin)
except Exception: print('NOT-JSON'); sys.exit()
print($2)"
}
plan_rc() { (cd "$1" && python3 -I "$S" plan --answers "$1.answers.json" >"$1.plan.out" 2>&1); echo $?; }
man() { f=$1; shift; for d in "$@"; do mkdir -p "$d"; echo "${MANIFEST_BODY:-{\}}" > "$d/$f"; done; }
mkrepo() { mkdir -p "$1"; g -C "$1" init -q; echo x > "$1/f"; g -C "$1" add -A; g -C "$1" commit -qm init; }

echo "# F1 a repo with its own files and two nested clones is single, and workspace is refused"
R=$T/f1; mkrepo "$R"; mkdir -p "$R/src"; echo 'print(1)' > "$R/src/a.py"; g -C "$R" add -A; g -C "$R" commit -qm src
mkrepo "$R/clone-a"; mkrepo "$R/clone-b"
expect "$(detf "$R" 'd.get("layout_detected")')" single "F1 detect: repo with own tracked files is single"
answers "$R" single '[]' 0 main 0
expect "$(plan_rc "$R")" 0 "F1 plan as single succeeds"
grep -q 'clone-a' "$R.plan.out" && ok "F1 plan names the nested repos it ignored" || bad "F1 plan has no note on nested repos"
answers "$R" workspace '[{"name":"clone-a","path":"clone-a","scope":"a"},{"name":"clone-b","path":"clone-b","scope":"b"}]' 0 main 0
expect "$(plan_rc "$R")" 2 "F1 workspace layout refused on a repo with its own tracked files"

echo "# F2 monorepo patterns"
mono_ctx() { detf "$1" '" ".join(c["path"] for c in d.get("contexts_detected", []))'; }
R=$T/f2go; mkdir -p "$R/svc/api" "$R/svc/worker"; g -C "$R" init -q; printf 'go 1.22\n\nuse (\n\t./svc/api\n\t./svc/worker\n)\n' > "$R/go.work"
MANIFEST_BODY="module x" man go.mod "$R/svc/api" "$R/svc/worker"
expect "$(mono_ctx "$R")" "svc/api svc/worker" "F2 go.work use block"
R=$T/f2go1; mkdir -p "$R/svc"; g -C "$R" init -q; printf 'go 1.22\nuse ./svc\n' > "$R/go.work"
MANIFEST_BODY="module x" man go.mod "$R/svc"
expect "$(mono_ctx "$R")" "svc" "F2 go.work single use"
R=$T/f2cargo; mkdir -p "$R/crates/a" "$R/crates/b"; g -C "$R" init -q; printf '[workspace]\nmembers = [\n  "crates/*",\n]\n' > "$R/Cargo.toml"
MANIFEST_BODY="[package]" man Cargo.toml "$R/crates/a" "$R/crates/b"
expect "$(mono_ctx "$R")" "crates/a crates/b" "F2 Cargo members"
R=$T/f2lerna; mkdir -p "$R/modules/x" "$R/modules/y"; g -C "$R" init -q; echo '{"packages":["modules/*"]}' > "$R/lerna.json"
man package.json "$R/modules/x" "$R/modules/y"
expect "$(mono_ctx "$R")" "modules/x modules/y" "F2 lerna packages"
R=$T/f2inline; mkdir -p "$R/libs/p" "$R/libs/q"; g -C "$R" init -q; echo "packages: ['libs/*']" > "$R/pnpm-workspace.yaml"
man package.json "$R/libs/p" "$R/libs/q"
expect "$(mono_ctx "$R")" "libs/p libs/q" "F2 pnpm inline list"
R=$T/f2dot; mkdir -p "$R/modules/m"; g -C "$R" init -q; echo '{"workspaces":["./modules/*"]}' > "$R/package.json"
man package.json "$R/modules/m"
expect "$(mono_ctx "$R")" "modules/m" "F2 ./-prefixed glob"
R=$T/f2nested; mkdir -p "$R/apps/shop/web" "$R/apps/admin/web" "$R/apps/admin/api"; g -C "$R" init -q; echo '{"workspaces":["apps/*/web"]}' > "$R/package.json"
man package.json "$R/apps/shop/web" "$R/apps/admin/web"
expect "$(mono_ctx "$R")" "apps/admin/web apps/shop/web" "F2 nested apps/*/web"
R=$T/f2excl; mkdir -p "$R/packages/a" "$R/packages/skip"; g -C "$R" init -q; printf "packages:\n  - 'packages/*'\n  - '!packages/skip'\n" > "$R/pnpm-workspace.yaml"
man package.json "$R/packages/a" "$R/packages/skip"
expect "$(mono_ctx "$R")" "packages/a" "F2 ! exclude"
R=$T/f2deep; mkdir -p "$R/pkgs/x" "$R/pkgs/group/y" "$R/pkgs/group/y/src"; g -C "$R" init -q; echo '{}' > "$R/pkgs/x/package.json"; echo '{}' > "$R/pkgs/group/y/package.json"; echo '{"workspaces":["pkgs/**"]}' > "$R/package.json"
expect "$(mono_ctx "$R")" "pkgs/group/y pkgs/x" "F2 ** finds nested packages"
R=$T/f2empty; mkrepo "$R"; echo 'shamefully-hoist: true' > "$R/pnpm-workspace.yaml"
answers "$R" monorepo '[]' 0 main 0
expect "$(plan_rc "$R")" 0 "F2 monorepo with no packages found still plans"
grep -q 'no packages' "$R.plan.out" && ok "F2 plan says the map is seeded empty" || bad "F2 plan has no empty-map note"
R=$T/f2orphan; mkdir -p "$R"; mkrepo "$R/a"; mkrepo "$R/b"; g -C "$R" init -q; echo '# ws' > "$R/CLAUDE.md"
g -C "$R" add CLAUDE.md a b 2>/dev/null; g -C "$R" commit -qm ws
expect "$(detf "$R" 'd.get("layout_detected")')" workspace "F2b orphan gitlinks without .gitmodules are a workspace"

echo "# F3 a sub-repo named docs collides with the workspace's own docs/"
R=$T/f3; mkdir -p "$R"; mkrepo "$R/docs"; mkrepo "$R/api"
expect "$(detf "$R" 'len(d.get("refuse", []))>0')" True "F3 detect refuses a sub-repo named docs"
answers "$R" workspace '[{"name":"docs","path":"docs","scope":"d"},{"name":"api","path":"api","scope":"a"}]' 0 main 1
expect "$(plan_rc "$R")" 2 "F3 plan refuses the clash"

echo "# F4 the workspace .gitignore keeps .claude/ and AGENTS.md"
R=$T/f4; mkdir -p "$R"; mkrepo "$R/a"; mkrepo "$R/b"
answers "$R" workspace '[{"name":"a","path":"a","scope":"a"},{"name":"b","path":"b","scope":"b"}]' 0 main 1
run_setup "$R" >/dev/null
mkdir -p "$R/.claude/skills/verify-app"; echo x > "$R/.claude/skills/verify-app/SKILL.md"; echo x > "$R/AGENTS.md"; echo '{}' > "$R/.claude/settings.local.json"
for p in .claude/skills/verify-app/SKILL.md AGENTS.md; do g -C "$R" check-ignore -q "$p" && bad "F4 ignored: $p" || ok "F4 tracked: $p"; done
g -C "$R" check-ignore -q .claude/settings.local.json && ok "F4 ignored: .claude/settings.local.json" || bad "F4 not ignored: .claude/settings.local.json"

echo "# F5 --root inside a .git dir is refused"
R=$T/f5; mkrepo "$R"
expect "$(python3 -I "$S" detect --root "$R/.git" | python3 -I -c 'import json,sys; print(len(json.load(sys.stdin)["refuse"])>0)')" True "F5 detect refuses --root .git"
answers "$R/.git" workspace '[{"name":"hooks","path":"hooks","scope":"h"},{"name":"info","path":"info","scope":"i"}]' 0 main 1; mv "$R/.git.answers.json" "$T/f5.answers.json"
(python3 -I "$S" plan --root "$R/.git" --answers "$T/f5.answers.json" >/dev/null 2>&1); expect "$?" 2 "F5 plan refuses --root .git (workspace answers)"
d5=$(python3 -I "$S" plan --root "$R/.git" --answers "$T/f5.answers.json" 2>/dev/null | sed -n 's/^digest: //p')
[ -n "$d5" ] && python3 -I "$S" apply --root "$R/.git" --answers "$T/f5.answers.json" --plan "$d5" >/dev/null 2>&1
[ ! -e "$R/.git/CLAUDE.md" ] && ok "F5 nothing written in .git" || bad "F5 wrote into .git"

echo "# F6 detect says when Matt's setup will not ask the multi-context question"
expect "$(detf "$T/f2go" 'd.get("matt_offers_multi_context")')" False "F6 go.work: Matt does not offer multi-context"
expect "$(detf "$T/f2inline" 'd.get("matt_offers_multi_context")')" True "F6 pnpm: Matt offers multi-context"
# 0.12.4 (ADR 0010): Matt's setup is user-only, so step 6 writes the tracker and the Agent skills section from
# ai-workflow's own templates and no longer runs it. The two templates must exist, and SKILL.md must name them.
SK="$here/plugins/ai-workflow/skills/setup-project/SKILL.md"
{ grep -q 'templates/issue-tracker-docs-work.md' "$SK" && grep -q 'templates/agent-skills-section.md' "$SK" \
  && [ -s "$here/plugins/ai-workflow/skills/setup-project/templates/agent-skills-section.md" ] \
  && grep -qx '## Agent skills' "$here/plugins/ai-workflow/skills/setup-project/templates/agent-skills-section.md"; } \
  && ok "F6 step 6 writes the tracker and Agent skills section from ai-workflow templates" || bad "F6 step 6 does not name both templates"
! grep -q 'setup-matt-pocock-skills' "$SK" && ok "F6 SKILL.md no longer runs Matt's setup" || bad "F6 SKILL.md still runs Matt's setup"

echo "# F7 markers inside a fenced code block are not the live block"
R=$T/f7; mkrepo "$R"
printf '# app\n\n```md\n<!-- ai-workflow:project begin -->\nMY HAND-WRITTEN EXAMPLE\n<!-- ai-workflow:project end -->\n```\n' > "$R/CLAUDE.md"; g -C "$R" add -A; g -C "$R" commit -qm c
answers "$R" single '[]' 0 main 0
run_setup "$R" >/dev/null
grep -q 'MY HAND-WRITTEN EXAMPLE' "$R/CLAUDE.md" && ok "F7 fenced example kept" || bad "F7 fenced example replaced"
expect "$(grep -c '^<!-- ai-workflow:project begin -->$' "$R/CLAUDE.md")" 2 "F7 real block appended after the fence"

echo "# F8 errors are setup-project: messages, never tracebacks or URLs"
R=$T/f8; mkrepo "$R"; g -C "$R" remote add origin 'https://u:NOTATOKEN@[x/r'
out=$(cd "$R" && python3 -I "$S" detect 2>&1)
echo "$out" | grep -q Traceback && bad "F8 traceback on a malformed remote" || ok "F8 no traceback on a malformed remote"
echo "$out" | grep -q NOTATOKEN && bad "F8 remote URL printed" || ok "F8 remote URL not printed"
R=$T/f8b; mkrepo "$R"; echo x > "$R/CLAUDE.md"; chmod 000 "$R/CLAUDE.md"
answers "$R" single '[]' 0 main 0
rc=$(plan_rc "$R"); chmod 644 "$R/CLAUDE.md"
grep -q Traceback "$R.plan.out" && bad "F8 traceback on unreadable CLAUDE.md" || ok "F8 no traceback on unreadable CLAUDE.md"
grep -q '^setup-project: ' "$R.plan.out" && [ "$rc" != 0 ] && ok "F8 setup-project: error, exit $rc" || bad "F8 no setup-project: error (exit $rc)"

echo "# F9 a fresh workspace with develop is a true no-op on the second run"
R=$T/f9; mkdir -p "$R"; mkrepo "$R/a"; mkrepo "$R/b"
answers "$R" workspace '[{"name":"a","path":"a","scope":"a"},{"name":"b","path":"b","scope":"b"}]' 1 develop 1
run_setup "$R"
expect "$(g -C "$R" branch --list develop | tr -d ' *')" develop "F9 develop created by the first apply"
second_run "$R"

echo "# F10 GLOSSARY-MAP escapes names and paths and matches whole entries"
R=$T/f10; mkrepo "$R"; mkdir -p "$R/a" "$R/data" "$R/x#y"; echo '{"workspaces":["a","data","x#y"]}' > "$R/package.json"
man package.json "$R/a" "$R/data" "$R/x#y"
printf '# Glossary Map\n\n## Contexts\n\n- [data](./data/GLOSSARY.md): d\n' > "$R/GLOSSARY-MAP.md"; g -C "$R" add -A; g -C "$R" commit -qm m
answers "$R" monorepo '[{"name":"a","path":"a","scope":"a"},{"name":"data","path":"data","scope":"d"}]' 0 main 0
plan_rc "$R" >/dev/null
grep -q 'no line for a;' "$R.plan.out" && ok "F10 missing line for a reported despite data/GLOSSARY.md" || bad "F10 substring match hid the missing a line"
R=$T/f10b; mkrepo "$R"; mkdir -p "$R/x#y" "$R/z"; echo '{"workspaces":["x#y","z"]}' > "$R/package.json"; g -C "$R" add -A; g -C "$R" commit -qm m
man package.json "$R/x#y" "$R/z"; g -C "$R" add -A; g -C "$R" commit -qm man
answers "$R" monorepo '[{"name":"A\\","path":"x#y","scope":"s"},{"name":"z","path":"z","scope":"s"}]' 0 main 0
run_setup "$R" >/dev/null
grep -qF '[A\\](./x%23y/GLOSSARY.md)' "$R/GLOSSARY-MAP.md" && ok "F10 name and path escaped" || { bad "F10 not escaped"; grep '^- ' "$R/GLOSSARY-MAP.md"; }

echo; echo "## 6. re-verify findings (fix round 3)"
ws_answers() { answers "$1" workspace "$(detf "$1" 'json.dumps([dict(c, scope="s") for c in d.get("contexts_detected", [])])')" "${2:-0}" "${3:-main}" 1; }
plan_apply() {  # dir -> plan then apply; prints both outputs
  o=$(cd "$1" && python3 -I "$S" plan --answers "$1.answers.json" 2>&1); r=$?; echo "$o" > "$1.plan.out"
  [ $r = 0 ] || return $r
  (cd "$1" && python3 -I "$S" apply --answers "$1.answers.json" --plan "$(echo "$o" | sed -n 's/^digest: //p')" >"$1.apply.out" 2>&1)
}

echo "# R1 an established workspace repo with .env.example and a user !/Makefile line re-runs as a no-op"
R=$T/r1; mkdir -p "$R"; mkrepo "$R/a"; mkrepo "$R/b"; ws_answers "$R"; plan_apply "$R"
echo 'EXAMPLE=placeholder' > "$R/.env.example"; printf '!/Makefile\n' >> "$R/.gitignore"; echo 'all:' > "$R/Makefile"
g -C "$R" add -A; g -C "$R" commit -qm "workspace with its own whitelisted files"
expect "$(detf "$R" 'd.get("layout_detected")')" workspace "R1 detect still says workspace"
expect "$(plan_rc "$R")" 0 "R1 run 2 plans without refusing"
grep -q '^nothing to change$' "$R.plan.out" && ok "R1 run 2: nothing to change" || { bad "R1 run 2 changed something"; grep '^\[' "$R.plan.out"; }

echo "# R2 a new repo with untracked code and two clones is not a workspace; a broken index stops"
R=$T/r2; mkdir -p "$R/src"; g -C "$R" init -q; echo 'print(1)' > "$R/main.py"; echo x > "$R/src/app.py"; mkrepo "$R/c1"; mkrepo "$R/c2"
expect "$(detf "$R" 'd.get("layout_detected")')" single "R2 untracked user code counts as own files"
R=$T/r2b; mkdir -p "$R"; mkrepo "$R/c1"; mkrepo "$R/c2"; g -C "$R" init -q; echo '# ws' > "$R/CLAUDE.md"; g -C "$R" add CLAUDE.md; echo garbage > "$R/.git/index"
out=$(cd "$R" && python3 -I "$S" detect 2>&1); rc=$?
[ $rc != 0 ] && echo "$out" | grep -q '^setup-project: ' && ok "R2 failed git ls-files stops with a setup-project: error (exit $rc)" || bad "R2 failed ls-files read as tracks nothing (exit $rc)"
R=$T/r2c; mkdir -p "$R"; mkrepo "$R/c1"; mkrepo "$R/c2"; echo x > "$R/notes.txt"; ws_answers "$R"; plan_rc "$R" >/dev/null
grep -q 'notes.txt' "$R.plan.out" && ok "R2 plan for a plain folder names the top-level items the whitelist will ignore" || bad "R2 plan silent on ignored items"

echo "# R3 an unclosed fence is refused, so every run is a no-op"
R=$T/r3; mkrepo "$R"; printf '# app\n\n```sh\nmake run\n' > "$R/CLAUDE.md"; g -C "$R" add -A; g -C "$R" commit -qm c
answers "$R" single '[]' 0 main 0
for n in 1 2 3; do plan_apply "$R"; done
expect "$(grep -c '^<!-- ai-workflow:project begin -->$' "$R/CLAUDE.md")" 0 "R3 no block appended after 3 runs"
grep -q 'never closes' "$R.plan.out" && ok "R3 plan names the unclosed fence" || bad "R3 no unclosed-fence message"

echo "# R4 the name clash check ignores case"
R=$T/r4; mkdir -p "$R"; mkrepo "$R/Docs"; mkrepo "$R/api"
expect "$(detf "$R" 'len(d.get("refuse", []))>0')" True "R4 detect refuses a sub-repo named Docs"

echo "# R5 a failed initial commit stops with an error, and the next run plans it again"
R=$T/r5; mkdir -p "$R"; mkrepo "$R/a"; mkrepo "$R/b"; ws_answers "$R" 1 develop
(export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=true GIT_CONFIG_KEY_1=gpg.program GIT_CONFIG_VALUE_1=/nonexistent-gpg; plan_apply "$R"); rc=$?
[ $rc != 0 ] && grep -q '^setup-project: ' "$R.apply.out" && ok "R5 failed commit: setup-project: error, exit $rc" || bad "R5 failed commit not reported (exit $rc)"
plan_rc "$R" >/dev/null
grep -q '^\[create\] develop' "$R.plan.out" && ok "R5 run 2 plans develop again" || { bad "R5 run 2 does not plan develop"; grep '^\[\|^nothing' "$R.plan.out"; }
plan_apply "$R"; expect "$(g -C "$R" branch --list develop | tr -d ' *')" develop "R5 develop exists after run 2"
plan_rc "$R" >/dev/null; grep -q '^nothing to change$' "$R.plan.out" && ok "R5 run 3: nothing to change" || bad "R5 run 3 changed something"

echo "# R6 plan accepts every package path detect returns"
R=$T/r6; mkrepo "$R"; printf "packages:\n  - 'packages/*'\n" > "$R/pnpm-workspace.yaml"; man package.json "$R/packages/my pkg" "$R/packages/ok"
answers "$R" monorepo "$(detf "$R" 'json.dumps([dict(c, scope="s") for c in d.get("contexts_detected", [])])')" 0 main 0
expect "$(plan_rc "$R")" 0 "R6 plan accepts detect's 'packages/my pkg'"

echo "# R7 only folders with the ecosystem's manifest are packages"
R=$T/r7; mkrepo "$R"; printf "packages:\n  - 'packages/*'\n" > "$R/pnpm-workspace.yaml"; man package.json "$R/packages/a"; mkdir -p "$R/packages/docs"
expect "$(mono_ctx "$R")" "packages/a" "R7 pnpm: folder without package.json is not a package"
R=$T/r7c; mkrepo "$R"; printf '[workspace]\nmembers = ["crates/*"]\n' > "$R/Cargo.toml"; MANIFEST_BODY="[package]" man Cargo.toml "$R/crates/a"; mkdir -p "$R/crates/notes"
expect "$(mono_ctx "$R")" "crates/a" "R7 Cargo: folder without Cargo.toml is not a package"
R=$T/r7l; mkrepo "$R"; echo '{"useWorkspaces":true}' > "$R/lerna.json"; echo '{"workspaces":["apps/*"]}' > "$R/package.json"; man package.json "$R/apps/web"; mkdir -p "$R/packages/scratch"
expect "$(mono_ctx "$R")" "apps/web" "R7 lerna useWorkspaces: no packages/* default"

echo "# R9 the zero-packages note offers single too"
detf "$T/f2empty" '" ".join(d.get("layout_notes", []))' | grep -q 'single' && ok "R9 note suggests single" || bad "R9 note does not suggest single"
R=$T/r9; mkrepo "$R"; echo '{"workspaces":{"nohoist":["x"]}}' > "$R/package.json"
expect "$(detf "$R" 'd.get("matt_offers_multi_context")')" True "R9 any workspaces field is Matt's signal"

echo "# R10 a non-UTF-8 remote URL gives no traceback"
R=$T/r10; mkrepo "$R"; g -C "$R" remote add origin "$(printf 'https://example.com/r\377.git')"
out=$(cd "$R" && python3 -I "$S" detect 2>&1)
echo "$out" | grep -q Traceback && bad "R10 traceback on non-UTF-8 remote" || ok "R10 no traceback on non-UTF-8 remote"

echo; echo "## 7. re-verify 3 findings (fix round 4)"

echo "# W1 a hand-made /* whitelist .gitignore that would hide setup's files is refused"
R=$T/w1; mkdir -p "$R"; mkrepo "$R/a"; mkrepo "$R/b"; g -C "$R" init -q
printf '/*\n!/.gitignore\n!/Makefile\n' > "$R/.gitignore"; echo 'all:' > "$R/Makefile"; g -C "$R" add .gitignore Makefile; g -C "$R" commit -qm "hand-made workspace"
ws_answers "$R"
expect "$(plan_rc "$R")" 2 "W1 plan refuses a merged .gitignore that ignores setup's files"
grep -q '^setup-project: .*would be ignored.*CLAUDE.md' "$R.plan.out" && ok "W1 refusal names the ignored files" || { bad "W1 no refusal message"; tail -3 "$R.plan.out"; }
[ ! -e "$R/CLAUDE.md" ] && ok "W1 nothing written" || bad "W1 wrote files that git would ignore"

echo "# W2 junk, empty dirs and dirs of ignored files don't block a git-init'ed workspace"
R=$T/w2; mkdir -p "$R/scratch" "$R/logs"; mkrepo "$R/a"; mkrepo "$R/b"; g -C "$R" init -q
touch "$R/.DS_Store" "$R/Thumbs.db" "$R/logs/run.log"; echo '*.log' >> "$R/.git/info/exclude"
expect "$(detf "$R" 'd.get("layout_detected")')" workspace "W2 .DS_Store, Thumbs.db, empty and ignored-only dirs are not own files"

echo "# W3 a line starting with inline code is not a fence"
R=$T/w3; mkrepo "$R"; printf '# app\n\n```x``` is inline code\n' > "$R/CLAUDE.md"; g -C "$R" add -A; g -C "$R" commit -qm c
answers "$R" single '[]' 0 main 0
expect "$(plan_rc "$R")" 0 "W3 inline code line is not refused as an unclosed fence"
R=$T/w3b; mkrepo "$R"; printf '# app\n' > "$R/CLAUDE.md"; g -C "$R" add -A; g -C "$R" commit -qm c
answers "$R" single '[]' 0 main 0; plan_apply "$R"
{ printf '```x``` is inline code\n'; cat "$R/CLAUDE.md"; printf '\n```bash\nmake\n```\n'; } > "$R/w3.tmp" && mv "$R/w3.tmp" "$R/CLAUDE.md"
plan_apply "$R"
expect "$(grep -c '^<!-- ai-workflow:project begin -->$' "$R/CLAUDE.md")" 1 "W3 block between inline code and a real fence is found, not duplicated"

echo "# W4 detect drops sub-repo names plan would refuse, and reports a broken index as JSON"
R=$T/w4; mkdir -p "$R"; mkrepo "$R/r1"; mkrepo "$R/r2"; mkrepo "$R/b\`t"
expect "$(detf "$R" '" ".join(c["path"] for c in d.get("contexts_detected", []))')" "r1 r2" "W4 sub-repo with a backtick left out of contexts"
detf "$R" '" ".join(d.get("layout_notes", []))' | grep -q 'b`t' && ok "W4 note names the left-out sub-repo" || bad "W4 no note for the left-out sub-repo"
expect "$( (cd "$T/r2b" && python3 -I "$S" detect 2>/dev/null) | python3 -I -c 'import json,sys
try: print(json.load(sys.stdin)["error"].startswith("setup-project:"))
except Exception: print("NOT-JSON")')" True "W4 broken index: detect prints a JSON error object"

echo; echo "## 8. shared stack facts (ticket 10 of feature 001, folder in 7746c86)"
stack_set() {  # answers-file json-value -> sets shared_stack (the word ABSENT removes the key)
  python3 -I - "$1" "$2" <<'PY'
import json, sys
p, v = sys.argv[1:3]
a = json.load(open(p))
if v == "ABSENT": a.pop("shared_stack", None)
else: a["shared_stack"] = json.loads(v)
json.dump(a, open(p, "w"))
PY
}
FACTS='{"start":"docker compose up -d","stop":"docker compose down","gate":"pnpm e2e:stack","images":"<service>:t-<ticket>; :latest only from develop","exclusive":"specs tagged @exclusive run alone in phase 2","limits":"8 GB VM: one stack, no parallel image builds"}'
echo "# S1 no answer (a pre-0.7.0 block): no Shared stack line, detect says it was never asked"
R=$T/s1; mkrepo "$R"; answers "$R" single '[]' 0 main 0; plan_apply "$R" >/dev/null
grep -q 'Shared stack' "$R/CLAUDE.md" && bad "S1 block has a Shared stack line" || ok "S1 no Shared stack line"
grep -q 'shared_stack' "$R/CLAUDE.md" && bad "S1 answers JSON gained a shared_stack key" || ok "S1 answers JSON unchanged (no shared_stack key)"
expect "$(detf "$R" 'd["shared_stack_asked"]')" False "S1 detect: shared_stack_asked false, so the skill asks once"
cp "$R/CLAUDE.md" "$T/s1.block"
echo "# S2 answered no stack: block identical apart from the answers line, asked flag set, second run no-op"
R=$T/s2; mkrepo "$R"; answers "$R" single '[]' 0 main 0; stack_set "$R.answers.json" null; plan_apply "$R" >/dev/null
expect "$(grep -v '^<!-- ai-workflow:answers' "$R/CLAUDE.md")" "$(grep -v '^<!-- ai-workflow:answers' "$T/s1.block")" "S2 no-stack block equals the pre-0.7.0 block"
grep -q '"shared_stack":null' "$R/CLAUDE.md" && ok "S2 answer recorded as null" || bad "S2 answer not recorded"
expect "$(detf "$R" 'd["shared_stack_asked"]')" True "S2 detect: shared_stack_asked true, so nothing is asked again"
second_run "$R"
echo "# S3 stack facts: rendered under Shared stack, second run no-op"
R=$T/s3; mkrepo "$R"; answers "$R" single '[]' 0 main 0; stack_set "$R.answers.json" "$FACTS"; plan_apply "$R" >/dev/null
echo "\$ sed -n '/Shared stack/,/Machine limits/p' s3/CLAUDE.md"; sed -n '/Shared stack/,/Machine limits/p' "$R/CLAUDE.md"
grep -q '^- \*\*Shared stack:\*\* one running copy for every worktree. Load `ai-workflow:shared-stack` before you use it.$' "$R/CLAUDE.md" && ok "S3 Shared stack line names the skill" || bad "S3 no Shared stack line"
for want in '  - Start: `docker compose up -d`' '  - Stop: `docker compose down`' '  - Gate (real-stack run, under the stack lock): `pnpm e2e:stack`' \
  '  - Image naming: <service>:t-<ticket>; :latest only from develop' '  - Exclusive specs: specs tagged @exclusive run alone in phase 2' '  - Machine limits: 8 GB VM: one stack, no parallel image builds'; do
  grep -qxF -- "$want" "$R/CLAUDE.md" && ok "S3 has: $want" || bad "S3 lacks: $want"
done
second_run "$R"
echo "# S4 optional notes may be null; adding facts to a pre-0.7.0 block replaces it in place"
R=$T/s4; mkrepo "$R"; answers "$R" single '[]' 0 main 0; plan_apply "$R" >/dev/null; g -C "$R" add -A; g -C "$R" commit -qm s4
stack_set "$R.answers.json" '{"start":"make up","stop":"make down","gate":"make gate","images":null,"exclusive":null,"limits":null}'
expect "$(plan_rc "$R")" 0 "S4 plan accepts null notes"
grep -q '^\[replace\] CLAUDE.md: block differs; replaced in place$' "$R.plan.out" && ok "S4 old block replaced in place" || bad "S4 plan: $(head -3 "$R.plan.out")"
grep -q '^+  - Gate (real-stack run, under the stack lock): `make gate`$' "$R.plan.out" && ok "S4 diff shows the gate line" || bad "S4 diff lacks the gate line"
grep -q 'Image naming\|Exclusive specs\|Machine limits' "$R.plan.out" && bad "S4 null notes rendered" || ok "S4 null notes left out"
echo "# S5 bad shared_stack answers are refused"
R=$T/s5; mkrepo "$R"; answers "$R" single '[]' 0 main 0
for v in '{"start":"a","stop":"b"}' '{"start":"a `x`","stop":"b","gate":"c","images":null,"exclusive":null,"limits":null}' \
  '{"start":"a","stop":"b","gate":null,"images":null,"exclusive":null,"limits":null}' '"yes"' '{"start":"a","stop":"b","gate":"c","images":null,"exclusive":null,"limits":null,"extra":1}'; do
  stack_set "$R.answers.json" "$v"
  expect "$(plan_rc "$R")" 2 "S5 refused: $v"
done
[ ! -e "$R/CLAUDE.md" ] && ok "S5 nothing written" || bad "S5 wrote CLAUDE.md"

echo "# A agent docs (step 6) go through plan and apply: seeded tracker, Agent skills section outside the block (0.12.4)"
R=$T/a1; mkrepo "$R"; answers "$R" single '[]' 0 main 0
run_setup "$R" > "$R.out" 2>&1
grep -q 'docs/work/' "$R/docs/agents/issue-tracker.md" 2>/dev/null && ok "A1 tracker seeded and points at docs/work/" || bad "A1 tracker missing"
expect "$(awk '/^<!-- ai-workflow:project end -->$/{e=NR} /^## Agent skills$/{a=NR} END{print (e && a > e) ? "after" : "no"}' "$R/CLAUDE.md")" after "A1 Agent skills section after the block end"
(cd "$R" && python3 -I "$S" detect) | python3 -I -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d["agent_skills_outside_block"] and d["matt_setup"]["points_at_docs_work"] else 1)' \
  && ok "A1 detect sees both" || bad "A1 detect does not see both"
second_run "$R" > "$R.second" 2>&1; grep -q '^PASS second run: nothing to change' "$R.second" && ok "A1 re-run changes nothing" || { bad "A1 re-run changed something"; cat "$R.second"; }
expect "$(grep -c '^## Agent skills$' "$R/CLAUDE.md")" 1 "A1 section written once"
R=$T/a2; mkrepo "$R"; answers "$R" single '[]' 0 main 0
mkdir -p "$R/docs/agents"; echo x > "$T/a2-elsewhere.md"; ln -s "$T/a2-elsewhere.md" "$R/docs/agents/issue-tracker.md"
out=$(cd "$R" && python3 -I "$S" plan --answers "$R.answers.json" 2>&1)
echo "$out" | grep -q 'issue-tracker.md is a symlink' && ok "A2 symlinked tracker refused" || bad "A2 symlinked tracker not refused"
expect "$(cat "$T/a2-elsewhere.md")" x "A2 symlink target untouched"
R=$T/a3; mkrepo "$R"; answers "$R" single '[]' 0 main 0
mkdir -p "$R/docs/agents"; echo 'Issues live in GitHub.' > "$R/docs/agents/issue-tracker.md"
run_setup "$R" > "$R.out" 2>&1
grep -q 'does not point work at docs/work/' "$R.out" && ok "A3 foreign tracker noted" || bad "A3 no note for a foreign tracker"
expect "$(cat "$R/docs/agents/issue-tracker.md")" 'Issues live in GitHub.' "A3 foreign tracker kept"
R=$T/a4; mkrepo "$R"; answers "$R" single '[]' 0 main 0
run_setup "$R" > /dev/null 2>&1
python3 -I - "$R/CLAUDE.md" <<'PY'
import sys
p = sys.argv[1]; s = open(p, encoding="utf-8").read()
open(p, "w", encoding="utf-8").write(s[: s.index("## Agent skills")].rstrip("\n") + "\n")
PY
g -C "$R" add -A; g -C "$R" commit -qm "drop section"
run_setup "$R" > "$R.out" 2>&1
grep -q 'Agent skills section appended after the block' "$R.out" && ok "A4 missing section planned on its own" || bad "A4 no plan line for the section"
grep -q '^backed up CLAUDE.md' "$R.out" && ok "A4 CLAUDE.md backed up before the append" || bad "A4 no backup"
expect "$(grep -c '^## Agent skills$' "$R/CLAUDE.md")" 1 "A4 section back once"

echo; [ $fails = 0 ] && echo "ALL PASS" || echo "$fails FAILED"
exit $(( fails > 0 ))
