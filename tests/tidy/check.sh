#!/bin/bash
# Behaviour checks for tidy.sh. Every case builds a fresh repo with a local bare remote in a temp dir,
# so no real repository is touched. Cases A1-A5 and B1-B5 are the ticket 07 verify findings (feature 001, folder in 7746c86).
# Usage: tests/tidy/check.sh [path/to/tidy.sh]
set -u
HERE=$(cd "$(dirname "$0")" && pwd -P)
T=${1:-$HERE/../../plugins/ai-workflow/skills/tidy/scripts/tidy.sh}
ROOT=$(mktemp -d "${TMPDIR:-/tmp}/tidy-check.XXXXXX"); ROOT=$(cd "$ROOT" && pwd -P)
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0

pass() { printf 'PASS  %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; fails=$((fails + 1)); }
check() { # $1 name, rest: command that must succeed
	local name="$1"; shift
	if "$@" >/dev/null 2>&1; then pass "$name"; else fail "$name"; fi
}
has() { printf '%s\n' "$OUT" | grep -qE -- "$1"; }
lacks() { ! has "$1"; }
tidy() { OUT=$(bash "$T" "$@" 2>&1); }

# A repo whose branch `feat` (adds `a`) is merged --no-ff into develop and pushed.
# Leaves the cwd in the repo, on branch tidy-own cut from develop. Sets W.
mk() {
	W=$ROOT/$1
	mkdir -p "$W"
	git init -q --bare -b develop "$W/remote.git"
	git clone -q "$W/remote.git" "$W/repo" 2>/dev/null
	cd "$W/repo" || exit 1
	git commit -q --allow-empty -m init; git push -q origin develop
	git switch -q -c feat; echo a > a; git add a; git commit -q -m feat; git push -q origin feat
	git switch -q develop; git merge -q --no-ff -m merge feat; git push -q origin develop
	git switch -q -c tidy-own
	git remote set-head origin develop >/dev/null
}
remote_has() { git -C "$W/remote.git" show-ref -q --verify "refs/heads/$1"; }
local_has() { git show-ref -q --verify "refs/heads/$1"; }

echo "-- A1: fetch fails, origin/develop is stale"
mk a1
git -C "$W/remote.git" update-ref refs/heads/develop develop~1
mv "$W/remote.git" "$W/remote.down"
git worktree add -q "$W/wt" feat
tidy branch --base develop feat
check "A1 worktree held" has '^HELD	worktree	.*fetch failed'
check "A1 branch held" has '^HELD	branch	feat	fetch failed'
check "A1 nothing deleted" lacks '^DELETED'
check "A1 worktree kept" test -d "$W/wt"
check "A1 branch kept" local_has feat

echo "-- A1b: fetch fails, remote HEAD guard"
mk a1b
git switch -q -c main develop; git push -q origin main
git -C "$W/remote.git" symbolic-ref HEAD refs/heads/main
git fetch -q; git switch -q tidy-own; git remote set-head origin -d
mv "$W/remote.git" "$W/remote.down"
tidy branch --base develop main
check "A1b main held" has '^HELD	branch	main	'
check "A1b main kept" local_has main

echo "-- A1c: origin/HEAD unset, fetch works, remote HEAD resolved by ls-remote"
mk a1c
git switch -q -c main develop; git push -q origin main
git -C "$W/remote.git" symbolic-ref HEAD refs/heads/main
git switch -q tidy-own; git remote set-head origin -d
tidy branch --base develop main
check "A1c main refused as HEAD" has "^HELD	branch	main	refused: main is origin's HEAD branch"
check "A1c main kept on remote" remote_has main

echo "-- A2: skip-worktree hides an edit"
mk a2
git worktree add -q "$W/wt" feat
git -C "$W/wt" update-index --skip-worktree a; echo edit >> "$W/wt/a"
tidy branch --base develop feat
check "A2 worktree held" has '^HELD	worktree	.*skip-worktree'
check "A2 worktree kept" test -d "$W/wt"
check "A2 remote kept" remote_has feat

echo "-- A3: untracked file with status.showUntrackedFiles=no"
mk a3
git worktree add -q "$W/wt" feat; echo work > "$W/wt/notes.txt"
git config status.showUntrackedFiles no
tidy branch --base develop feat
check "A3 worktree held" has '^HELD	worktree	.*untracked files: notes.txt'
check "A3 file kept" test -f "$W/wt/notes.txt"
check "A3 branch kept" local_has feat

echo "-- A4: untracked nested repo"
mk a4
git worktree add -q "$W/wt" feat
(cd "$W/wt" && git init -q inner && cd inner && echo p > p && git add p && git commit -qm only)
tidy branch --base develop feat
check "A4 worktree held" has '^HELD	worktree	'
check "A4 nested repo kept" test -d "$W/wt/inner/.git"

echo "-- A4b: nested repo inside an ignored folder"
mk a4b
git worktree add -q "$W/wt" feat
echo 'vendor/' >> "$(git rev-parse --git-common-dir)/info/exclude"
(mkdir -p "$W/wt/vendor" && cd "$W/wt/vendor" && git init -q inner && cd inner && echo p > p && git add p && git commit -qm only)
tidy branch --base develop feat
check "A4b worktree held" has '^HELD	worktree	.*nested git repository'
check "A4b nested repo kept" test -d "$W/wt/vendor/inner/.git"

echo "-- A5: dry run prunes nothing"
mk a5
git push -q origin develop:refs/heads/other; git fetch -q; git -C "$W/remote.git" branch -q -D other
tidy branch --base develop --dry-run feat
check "A5 would delete feat" has '^WOULD-DELETE	branch	feat'
check "A5 origin/other kept" git show-ref -q --verify refs/remotes/origin/other

echo "-- B1: assume-unchanged hides edits"
mk b1
mkdir -p docs/work/001-x; echo a > docs/work/001-x/a.md; echo s > scratch.txt
git add .; git commit -qm i
git update-index --assume-unchanged docs/work/001-x/a.md scratch.txt
echo LOCAL >> docs/work/001-x/a.md; echo LOCAL >> scratch.txt
tidy folder 001-x
check "B1 folder held" has '^HELD	folder	.*assume-unchanged'
tidy unused --delete scratch.txt
check "B1 file held" has '^HELD	file	scratch.txt	'
check "B1 folder kept" test -f docs/work/001-x/a.md
check "B1 file kept" test -f scratch.txt

echo "-- B2: sparse checkout"
mk b2
mkdir -p app lib docs/work/001-x
echo x > app/probe-xyz.txt; echo 'load("app/probe-xyz.txt")' > lib/loader.py; echo w > docs/work/001-x/plan.md
git add .; git commit -qm i
git sparse-checkout set --cone app
tidy unused --delete app/probe-xyz.txt
check "B2 file kept by an out-of-cone reference" has '^KEPT	file	app/probe-xyz.txt	referenced at lib/loader.py'
tidy folder 001-x
check "B2 folder not ABSENT" lacks '^ABSENT'
check "B2 folder still tracked" test -n "$(git ls-files docs/work/001-x)"

echo "-- B3: reference only inside a binary"
mk b3
echo b > blob-ref.txt; printf 'x\0blob-ref.txt\0' > img.bin; git add .; git commit -qm i
tidy unused --delete blob-ref.txt
check "B3 file kept" has '^KEPT	file	blob-ref.txt	referenced at img.bin:binary'
check "B3 file on disk" test -f blob-ref.txt

echo "-- B4: path is now a directory"
mk b4
git switch -q -c f2 develop; echo l > later-gone.txt; git add .; git commit -qm f2
git switch -q develop; git merge -q --no-ff -m m2 f2
git rm -q later-gone.txt; mkdir later-gone.txt; echo z > later-gone.txt/z; git add .; git commit -qm dir
git push -q origin develop; git switch -q tidy-own; git reset -q --hard develop
tidy candidates --base develop f2
check "B4 no tree candidate" lacks 'later-gone.txt'

echo "-- B5: base gained a hotfix through the feature branch"
mk b5
git switch -q -c main develop; echo h > hotfix-on-main.txt; git add .; git commit -qm hot
git switch -q -c f3; echo f > feat.txt; git add .; git commit -qm f3
git switch -q develop; git merge -q --no-ff -m m3 f3; git push -q origin develop
git switch -q tidy-own; git reset -q --hard develop
tidy candidates --base develop f3
check "B5 feature file listed" has '^CANDIDATE	file	feat.txt	'
check "B5 hotfix file not listed" lacks 'hotfix-on-main.txt'

echo "-- B5b: octopus merge"
mk b5b
git switch -q -c o1 develop; echo 1 > o1.txt; git add .; git commit -qm o1
git switch -q -c o2 develop; echo 2 > o2.txt; git add .; git commit -qm o2
git switch -q develop; git merge -q --no-ff -m oct o1 o2 >/dev/null; git push -q origin develop
git switch -q tidy-own; git reset -q --hard develop
tidy candidates --base develop --merge "$(git rev-parse develop)" o1
check "B5b octopus held" has '^HELD	file	\*	octopus merge'
check "B5b no candidates" lacks '^CANDIDATE'

echo "-- Happy path: merged branch, worktree with an ignored file only"
mk ok
git worktree add -q "$W/wt" feat
echo 'probe.log' >> "$(git rev-parse --git-common-dir)/info/exclude"; echo log > "$W/wt/probe.log"
tidy branch --base develop --dry-run feat
check "dry run would delete the worktree" has '^WOULD-DELETE	worktree	.*removes ignored probe.log'
check "dry run kept the branch" local_has feat
tidy branch --base develop feat
check "worktree deleted" has '^DELETED	worktree	'
check "branch deleted" has '^DELETED	branch	feat	MERGED'
check "remote branch deleted" has '^DELETED	remote-branch	origin/feat	'
check "worktree dir gone" test ! -e "$W/wt"
check "remote feat gone" eval '! remote_has feat'
tidy branch --base develop feat
check "rerun is ABSENT" has '^ABSENT	branch	feat'
tidy branch --base develop tidy-own
check "own branch refused" has '^HELD	branch	tidy-own	refused: tidy-own is checked out'

echo "-- L: a live session or a precious ignored file holds a merged, clean worktree (0.12.4)"
mk live
git worktree add -q "$W/wt" feat
( cd "$W/wt" && exec sleep 60 ) & LIVE=$!
sleep 1
tidy branch --base develop feat
check "L1 worktree a process works in is held" has '^HELD	worktree	.*a running process works in it'
check "L1 its branch is held" has '^HELD	branch	feat	a worktree on it is held'
check "L1 worktree kept" test -d "$W/wt"
kill "$LIVE" 2>/dev/null; wait "$LIVE" 2>/dev/null
tidy branch --base develop feat
check "L1 once the process is gone, the worktree is deleted" has '^DELETED	worktree	'
mk precious
git worktree add -q "$W/wt" feat
printf '%s\n' '.env' '.env.*' 'node_modules/' '*.log' 'bin/' 'obj/' 'playwright-report/' 'test-results/' '.angular/' \
  '*.tsbuildinfo' '*.egg-info/' '.terraform/' '.vscode/' 'config/' >> "$(git rev-parse --git-common-dir)/info/exclude"
echo SECRET_NAME=x > "$W/wt/.env"
for d in node_modules/m bin/Debug obj playwright-report test-results/run-1 .angular/cache pkg.egg-info .terraform/providers/x .vscode; do
  mkdir -p "$W/wt/$d"; echo x > "$W/wt/$d/f"
done
echo x > "$W/wt/node_modules/m/credentials.js"; echo x > "$W/wt/app.tsbuildinfo"; echo l > "$W/wt/run.log"
tidy branch --base develop feat
check "L2 an ignored .env holds the worktree" has '^HELD	worktree	.*holds ignored secret or local-config file \.env'
check "L2 build, test, cache and dependency files are not named" \
  lacks 'local-config file.*(node_modules|bin/|obj/|playwright-report|test-results|\.angular|tsbuildinfo|egg-info|\.terraform|\.vscode|run\.log)'
check "L2 worktree kept" test -f "$W/wt/.env"
rm "$W/wt/.env"; echo EXAMPLE=1 > "$W/wt/.env.example"
mkdir -p "$W/wt/config"; echo k > "$W/wt/config/prod.pem"
tidy branch --base develop feat
check "L2 a secret inside an ignored folder holds" has '^HELD	worktree	.*local-config file config/prod\.pem'
rm -r "$W/wt/config"
tidy branch --base develop feat
check "L2 with .env.example and build or test output only, the worktree is deleted" has '^DELETED	worktree	.*removes ignored'
check "L2 worktree gone" test ! -e "$W/wt"

echo "-- P: --pr-head after a squash merge (005 ticket 01)"
# A repo whose branch `feat` (adds `a`, then the PR stage's commit P adds `p`) is squash-merged into
# develop and pushed. Sets P and TIP=P~1. Leaves the cwd in the repo, on tidy-own cut from develop;
# local and remote `feat` still at P.
mksq() {
	W=$ROOT/$1
	mkdir -p "$W"
	git init -q --bare -b develop "$W/remote.git"
	git clone -q "$W/remote.git" "$W/repo" 2>/dev/null
	cd "$W/repo" || exit 1
	git commit -q --allow-empty -m init; git push -q origin develop
	git switch -q -c feat; echo a > a; git add a; git commit -q -m feat; git push -q origin feat
	echo p > p; git add p; git commit -q -m pr-stage; git push -q origin feat
	P=$(git rev-parse feat); TIP=$(git rev-parse feat~1)
	git switch -q develop; git merge -q --squash feat >/dev/null; git commit -q -m squash; git push -q origin develop
	git switch -q -c tidy-own
	git remote set-head origin develop >/dev/null
}
at_t() { # local feat, a worktree on it and remote feat all at TIP
	git branch -q -f feat "$TIP"
	git worktree add -q "$W/wt" feat
	git push -q --force-with-lease="refs/heads/feat:$P" origin "$TIP:refs/heads/feat"
}
mksq p1; at_t
tidy branch --base develop --pr-head "$P" --dry-run feat
check "AC1 dry run: worktree would go, tip an ancestor of --pr-head" has "^WOULD-DELETE	worktree	$W/wt	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P"
check "AC1 dry run: branch would go" has "^WOULD-DELETE	branch	feat	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P"
check "AC1 dry run: remote branch would go" has "^WOULD-DELETE	remote-branch	origin/feat	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P"
check "AC1 dry run kept all three" eval 'test -d "$W/wt" && local_has feat && remote_has feat'
tidy branch --base develop --pr-head "$P" feat
check "AC1 worktree deleted" has "^DELETED	worktree	$W/wt	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P"
check "AC1 branch deleted" has "^DELETED	branch	feat	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P"
check "AC1 remote branch deleted" has "^DELETED	remote-branch	origin/feat	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P; lease $TIP"
check "AC1 all three gone" eval 'test ! -e "$W/wt" && ! local_has feat && ! remote_has feat'
mksq p2; git worktree add -q "$W/wt" feat
tidy branch --base develop --pr-head "$P" feat
check "AC2 tip equal to --pr-head: worktree deleted" has "^DELETED	worktree	$W/wt	MERGED-BY-PR: $P equals --pr-head$"
check "AC2 branch deleted" has "^DELETED	branch	feat	MERGED-BY-PR: $P equals --pr-head$"
check "AC2 remote branch deleted" has "^DELETED	remote-branch	origin/feat	MERGED-BY-PR: $P equals --pr-head; lease $P"
mksq p3; at_t
echo x > "$W/wt/x"; git -C "$W/wt" add x; git -C "$W/wt" commit -q -m not-in-pr; git -C "$W/wt" push -q origin feat
X=$(git rev-parse feat)
tidy branch --base develop --pr-head "$P" feat
check "AC3 tip with a commit P lacks: worktree held" has "^HELD	worktree	$W/wt	branch not merged into origin/develop"
check "AC3 branch held" has "^HELD	branch	feat	$X not merged into origin/develop"
check "AC3 remote branch held" has "^HELD	remote-branch	origin/feat	$X not merged into origin/develop"
check "AC3 nothing deleted" lacks '^DELETED'
check "AC3 branch kept locally and on the remote" eval 'test -d "$W/wt" && local_has feat && remote_has feat'
mksq p4; git push -q --force-with-lease="refs/heads/feat:$P" origin "$TIP:refs/heads/feat"; git branch -q -D feat
tidy branch --base develop --pr-head "$P" feat
check "AC4 only the remote branch: local ABSENT" has '^ABSENT	branch	feat	no local branch'
check "AC4 remote branch deleted with the ancestor proof and its lease" has "^DELETED	remote-branch	origin/feat	MERGED-BY-PR: $TIP is an ancestor of --pr-head $P; lease $TIP$"
check "AC4 remote feat gone" eval '! remote_has feat'
mk p5; F=$(git rev-parse feat)
tidy branch --base develop --dry-run feat
check "AC5 --no-ff tip, no --pr-head: base proof" has "^WOULD-DELETE	branch	feat	MERGED: $F is an ancestor of origin/develop$"
tidy branch --base develop --pr-head "$F" feat
check "AC5 with --pr-head: base proof still comes first" has "^DELETED	branch	feat	MERGED: $F is an ancestor of origin/develop$"
check "AC5 with --pr-head: no MERGED-BY-PR line" lacks 'MERGED-BY-PR'

echo "-- M: --pr-head commit missing from the local repo (005 ticket 02)"
missing_p() { # MP: a well-formed sha made in a second clone and never pushed
	git clone -q "$W/remote.git" "$W/other" 2>/dev/null
	git -C "$W/other" commit -q --allow-empty -m unpushed
	MP=$(git -C "$W/other" rev-parse HEAD)
}
mksq m1; at_t; missing_p
tidy branch --base develop --pr-head "$MP" --dry-run feat
check "AC6 dry run: worktree held" has "^HELD	worktree	$W/wt	--pr-head $MP is not in the local repo$"
check "AC6 dry run: branch held" has "^HELD	branch	feat	--pr-head $MP is not in the local repo$"
check "AC6 dry run: remote branch held" has "^HELD	remote-branch	origin/feat	--pr-head $MP is not in the local repo$"
check "AC6 dry run: nothing would go" lacks '^WOULD-DELETE'
tidy branch --base develop --pr-head "$MP" feat
check "AC6 worktree held: --pr-head not in the local repo" has "^HELD	worktree	$W/wt	--pr-head $MP is not in the local repo$"
check "AC6 branch held" has "^HELD	branch	feat	--pr-head $MP is not in the local repo$"
check "AC6 remote branch held" has "^HELD	remote-branch	origin/feat	--pr-head $MP is not in the local repo$"
check "AC6 nothing deleted" lacks '^DELETED'
check "AC6 all three kept" eval 'test -d "$W/wt" && local_has feat && remote_has feat'
mksq m2; missing_p; git branch -q -D feat; git push -q origin :refs/heads/feat
tidy branch --base develop --pr-head "$MP" feat
check "AC7 P missing: missing local branch still ABSENT" has '^ABSENT	branch	feat	no local branch'
check "AC7 P missing: missing remote branch still ABSENT" has '^ABSENT	remote-branch	origin/feat	'
mksq m3; at_t; missing_p; mv "$W/remote.git" "$W/remote.down"
tidy branch --base develop --pr-head "$MP" feat
check "AC7 P missing, remote down: worktree fetch failed" has "^HELD	worktree	$W/wt	fetch failed, "
check "AC7 branch fetch failed" has '^HELD	branch	feat	fetch failed, '
check "AC7 remote branch fetch failed" has '^HELD	remote-branch	origin/feat	fetch failed, '
check "AC7 no missing-P reason" lacks 'is not in the local repo'
mk m4; F=$(git rev-parse feat); git worktree add -q "$W/wt" feat; missing_p
tidy branch --base develop --pr-head "$MP" feat
check "AC9 P missing, --no-ff tip: worktree deleted by the base proof" has "^DELETED	worktree	$W/wt	MERGED: $F is an ancestor of origin/develop$"
check "AC9 branch deleted by the base proof" has "^DELETED	branch	feat	MERGED: $F is an ancestor of origin/develop$"
check "AC9 remote branch deleted by the base proof" has "^DELETED	remote-branch	origin/feat	MERGED: $F is an ancestor of origin/develop; lease $F$"
check "AC9 no missing-P reason" lacks 'is not in the local repo'
mk m7; F=$(git rev-parse feat); missing_p
N=$(git commit-tree -p "$F" -m not-merged "$F^{tree}"); git push -q origin "$N:refs/heads/feat"
tidy branch --base develop --pr-head "$MP" --dry-run feat
check "ML3 split: local branch base-proven" has "^WOULD-DELETE	branch	feat	MERGED: $F is an ancestor of origin/develop$"
check "ML3 split: remote branch held with the missing-P reason" has "^HELD	remote-branch	origin/feat	--pr-head $MP is not in the local repo$"
check "ML3 split: both kept" eval 'local_has feat && remote_has feat'
mksq m5; at_t; git tag -a -m t tg "$P"; TG=$(git rev-parse tg)
tidy branch --base develop --pr-head "$TG" --dry-run feat
check "ML1 annotated tag as --pr-head: worktree held" has "^HELD	worktree	$W/wt	--pr-head $TG is not a commit \(tag\)$"
check "ML1 branch held" has "^HELD	branch	feat	--pr-head $TG is not a commit \(tag\)$"
check "ML1 remote branch held" has "^HELD	remote-branch	origin/feat	--pr-head $TG is not a commit \(tag\)$"
check "ML1 no MERGED-BY-PR line" lacks 'MERGED-BY-PR'
mksq m6; at_t; B=$(git rev-parse develop:a)
tidy branch --base develop --pr-head "$B" --dry-run feat
check "ML2 blob as --pr-head: branch held as not a commit" has "^HELD	branch	feat	--pr-head $B is not a commit \(blob\)$"
check "ML2 no not-in-repo reason" lacks 'is not in the local repo'

echo "-- S: shared-stack leftovers of one ticket (ticket 10 hook)"
mk stack
LOCK=$HERE/../../plugins/ai-workflow/skills/shared-stack/stack-lock.sh
STATE=$(git rev-parse --path-format=absolute --git-common-dir)/ai-workflow
# A fake docker: images in $FD/images (one ref per line), containers in $FD/ps ("<id> <image ref>").
FD=$W/fake-docker; mkdir -p "$FD/bin"
cat > "$FD/bin/docker" <<EOF
#!/bin/bash
d="$FD"
case "\$1 \$2" in
"image ls") cat "\$d/images" ;;
"image rm") grep -vxF -- "\$4" "\$d/images" > "\$d/images.tmp"; mv "\$d/images.tmp" "\$d/images"; echo "Untagged: \$4" ;;
"ps -a") ref=\${5#ancestor=}; awk -v r="\$ref" '\$2 == r { print \$1 }' "\$d/ps" ;;
*) echo "fake docker: unexpected \$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$FD/bin/docker"
printf '%s\n' "api:t-10" "registry.local:5000/web:t-10" "api:t-100" "api:latest" "worker:t-10" > "$FD/images"
printf '%s\n' "c0ffee worker:t-10" > "$FD/ps"
export TIDY_DOCKER=$FD/bin/docker
# lock state: t-10 holds the stack, t-10 and t-100 wait for ship
bash "$LOCK" take stack "t-10 implement" >/dev/null
bash "$LOCK" take ship "t-99" >/dev/null; bash "$LOCK" take ship "t-10 verify" >/dev/null; bash "$LOCK" take ship "t-100" >/dev/null
# t-10 verify's wait loop stopped long ago: its entry is past the TTL (a live one is case F7 below)
awk -F'\t' 'BEGIN{OFS="\t"} $2=="t-10 verify"{$1=1000} {print}' "$STATE/ship.queue" > "$STATE/q.tmp" && mv "$STATE/q.tmp" "$STATE/ship.queue"
mkdir -p "$STATE/overrides"
echo 'services: {}' > "$STATE/overrides/compose.t-10.yml"; echo 'services: {}' > "$STATE/overrides/compose.t-100.yml"
printf '%s\n' "# Coordination" "- t-10 · ../wt-10 · claims: src/a.ts · holds: stack" "- t-100 · ../wt-100 · claims: src/b.ts" \
	"t-10 verify · ../wt-10v · claims: e2e · holds: none" "t-100 · ../wt-100b · claims: src/c.ts" \
	"2026-11-17 10:00 · stack-lock · stack held > 45 min by t-10 implement (taken 2026-11-17 09:00:00)" > "$STATE/coord.md"
tidy stack 10
check "S held while t-10 holds a lock" has '^HELD	stack	t-10	lock in use: stack \(held by .t-10 implement.\)'
check "S nothing deleted while held" lacks '^DELETED'
check "S override kept while held" test -f "$STATE/overrides/compose.t-10.yml"
bash "$LOCK" release stack "t-10 implement" >/dev/null
tidy stack --dry-run 10
check "S dry run: queue entry" has '^WOULD-DELETE	queue	ship: t-10 verify	'
check "S dry run: claim" has '^WOULD-DELETE	claim	- t-10 · \.\./wt-10 '
check "S dry run: override" has '^WOULD-DELETE	override	.*/overrides/compose\.t-10\.yml	'
check "S dry run: image" has '^WOULD-DELETE	image	api:t-10	'
check "S dry run: registry image" has '^WOULD-DELETE	image	registry\.local:5000/web:t-10	'
check "S dry run: image in use held" has '^HELD	image	worker:t-10	used by container c0ffee'
check "S dry run deleted nothing" lacks '^DELETED'
check "S dry run kept the override" test -f "$STATE/overrides/compose.t-10.yml"
check "S dry run kept the claim" grep -q '^- t-10 · ' "$STATE/coord.md"
tidy stack 10
printf '%s\n' "$OUT"
check "S queue entry deleted" has '^DELETED	queue	ship: t-10 verify	'
check "S claim deleted" has '^DELETED	claim	- t-10 · '
check "S claim without a list marker deleted" has '^DELETED	claim	t-10 verify · '
check "S override deleted" has '^DELETED	override	'
check "S image deleted" has '^DELETED	image	api:t-10	'
check "S in-use image held" has '^HELD	image	worker:t-10	'
check "S t-100 untouched (prefix is not a match)" lacks 't-100'
check "S ship queue keeps only t-100" test "$(cut -f2 "$STATE/ship.queue" | tr '\n' '|')" = "t-100|"
check "S ship still held by t-99" test "$(cat "$STATE/ship.lock/tag")" = "t-99"
check "S other claims and overdue log kept" test "$(grep -c 't-100\|held > 45 min' "$STATE/coord.md")" = 3
check "S t-10 claims gone" eval '! grep -q "^\(- \)\{0,1\}t-10[ ·]" "$STATE/coord.md"'
check "S other override kept" test -f "$STATE/overrides/compose.t-100.yml"
check "S images left" test "$(tr '\n' '|' < "$FD/images")" = "api:t-100|api:latest|worker:t-10|"
: > "$FD/ps"
tidy stack 10
check "S rerun deletes the freed image" has '^DELETED	image	worker:t-10	'
tidy stack 10
check "S second rerun is ABSENT" has '^ABSENT	stack	t-10	'
check "S git status clean" test -z "$(git status --porcelain)"
TIDY_DOCKER=$W/no-such-docker tidy stack 10
check "S no docker: images held" has '^HELD	image	\*:t-10	.*not on PATH'
tidy stack '../x'
check "S bad ticket refused" has 'ticket must be'

echo "-- S2: dirty handover note (stack-lock.sh dirty)"
bash "$LOCK" dirty stack "t-10 implement" >/dev/null; bash "$LOCK" dirty ship "t-100" >/dev/null
tidy stack --dry-run 10
check "S2 dry run: own note would go" has '^WOULD-DELETE	dirty	stack	handover note of t-10: stack dirty: t-10 implement images '
check "S2 dry run: other ticket's note held" has '^HELD	dirty	ship	note names another ticket \(t-100\)'
check "S2 dry run kept the note" test -f "$STATE/stack.dirty"
tidy stack 10
printf '%s\n' "$OUT"
check "S2 own note deleted" has '^DELETED	dirty	stack	handover note of t-10: '
check "S2 own note file gone" test ! -e "$STATE/stack.dirty"
check "S2 other ticket's note held" has '^HELD	dirty	ship	note names another ticket \(t-100\)'
check "S2 other ticket's note kept" grep -q '^ship dirty: t-100 images ' "$STATE/ship.dirty"
tidy stack 10
check "S2 rerun is ABSENT for t-10" has '^ABSENT	stack	t-10	'
echo 'something else' > "$STATE/stack.dirty"
tidy stack 10
check "S2 note not in the stack-lock form held" has '^HELD	dirty	stack	handover note not in the stack-lock.sh form'
check "S2 that note kept" test -f "$STATE/stack.dirty"
unset TIDY_DOCKER

echo "-- S3: fix round 1 (verify findings)"
mk stack3
STATE=$(git rev-parse --path-format=absolute --git-common-dir)/ai-workflow; mkdir -p "$STATE"
FD=$W/fake-docker; mkdir -p "$FD/bin"; : > "$FD/images"; : > "$FD/ps"
cat > "$FD/bin/docker" <<EOF
#!/bin/bash
d="$FD"
[ "\$1 \$2" = "image ls" ] && [ -f "\$d/take-on-ls" ] && STACK_LOCK_DIR="$STATE" bash "$LOCK" take stack "t-10 verify" >/dev/null
case "\$1 \$2" in
"image ls") cat "\$d/images" ;;
"image rm") grep -vxF -- "\$4" "\$d/images" > "\$d/images.tmp"; mv "\$d/images.tmp" "\$d/images"; echo "Untagged: \$4" ;;
"ps -a") ref=\${5#ancestor=}; awk -v r="\$ref" '\$2 == r { print \$1 }' "\$d/ps" ;;
*) echo "fake docker: unexpected \$*" >&2; exit 1 ;;
esac
EOF
chmod +x "$FD/bin/docker"; export TIDY_DOCKER=$FD/bin/docker
C=$STATE/coord.md
echo "# F1 tidy never rewrites the coordination file outside its mutex"
printf '%s\n' "# Coordination" "- t-10 · ../wt10 · claims: a · holds: none" "- t-11 · ../wt11 · claims: b · holds: none" > "$C"
mkdir "$STATE/_coord.qm"
( bash "$T" stack 10 > "$W/f1.out" 2>&1 ) & tp=$!
sleep 1.5
check "F1 tidy waits while another writer holds the mutex" grep -q '^- t-10 · ' "$C"
printf '%s\n' "2026-11-17 10:00 · stack-lock · stack held > 45 min by t-11 (taken 2026-11-17 09:00:00)" >> "$C"
rmdir "$STATE/_coord.qm"; wait "$tp"
check "F1 claim removed once the mutex is free" eval '! grep -q "^- t-10 · " "$C"'
check "F1 the line appended meanwhile is kept" grep -q 'held > 45 min by t-11' "$C"
check "F1 tidy reports the removed claim" grep -q '^DELETED	claim	- t-10 · ' "$W/f1.out"
echo "# F2 an unattributed lock holds everything"
mkdir "$STATE/stack.lock"
mkdir -p "$STATE/overrides"; echo x > "$STATE/overrides/compose.t-10.yml"; echo api:t-10 > "$FD/images"
printf '%s\n' "- t-10 · ../wt · claims: a · holds: stack" >> "$C"
tidy stack 10
check "F2 HELD stack for a lock with no holder tag" has '^HELD	stack	t-10	lock in use: stack \(unattributed'
check "F2 nothing deleted" lacks '^DELETED'
check "F2 override kept" test -f "$STATE/overrides/compose.t-10.yml"
echo "" > "$STATE/stack.lock/tag"
tidy stack 10
check "F2 an empty tag file holds too" has '^HELD	stack	t-10	lock in use: stack \(unattributed'
bash "$LOCK" release stack --force-unattributed >/dev/null 2>&1 || rm -rf "$STATE/stack.lock"
echo "# F6 tidy cleans the note only under its own tag"
bash "$LOCK" dirty stack "t-10" >/dev/null
printf '#!/bin/sh\n[ "$1" = clean ] && bash %s dirty stack "t-11" >/dev/null\nexec bash %s "$@"\n' "$LOCK" "$LOCK" > "$W/lockwrap.sh"; chmod +x "$W/lockwrap.sh"
OUT=$(TIDY_STACK_LOCK=$W/lockwrap.sh bash "$T" stack 10 2>&1)
check "F6 a note rewritten by t-11 just before clean is held" has '^HELD	dirty	stack	'
check "F6 t-11's note kept" grep -q '^stack dirty: t-11 images ' "$STATE/stack.dirty"
rm -f "$STATE/stack.dirty"
echo "# F7 a live queue entry is held; a stale one goes"
bash "$LOCK" take stack "t-99" >/dev/null; bash "$LOCK" take stack "t-10 verify" >/dev/null; bash "$LOCK" take stack "t-11" >/dev/null
tidy stack 10
check "F7 live waiter held" has '^HELD	queue	stack: t-10 verify	live waiter'
check "F7 live entry kept" test "$(cut -f2 "$STATE/stack.queue" | tr '\n' '|')" = "t-10 verify|t-11|"
awk -F'\t' 'BEGIN{OFS="\t"} $2=="t-10 verify"{$1=1000} {print}' "$STATE/stack.queue" > "$STATE/q.tmp" && mv "$STATE/q.tmp" "$STATE/stack.queue"
tidy stack --dry-run 10
check "F7 dry run: stale entry would go" has '^WOULD-DELETE	queue	stack: t-10 verify	stale entry'
check "F7 dry run kept it" grep -q 't-10 verify' "$STATE/stack.queue"
tidy stack 10
check "F7 stale entry deleted" has '^DELETED	queue	stack: t-10 verify	stale entry'
check "F7 t-11 still waits" test "$(cut -f2 "$STATE/stack.queue" | tr '\n' '|')" = "t-11|"
bash "$LOCK" leave stack "t-11" >/dev/null; bash "$LOCK" release stack "t-99" >/dev/null
echo "# symlinked overrides dir"
rm -rf "$STATE/overrides"; mkdir "$W/elsewhere"; echo keep > "$W/elsewhere/compose.t-10.yml"; ln -s "$W/elsewhere" "$STATE/overrides"
tidy stack 10
check "symlinked overrides dir held" has '^HELD	override	.*overrides	overrides dir is a symlink'
check "file behind the symlink kept" test -f "$W/elsewhere/compose.t-10.yml"
rm "$STATE/overrides"
echo "# a lock taken while tidy runs holds the deletions after it"
echo api:t-10 > "$FD/images"; touch "$FD/take-on-ls"
tidy stack 10
check "image held when t-10 verify takes the lock mid-run" has '^HELD	image	api:t-10	lock in use: stack \(held by .t-10 verify.\)'
check "image kept" grep -qx 'api:t-10' "$FD/images"
rm -f "$FD/take-on-ls"; bash "$LOCK" release stack "t-10 verify" >/dev/null
unset TIDY_DOCKER

echo "-- S4: fix round 2 (re-verify findings)"
mk stack4
STATE=$(git rev-parse --path-format=absolute --git-common-dir)/ai-workflow; mkdir -p "$STATE"; C=$STATE/coord.md
export TIDY_DOCKER=$W/no-images-docker
printf '#!/bin/sh\ncase "$1 $2" in "image ls") ;; *) exit 1 ;; esac\n' > "$TIDY_DOCKER"; chmod +x "$TIDY_DOCKER"
echo "# R1 a lock taken as unclaim is called holds the claims"
printf '%s\n' "# Coordination" "- t-10 · ../old · claims: x · holds: none" > "$C"
printf '#!/bin/sh\n[ "$1" = unclaim ] && bash %s take stack "t-10 verify" >/dev/null\nexec bash %s "$@"\n' "$LOCK" "$LOCK" > "$W/lockwrap.sh"; chmod +x "$W/lockwrap.sh"
OUT=$(TIDY_STACK_LOCK=$W/lockwrap.sh bash "$T" stack 10 2>&1)
check "R1 claim held when t-10 verify takes the lock at the unclaim call" has '^HELD	claim	.*lock in use'
check "R1 nothing reported deleted" lacks '^DELETED	claim'
check "R1 claim kept" grep -q '^- t-10 · ../old' "$C"
bash "$LOCK" release stack "t-10 verify" >/dev/null
echo "# R2 a failed rewrite is HELD with the error, not DELETED"
mkdir "$C.unclaim.tmp"
tidy stack 10
check "R2 claim HELD with the unclaim error" has '^HELD	claim	.*stack-lock.sh unclaim failed'
check "R2 nothing reported deleted" lacks '^DELETED	claim'
check "R2 claim kept" grep -q '^- t-10 · ../old' "$C"
rmdir "$C.unclaim.tmp"
tidy stack 10
check "R2 removed once the rewrite can succeed" has '^DELETED	claim	- t-10 · ../old'
unset TIDY_DOCKER

echo "-- D: the docs PR lands the feature folder on the base before implement (007 ticket 02)"
# A repo with base develop. The orchestrator cuts 007-grill in its own worktree under .ai-workflow-worktrees and commits
# grill.md and the INDEX line there; the spec stage's 007-spec starts at 007-grill and adds spec.md and two tickets;
# the PR stage's 007-docs-pr starts at 007-spec and is pushed. The docs PR is squash-merged into develop.
# Sets DOCS_HEAD. Leaves the cwd in the repo, on develop. tidy.sh is driven, never changed.
F=docs/work/007-x
mkdocs() {
	W=$ROOT/$1
	mkdir -p "$W"
	git init -q --bare -b develop "$W/remote.git"
	git clone -q "$W/remote.git" "$W/repo" 2>/dev/null
	cd "$W/repo" || exit 1
	mkdir -p docs/work; echo '# INDEX' > docs/work/INDEX.md; git add .; git commit -q -m init; git push -q origin develop
	git remote set-head origin develop >/dev/null
	echo '/.ai-workflow-worktrees/' >> .git/info/exclude
	G=$W/repo/.ai-workflow-worktrees/007-grill
	git worktree add -q -b 007-grill "$G" develop
	mkdir -p "$G/$F"; echo '- 007 x' >> "$G/docs/work/INDEX.md"; echo 'decision 1' > "$G/$F/grill.md"
	git -C "$G" add .; git -C "$G" commit -q -m 'grill: folder and INDEX line'
	echo 'decision 2' >> "$G/$F/grill.md"; git -C "$G" commit -q -am 'grill: decision 2'
	git switch -q -c 007-spec 007-grill; mkdir -p "$F/tickets"; echo spec > "$F/spec.md"
	for n in 01 02; do printf '# %s\n\n**Status:** open\n' "$n" > "$F/tickets/$n.md"; done
	git add .; git commit -q -m 'spec and tickets'
	git switch -q -c 007-docs-pr 007-spec; git push -q origin 007-docs-pr
	DOCS_HEAD=$(git rev-parse 007-docs-pr)
	git switch -q develop; git merge -q --squash 007-docs-pr >/dev/null; git commit -q -m 'docs PR (squash)'; git push -q origin develop
}
# ticket NN BASE: cut 007-tNN from BASE, mark its ticket file's status line and add its own code file, push it.
ticket() {
	git switch -q -c "007-t$1" "$2"
	sed 's/^\*\*Status:\*\* open$/**Status:** done/' "$F/tickets/$1.md" > t.tmp && mv t.tmp "$F/tickets/$1.md"
	echo "code $1" > "code$1.txt"; git add .; git commit -q -m "t$1"; git push -q origin "007-t$1"
}
squash() { # squash-merge branch $1 into develop; fails on a conflict
	git switch -q develop
	if git merge -q --squash "$1" >/dev/null 2>&1; then git commit -q -m "squash $1"; git push -q origin develop
	else git merge --abort 2>/dev/null; git reset -q --hard HEAD; return 1; fi
}

mkdocs d1
check "D0 the docs PR put the feature folder and INDEX line on develop" eval 'git cat-file -e origin/develop:$F/grill.md && git cat-file -e origin/develop:$F/tickets/02.md && git show origin/develop:docs/work/INDEX.md | grep -q "007 x"'
tidy branch --base develop --pr-head "$DOCS_HEAD" 007-grill
check "D1 AC-M3: the prune after the docs PR deletes 007-grill" has '^DELETED	branch	007-grill	MERGED-BY-PR: '
check "D1 AC-M3: and the orchestrator's grill worktree" has "^DELETED	worktree	$G	"
check "D1 007-grill and its worktree are gone" eval '! local_has 007-grill && test ! -e "$G"'
tidy branch --base develop --pr-head "$DOCS_HEAD" 007-spec
check "D1 the spec branch is deleted too" has '^DELETED	branch	007-spec	MERGED-BY-PR: '
tidy branch --base develop --pr-head "$DOCS_HEAD" 007-docs-pr
check "D1 the docs-PR stage's branch is deleted, here and on the remote" eval 'has "^DELETED	branch	007-docs-pr	" && has "^DELETED	remote-branch	origin/007-docs-pr	" && ! remote_has 007-docs-pr'
ticket 01 develop; squash 007-t01; T1=$(git rev-parse 007-t01)
tidy branch --base develop --pr-head "$T1" 007-t01
check "D1 AC-M3: a later ticket's partial tidy, whose list does not name 007-grill, deletes its own branch" has '^DELETED	branch	007-t01	'
check "D1 AC-M3: and no branch the orchestrator writes to is left or touched" eval 'lacks 007-grill && test -z "$(git for-each-ref refs/heads/007-grill refs/heads/007-spec refs/heads/007-docs-pr)"'

mkdocs d1b
git -C "$G" commit -q --allow-empty -m 'grill: written after the spec stage started'
tidy branch --base develop --pr-head "$DOCS_HEAD" 007-grill
check "D1b contrast: a 007-grill commit past the docs PR head is HELD, never deleted" eval 'has "^HELD	branch	007-grill	" && lacks "^DELETED" && local_has 007-grill'

mkdocs d2
ticket 01 develop; git switch -q develop; ticket 02 develop
check "D2 AC-M4: ticket 01, cut from the base after the docs PR, squash-merges cleanly" squash 007-t01
check "D2 AC-M4: ticket 02, cut from the same base, squash-merges after it with no conflict" squash 007-t02
check "D2 both tickets' status lines and code files are on develop" eval 'git grep -q "Status:\*\* done" develop -- $F/tickets/01.md && git grep -q "Status:\*\* done" develop -- $F/tickets/02.md && git cat-file -e develop:code01.txt && git cat-file -e develop:code02.txt'

# The 006 chain, as the contrast: no docs PR; the folder rides on the ticket branches (grill -> spec -> t01 -> t02).
W=$ROOT/d2c; mkdir -p "$W"
git init -q --bare -b develop "$W/remote.git"; git clone -q "$W/remote.git" "$W/repo" 2>/dev/null; cd "$W/repo" || exit 1
mkdir -p docs/work; echo '# INDEX' > docs/work/INDEX.md; git add .; git commit -q -m init; git push -q origin develop
git switch -q -c 007-grill; mkdir -p "$F"; echo '- 007 x' >> docs/work/INDEX.md; echo 'decision 1' > "$F/grill.md"; git add .; git commit -q -m grill
git switch -q -c 007-spec; mkdir -p "$F/tickets"; echo spec > "$F/spec.md"
for n in 01 02; do printf '# %s\n\n**Status:** open\n' "$n" > "$F/tickets/$n.md"; done; git add .; git commit -q -m spec
ticket 01 007-spec; ticket 02 007-t01
check "D2c contrast: in the chain, ticket 01 (carrying the folder) squash-merges" squash 007-t01
git switch -q develop; OUT=$(git merge --squash 007-t02 2>&1); git merge --abort 2>/dev/null; git reset -q --hard HEAD
check "D2c contrast: in the chain, ticket 02 then hits an add/add conflict in the feature folder" has "^CONFLICT \(add/add\): .* $F/tickets/02.md"

rm -rf "$ROOT"
if [ "$fails" = 0 ]; then echo "all checks passed"; else echo "$fails check(s) failed"; exit 1; fi
