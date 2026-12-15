#!/usr/bin/env bash
set -u

usage() {
	cat <<'EOF'
usage: tidy.sh [-C <dir>] <subcommand> [options]

  branch --base <base> [--remote <name>] [--pr-head <sha>] [--dry-run] <branch>
      Delete the branch's worktrees, local branch and remote branch, each only
      after proving the tip is merged into <remote>/<base>, or is an ancestor of
      (or equals) --pr-head.
  folder [--dry-run] <NNN-slug>
      git rm the feature folder docs/work/<NNN-slug> (not committed).
  candidates --base <base> [--remote <name>] [--merge <sha>] <branch>
      List files the feature added and that still exist in HEAD.
  unused [--delete] [--exclude <path>]... <path>...
      Prove each tracked file unreferenced (path, basename, stem) and, with
      --delete, git rm it (not committed).
  stack [--dry-run] <ticket>
      Remove ticket <ticket>'s shared-stack leftovers (tag t-<ticket>): its queue
      entries, its claim lines in the coordination file, its dirty handover
      note (a note naming another ticket is held), its compose overrides
      in <git common dir>/ai-workflow/overrides/*.t-<ticket>.y(a)ml and its
      images tagged t-<ticket> that no container uses. Holds everything while a
      lock is still held by t-<ticket>.

Output: <VERDICT>\t<kind>\t<target>\t<proof or reason>
  VERDICT: DELETED WOULD-DELETE HELD ABSENT KEPT UNUSED ARCHIVE CANDIDATE
  kind:    worktree branch remote-branch folder file stack queue claim dirty override image
A failed fetch, a hidden index entry (skip-worktree, assume-unchanged), an untracked
file, an ignored secret or local-config file (.env, *.pem, *.key, .npmrc, *.tfstate...), a
nested repository,
or a running process whose cwd is in the worktree (lsof -d cwd) holds the target. Octopus merges hold candidates.
Exit: 0 done (HELD included), 1 not in a repo or no proof source, 2 usage error.
--remote defaults to origin. Run from the top level of the current worktree.
EOF
}

die_usage() {
	printf 'tidy.sh: %s\n' "$1" >&2
	usage >&2
	exit 2
}

emit() {
	local target="" proof=""
	target=$(printf '%s' "$3" | tr '\t\n' '  ')
	proof=$(printf '%s' "$4" | tr '\t\n' '  ')
	printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$target" "$proof"
}

join_lines() {
	awk 'NF { printf "%s%s", sep, $0; sep = "; " }'
}

real_dir() {
	(cd -P -- "$1" 2>/dev/null && pwd -P)
}

# Working directories of every running process, read once (lsof -d cwd, not +D, which walks the tree).
# A session still working in a worktree has its shell there. Prints nothing and fails when lsof can't run.
PROC_CWDS="" PROC_CWDS_READ=0 PROC_CWDS_OK=0
proc_cwds() {
	if [ "$PROC_CWDS_READ" = 0 ]; then
		PROC_CWDS_READ=1
		if command -v lsof >/dev/null 2>&1; then
			# lsof exits 1 when some process can't be read; its list is still good.
			PROC_CWDS=$(lsof -a -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
			[ -n "$PROC_CWDS" ] && PROC_CWDS_OK=1
		fi
	fi
	[ "$PROC_CWDS_OK" = 1 ]
}

# Prints the first running process cwd at or under $1 (a real path), if any.
live_cwd_in() {
	printf '%s\n' "$PROC_CWDS" | awk -v d="$1" '$0 == d || index($0, d "/") == 1 { print; exit }'
}

# Ignored files that look like a secret or local config, one per line, from `git ls-files -oi` paths (file by file,
# so one inside an ignored folder counts). Everything else ignored (build and test output, caches, editor folders) is
# removable. Dependency trees (node_modules, virtualenvs, site-packages, Terraform providers) are skipped: a library's
# own credentials.js is not yours.
secret_ignored() {
	awk '
		{
			p = $0; k = split(p, part, "/"); skip = 0
			for (i = 1; i < k; i++) if (part[i] ~ /^(node_modules|bower_components|\.venv|venv|site-packages)$/ || (part[i] == ".terraform" && part[i + 1] == "providers")) skip = 1
			if (skip) next
			b = tolower(part[k])
			if (b == ".env.example" || b == ".env.sample") next
			if (b == ".env" || b ~ /^\.env\./ || b ~ /\.(pem|key|p12|pfx|keystore|tfvars)$/ || b ~ /\.tfstate/ \
			    || b ~ /^id_(rsa|ed25519)/ || b == ".npmrc" || b == ".netrc" || b ~ /^credentials/) print p
		}'
}

under_top() {
	case "$1/" in
	"$TOP"/*) return 0 ;;
	esac
	return 1
}

need_arg() {
	[ "$2" -ge 2 ] || die_usage "$1 needs a value"
}

valid_branch_name() {
	git check-ref-format --branch "$1" >/dev/null 2>&1
}


# List worktrees on $branch (the caller's local) as idx, path, locked, prunable, lock reason.
branch_worktrees() {
	local idx=-1 path="" b="" locked="" lock_reason="" prunable=0 line=""
	flush() {
		[ -n "$path" ] && [ "$b" = "refs/heads/$branch" ] || return 0
		printf '%s\037%s\037%s\037%s\037%s\n' "$idx" "$path" "$locked" "$prunable" "$lock_reason"
	}
	while IFS= read -r -d '' line; do
		case "$line" in
		"worktree "*)
			flush
			idx=$((idx + 1)); path="${line#worktree }"; b=""; locked=""; lock_reason=""; prunable=0 ;;
		"branch "*) b="${line#branch }" ;;
		locked) locked=1 ;;
		"locked "*) locked=1; lock_reason="${line#locked }" ;;
		prunable | "prunable "*) prunable=1 ;;
		esac
	done < <(git worktree list --porcelain -z)
	flush
}

# Print HELD for every worktree on $branch, for a stop that comes before any proof.
branch_worktrees_held() {
	local idx wt rest
	while IFS=$'\037' read -r idx wt rest; do
		[ -z "$wt" ] || emit HELD worktree "$wt" "$1"
	done < <(branch_worktrees)
}

# Print a reason when the index has entries git hides from status:
# skip-worktree (S, s) or assume-unchanged (lowercase tag). Args: dir, pathspec...
hidden_entries() {
	local dir="$1"; shift
	git -C "$dir" ls-files -v -- "$@" 2>/dev/null | awk '$1 ~ /^([a-z]|S)$/ { sub(/^[^ ]+ /, ""); print }' | head -n 3 | join_lines
}

cmd_branch() {
	local base="" remote="origin" pr_head="" dry=0 branch=""
	while [ $# -gt 0 ]; do
		case "$1" in
		--base) need_arg "$1" $#; base="$2"; shift 2 ;;
		--remote) need_arg "$1" $#; remote="$2"; shift 2 ;;
		--pr-head) need_arg "$1" $#; pr_head="$2"; shift 2 ;;
		--dry-run) dry=1; shift ;;
		-h | --help) usage; exit 0 ;;
		-*) die_usage "unknown option $1" ;;
		*) [ -z "$branch" ] || die_usage "one branch only"; branch="$1"; shift ;;
		esac
	done
	[ -n "$branch" ] || die_usage "branch: missing <branch>"
	[ -n "$base" ] || die_usage "branch: missing --base"
	valid_branch_name "$branch" || die_usage "invalid branch name: $branch"
	valid_branch_name "$base" || die_usage "invalid base name: $base"
	git remote get-url "$remote" >/dev/null 2>&1 || die_usage "no such remote: $remote"
	local sha_re='^[0-9a-f]{40}([0-9a-f]{24})?$'
	if [ -n "$pr_head" ] && ! [[ "$pr_head" =~ $sha_re ]]; then
		die_usage "--pr-head must be a full lowercase commit sha"
	fi

	# No --prune: a dry run must not delete refs, and a real run deletes only what it names.
	local fetch_err=""
	if ! fetch_err=$(git fetch --quiet "$remote" 2>&1); then
		# Every proof below reads $remote/$base; a failed fetch leaves it stale.
		fetch_err="fetch failed, $remote/$base may be stale: $(printf '%s\n' "$fetch_err" | head -n 1)"
		branch_worktrees_held "$fetch_err"
		emit HELD branch "$branch" "$fetch_err"
		emit HELD remote-branch "$remote/$branch" "$fetch_err"
		return 0
	fi

	# No fetch by sha: a --pr-head missing after the fetch, or not a commit (a tag would be peeled),
	# holds each target only it could prove.
	local unproven="not merged into $remote/$base" pr_missing="" pr_type=""
	if [ -n "$pr_head" ]; then
		pr_type=$(git cat-file -t "$pr_head" 2>/dev/null)
		if [ -z "$pr_type" ]; then
			pr_missing="--pr-head $pr_head is not in the local repo"
		elif [ "$pr_type" != commit ]; then
			pr_missing="--pr-head $pr_head is not a commit ($pr_type)"
		fi
	fi

	local remote_head="" current=""
	remote_head=$(git ls-remote --symref "$remote" HEAD 2>/dev/null | sed -n 's|^ref: refs/heads/\([^	]*\)	HEAD$|\1|p')
	if [ -z "$remote_head" ]; then
		remote_head=$(git symbolic-ref --short -q "refs/remotes/$remote/HEAD" 2>/dev/null)
		remote_head="${remote_head#"$remote"/}"
	fi
	current=$(git symbolic-ref --short -q HEAD)

	local refuse=""
	if [ "$branch" = "$base" ]; then
		refuse="is the base branch"
	elif [ -z "$remote_head" ]; then
		refuse="cannot resolve $remote's HEAD branch to rule it out"
	elif [ "$branch" = "$remote_head" ]; then
		refuse="is $remote's HEAD branch"
	elif [ "$branch" = "$current" ]; then
		refuse="is checked out in the current worktree"
	fi
	if [ -n "$refuse" ]; then
		emit HELD branch "$branch" "refused: $branch $refuse"
		emit HELD remote-branch "$remote/$branch" "refused: $branch $refuse"
		return 0
	fi

	local base_ref="refs/remotes/$remote/$base"
	if ! git rev-parse -q --verify "$base_ref^{commit}" >/dev/null; then
		emit HELD branch "$branch" "no $remote/$base ref to prove against"
		emit HELD remote-branch "$remote/$branch" "no $remote/$base ref to prove against"
		return 0
	fi

	merge_proof() {
		local tip="$1"
		if git merge-base --is-ancestor "$tip" "$base_ref" 2>/dev/null; then
			printf 'MERGED: %s is an ancestor of %s/%s' "$tip" "$remote" "$base"
		elif [ -n "$pr_head" ] && [ -z "$pr_missing" ] && [ "$pr_head" = "$tip" ]; then
			printf 'MERGED-BY-PR: %s equals --pr-head' "$tip"
		elif [ -n "$pr_head" ] && [ -z "$pr_missing" ] && git merge-base --is-ancestor "$tip" "$pr_head" 2>/dev/null; then
			printf 'MERGED-BY-PR: %s is an ancestor of --pr-head %s' "$tip" "$pr_head"
		else
			return 1
		fi
	}

	local local_tip="" local_proof="" local_ok=0
	local_tip=$(git rev-parse -q --verify "refs/heads/$branch^{commit}")
	if [ -n "$local_tip" ] && local_proof=$(merge_proof "$local_tip"); then
		local_ok=1
	fi

	local held_wt=0
	local idx wt locked prunable lock_reason wt_real
	# \037 not tab: tab is IFS whitespace, so an empty field would collapse.
	while IFS=$'\037' read -r idx wt locked prunable lock_reason; do
		[ -n "$wt" ] || continue
		wt_real=$(real_dir "$wt")
		if [ "$idx" = 0 ]; then
			emit HELD worktree "$wt" "is the main worktree"; held_wt=1; continue
		fi
		if [ -n "$wt_real" ] && [ "$wt_real" = "$TOP" ]; then
			emit HELD worktree "$wt" "is the current worktree"; held_wt=1; continue
		fi
		if [ "$local_ok" = 0 ]; then
			emit HELD worktree "$wt" "${pr_missing:-branch $unproven}"; held_wt=1; continue
		fi
		if [ -n "$locked" ]; then
			emit HELD worktree "$wt" "locked: ${lock_reason:-no reason given}"; held_wt=1; continue
		fi
		if [ "$prunable" = 1 ] && [ ! -d "$wt" ]; then
			if [ "$dry" = 1 ]; then
				emit WOULD-DELETE worktree "$wt" "dir already missing; $local_proof"
			elif git worktree remove "$wt" >/dev/null 2>&1; then
				emit DELETED worktree "$wt" "dir already missing; $local_proof"
			else
				# `git worktree prune` is repo-wide, so only run it when this entry is all it would drop.
				local would=""
				would=$(git worktree prune -n -v 2>&1 | grep -c '^Removing worktrees/')
				if [ "$would" = 1 ] && git worktree prune 2>/dev/null; then
					emit DELETED worktree "$wt" "dir already missing; pruned; $local_proof"
				else
					emit HELD worktree "$wt" "dir missing but prune would touch $would entries"; held_wt=1
				fi
			fi
			continue
		fi
		local st="" tracked="" untracked="" hidden="" nested="" loose="" live="" precious=""
		if ! proc_cwds; then
			emit HELD worktree "$wt" "can't list running processes (lsof), so can't tell whether a session works here"; held_wt=1; continue
		fi
		live=$(live_cwd_in "${wt_real:-$wt}")
		if [ -n "$live" ]; then
			emit HELD worktree "$wt" "a running process works in it: $live"; held_wt=1; continue
		fi
		hidden=$(hidden_entries "$wt" .)
		if [ -n "$hidden" ]; then
			emit HELD worktree "$wt" "skip-worktree or assume-unchanged entries hide edits: $hidden"; held_wt=1; continue
		fi
		# -uall and --ignored override status.showUntrackedFiles and list every file.
		if ! st=$(git -C "$wt" status --porcelain --untracked-files=all --ignored 2>&1); then
			emit HELD worktree "$wt" "git status failed: $(printf '%s\n' "$st" | head -n 1)"; held_wt=1; continue
		fi
		tracked=$(printf '%s\n' "$st" | grep -v -e '^??' -e '^!!' | join_lines)
		if [ -n "$tracked" ]; then
			emit HELD worktree "$wt" "tracked changes: $tracked"; held_wt=1; continue
		fi
		untracked=$(printf '%s\n' "$st" | sed -n 's/^?? //p' | head -n 3 | join_lines)
		if [ -n "$untracked" ]; then
			emit HELD worktree "$wt" "untracked files: $untracked"; held_wt=1; continue
		fi
		nested=$(find "$wt" -mindepth 2 -name .git -print 2>/dev/null | head -n 3 | join_lines)
		if [ -n "$nested" ]; then
			emit HELD worktree "$wt" "nested git repository: $nested"; held_wt=1; continue
		fi
		precious=$(git -C "$wt" ls-files --others --ignored --exclude-standard -z 2>/dev/null | tr '\0' '\n' | secret_ignored | head -n 3 | join_lines)
		if [ -n "$precious" ]; then
			emit HELD worktree "$wt" "holds ignored secret or local-config file $precious"; held_wt=1; continue
		fi
		loose=$(printf '%s\n' "$st" | sed -n 's/^!! /ignored /p' | join_lines)
		local proof="$local_proof"
		[ -z "$loose" ] || proof="$proof; removes $loose"
		local err=""
		if [ "$dry" = 1 ]; then
			emit WOULD-DELETE worktree "$wt" "$proof"
		elif [ -n "$loose" ] && err=$(git worktree remove --force "$wt" 2>&1); then
			emit DELETED worktree "$wt" "$proof"
		elif [ -z "$loose" ] && err=$(git worktree remove "$wt" 2>&1); then
			emit DELETED worktree "$wt" "$proof"
		else
			emit HELD worktree "$wt" "worktree remove failed: $(printf '%s\n' "$err" | head -n 1)"; held_wt=1
		fi
	done < <(branch_worktrees)

	if [ -z "$local_tip" ]; then
		emit ABSENT branch "$branch" "no local branch"
	elif [ "$local_ok" = 0 ]; then
		emit HELD branch "$branch" "${pr_missing:-$local_tip $unproven}"
	elif [ "$held_wt" = 1 ]; then
		emit HELD branch "$branch" "a worktree on it is held"
	elif [ "$dry" = 1 ]; then
		emit WOULD-DELETE branch "$branch" "$local_proof"
	else
		# -D, not -d: -d checks the upstream, not the base; merge_proof above is the check.
		local err=""
		if err=$(git branch -D "$branch" 2>&1); then
			emit DELETED branch "$branch" "$local_proof"
		else
			emit HELD branch "$branch" "branch -D failed: $(printf '%s\n' "$err" | head -n 1)"
		fi
	fi

	local rtarget="$remote/$branch"
	local ls="" remote_tip="" remote_proof=""
	if ! ls=$(git ls-remote --heads "$remote" "refs/heads/$branch" 2>&1); then
		emit HELD remote-branch "$rtarget" "ls-remote failed: $(printf '%s\n' "$ls" | head -n 1)"
		return 0
	fi
	remote_tip=$(printf '%s\n' "$ls" | awk -v r="refs/heads/$branch" '$2 == r { print $1 }')
	if [ -z "$remote_tip" ]; then
		emit ABSENT remote-branch "$rtarget" "no refs/heads/$branch on $remote"
		return 0
	fi
	if ! git cat-file -e "$remote_tip^{commit}" 2>/dev/null || ! remote_proof=$(merge_proof "$remote_tip"); then
		emit HELD remote-branch "$rtarget" "${pr_missing:-$remote_tip $unproven}"
		return 0
	fi
	if [ "$held_wt" = 1 ]; then
		emit HELD remote-branch "$rtarget" "a worktree on it is held"
		return 0
	fi
	if [ "$dry" = 1 ]; then
		emit WOULD-DELETE remote-branch "$rtarget" "$remote_proof"
		return 0
	fi
	local err=""
	if err=$(git push --quiet --force-with-lease="refs/heads/$branch:$remote_tip" "$remote" ":refs/heads/$branch" 2>&1); then
		emit DELETED remote-branch "$rtarget" "$remote_proof; lease $remote_tip"
	else
		emit HELD remote-branch "$rtarget" "push failed: $(printf '%s\n' "$err" | head -n 1)"
	fi
}


cmd_folder() {
	local dry=0 slug=""
	while [ $# -gt 0 ]; do
		case "$1" in
		--dry-run) dry=1; shift ;;
		-h | --help) usage; exit 0 ;;
		-*) die_usage "unknown option $1" ;;
		*) [ -z "$slug" ] || die_usage "one slug only"; slug="$1"; shift ;;
		esac
	done
	local slug_re='^[0-9]{3}-[a-z0-9][a-z0-9-]*$'
	[[ "$slug" =~ $slug_re ]] || die_usage "slug must match NNN-slug: '$slug'"

	local dir="docs/work/$slug" real=""
	if [ -L docs/work ] || [ -L "$dir" ]; then
		emit HELD folder "$dir" "symlink in path; refusing to follow"
		return 0
	fi
	if [ -e docs/work ]; then
		real=$(real_dir docs/work)
		if [ -z "$real" ] || ! under_top "$real"; then
			emit HELD folder "$dir" "docs/work resolves outside the top level: ${real:-unresolvable}"
			return 0
		fi
	fi
	# Decide from the index and HEAD, not the disk: a sparse checkout hides tracked folders.
	local in_git=0
	if [ -n "$(git ls-files -- "$dir" | head -n 1)" ] || [ -n "$(git ls-tree -r --name-only HEAD -- "$dir" 2>/dev/null | head -n 1)" ]; then
		in_git=1
	fi
	if [ "$in_git" = 0 ]; then
		if [ -e "$dir" ]; then
			emit HELD folder "$dir" "no tracked files under it"
		else
			emit ABSENT folder "$dir" "not in the index or HEAD"
		fi
		return 0
	fi
	local hidden=""
	hidden=$(hidden_entries . "$dir")
	if [ -n "$hidden" ]; then
		emit HELD folder "$dir" "skip-worktree or assume-unchanged entries: $hidden"
		return 0
	fi
	real=$(real_dir "$dir")
	if [ ! -d "$dir" ] || [ -z "$real" ] || ! under_top "$real"; then
		emit HELD folder "$dir" "not a directory under the top level: ${real:-unresolvable}"
		return 0
	fi
	local st=""
	st=$(git status --porcelain --untracked-files=all --ignored -- "$dir" | join_lines)
	if [ -n "$st" ]; then
		emit HELD folder "$dir" "uncommitted, untracked or ignored files: $st"
		return 0
	fi
	emit ARCHIVE folder "$dir" "$(git rev-parse HEAD)"
	if [ "$dry" = 1 ]; then
		emit WOULD-DELETE folder "$dir" "clean and tracked; history at HEAD keeps it"
		return 0
	fi
	local err=""
	if err=$(git rm -r -q -- "$dir" 2>&1); then
		emit DELETED folder "$dir" "git rm -r (staged, not committed); history at HEAD keeps it"
	else
		emit HELD folder "$dir" "git rm failed: $(printf '%s\n' "$err" | head -n 1)"
	fi
}


cmd_candidates() {
	local base="" remote="origin" merge="" branch=""
	while [ $# -gt 0 ]; do
		case "$1" in
		--base) need_arg "$1" $#; base="$2"; shift 2 ;;
		--remote) need_arg "$1" $#; remote="$2"; shift 2 ;;
		--merge) need_arg "$1" $#; merge="$2"; shift 2 ;;
		-h | --help) usage; exit 0 ;;
		-*) die_usage "unknown option $1" ;;
		*) [ -z "$branch" ] || die_usage "one branch only"; branch="$1"; shift ;;
		esac
	done
	[ -n "$branch" ] || die_usage "candidates: missing <branch>"
	[ -n "$base" ] || die_usage "candidates: missing --base"
	valid_branch_name "$branch" || die_usage "invalid branch name: $branch"
	valid_branch_name "$base" || die_usage "invalid base name: $base"

	local named_tip=""
	if [ -n "$merge" ]; then
		merge=$(git rev-parse -q --verify "$merge^{commit}") || die_usage "--merge is not a commit"
	else
		local tip="" m=""
		tip=$(git rev-parse -q --verify "refs/heads/$branch^{commit}" ||
			git rev-parse -q --verify "refs/remotes/$remote/$branch^{commit}")
		if [ -z "$tip" ]; then
			printf 'tidy.sh: no tip for %s locally or on %s; pass --merge <sha>\n' "$branch" "$remote" >&2
			exit 1
		fi
		for m in $(git rev-list --merges --ancestry-path "$tip..refs/remotes/$remote/$base" 2>/dev/null); do
			if [ "$(git rev-parse -q --verify "$m^2")" = "$tip" ]; then
				merge="$m"
			fi
		done
		named_tip="$tip"
		if [ -z "$merge" ]; then
			printf 'tidy.sh: no merge commit on %s/%s has %s as second parent (squash merge?); pass --merge <sha>\n' "$remote" "$base" "$tip" >&2
			exit 1
		fi
	fi

	# The feature's side of the merge: from where it forked to its head, so commits the
	# base gained meanwhile (a hotfix merged back) are not counted as the feature's.
	local from="" to="$merge"
	if git rev-parse -q --verify "$merge^3" >/dev/null; then
		emit HELD file "*" "octopus merge $merge; name the files by hand"
		return 0
	elif git rev-parse -q --verify "$merge^2" >/dev/null; then
		to=$(git rev-parse "$merge^2")
		[ -z "$named_tip" ] || [ "$named_tip" = "$to" ] || die_usage "--merge's second parent is not $branch"
		from=$(git merge-base "$merge^1" "$merge^2") || { printf 'tidy.sh: no merge base for %s\n' "$merge" >&2; exit 1; }
	else
		from=$(git rev-parse -q --verify "$merge^1") || { printf 'tidy.sh: %s has no parent\n' "$merge" >&2; exit 1; }
	fi

	# A file counts only when a commit of the feature's own added it. Commits that another
	# branch also has (one that does not contain the merge, such as a hotfix branch the
	# feature was cut from) are not the feature's.
	local ref="" own="" p=""
	local -a others=()
	if [ "$to" != "$merge" ]; then
		while IFS= read -r ref; do
			case "$ref" in
			"refs/heads/$branch" | "refs/remotes/$remote/$branch" | "refs/remotes/$remote/HEAD") continue ;;
			esac
			git merge-base --is-ancestor "$merge" "$ref" 2>/dev/null && continue
			others+=("^$ref")
		done < <(git for-each-ref --format='%(refname)' refs/heads refs/remotes)
		own=$(git log --no-merges --no-renames --diff-filter=A --name-only --format= "$to" "^$from" ${others[@]+"${others[@]}"} | sort -u)
	fi

	while IFS= read -r -d '' p; do
		[ "$(git cat-file -t "HEAD:$p" 2>/dev/null)" = blob ] || continue
		if [ "$to" != "$merge" ] && ! printf '%s\n' "$own" | grep -qxF -- "$p"; then
			continue
		fi
		emit CANDIDATE file "$p" "added by $merge"
	done < <(git diff --name-only -z --no-renames --diff-filter=A "$from" "$to")
}


cmd_unused() {
	local delete=0
	local -a excludes=() paths=()
	while [ $# -gt 0 ]; do
		case "$1" in
		--delete) delete=1; shift ;;
		--exclude) need_arg "$1" $#; excludes+=("$2"); shift 2 ;;
		-h | --help) usage; exit 0 ;;
		--) shift; paths+=("$@"); break ;;
		-*) die_usage "unknown option $1" ;;
		*) paths+=("$1"); shift ;;
		esac
	done
	[ ${#paths[@]} -gt 0 ] || die_usage "unused: missing <path>"

	local p="" x="" real="" base="" stem="" hits="" rc=0 refs="" err="" src="" grep_err=""
	local -a specs pats
	for p in "${paths[@]}"; do
		case "/$p/" in
		//) emit HELD file "$p" "empty path"; continue ;;
		//*) emit HELD file "$p" "absolute path"; continue ;;
		*/../*) emit HELD file "$p" "path has a .. component"; continue ;;
		esac
		if [ -L "$p" ]; then
			emit HELD file "$p" "is a symlink"; continue
		fi
		local in_index=0
		git ls-files --error-unmatch -- ":(literal)$p" >/dev/null 2>&1 && in_index=1
		if [ ! -e "$p" ] && [ "$in_index" = 0 ]; then
			emit ABSENT file "$p" "not on disk and not in the index"; continue
		fi
		if [ ! -f "$p" ]; then
			emit HELD file "$p" "not a regular file"; continue
		fi
		if [ "$in_index" = 0 ]; then
			emit HELD file "$p" "not tracked in the index"; continue
		fi
		if [ -n "$(hidden_entries . ":(literal)$p")" ]; then
			emit HELD file "$p" "skip-worktree or assume-unchanged entry"; continue
		fi
		real=$(real_dir "$(dirname -- "$p")")
		if [ -z "$real" ] || ! under_top "$real"; then
			emit HELD file "$p" "resolves outside the top level: ${real:-unresolvable}"; continue
		fi

		base=$(basename -- "$p")
		stem="${base%.*}"
		pats=(-e "$p")
		[ "$base" = "$p" ] || pats+=(-e "$base")
		[ -z "$stem" ] || [ "$stem" = "$base" ] || pats+=(-e "$stem")
		specs=(":(exclude,literal)$p")
		for x in ${excludes[@]+"${excludes[@]}"}; do
			specs+=(":(exclude,literal)$x")
		done

		# Search the checkout, the index and HEAD's tree, binaries included: a sparse
		# checkout leaves referencing files out of the first two.
		refs="" grep_err=""
		for src in "" --cached HEAD; do
			rc=0
			if [ "$src" = HEAD ]; then
				hits=$(git grep -n -F "${pats[@]}" HEAD -- . "${specs[@]}" 2>&1) || rc=$?
			else
				hits=$(git grep -n -F $src "${pats[@]}" -- . "${specs[@]}" 2>&1) || rc=$?
			fi
			hits=$(printf '%s\n' "$hits" | sed -e 's/^Binary file \(.*\) matches$/\1:binary/' -e 's/^HEAD://')
			if [ "$rc" = 0 ]; then
				refs=$(printf '%s\n' "$hits" | head -n 3 | cut -d: -f1,2 | join_lines)
				break
			elif [ "$rc" != 1 ]; then
				grep_err=$(printf '%s\n' "$hits" | head -n 1)
				break
			fi
		done
		if [ -n "$refs" ]; then
			emit KEPT file "$p" "referenced at $refs"
			continue
		elif [ -n "$grep_err" ]; then
			emit HELD file "$p" "git grep failed: $grep_err"
			continue
		fi
		if [ "$delete" = 0 ]; then
			emit UNUSED file "$p" "no reference to path, basename or stem"
		elif err=$(git rm -q -- ":(literal)$p" 2>&1); then
			emit DELETED file "$p" "no reference to path, basename or stem"
		else
			emit HELD file "$p" "git rm failed: $(printf '%s\n' "$err" | head -n 1)"
		fi
	done
}


# Shared-stack leftovers of one ticket (ticket 10 of feature 001, folder in 7746c86). Its tag is t-<ticket>; a lock tag, queue tag or claim matches when it
# is exactly t-<ticket> or starts with "t-<ticket> ". Nothing is deleted while that ticket still holds a lock.
stack_state_dir() {
	if [ -n "${STACK_LOCK_DIR:-}" ]; then
		printf '%s\n' "$STACK_LOCK_DIR"
	else
		local common=""
		common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || return 1
		printf '%s/ai-workflow\n' "$common"
	fi
}

ticket_tag() { # tag ticket-tag -> 0 when the tag belongs to the ticket
	[ "$1" = "$2" ] || case "$1" in "$2 "*) return 0 ;; *) return 1 ;; esac
}

cmd_stack() {
	local dry=0 ticket=""
	while [ $# -gt 0 ]; do
		case "$1" in
		--dry-run) dry=1; shift ;;
		-h | --help) usage; exit 0 ;;
		-*) die_usage "unknown option $1" ;;
		*) [ -z "$ticket" ] || die_usage "one ticket only"; ticket="$1"; shift ;;
		esac
	done
	[ -n "$ticket" ] || die_usage "stack: missing <ticket>"
	[[ "$ticket" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die_usage "ticket must be letters, digits, dot, dash or underscore: '$ticket'"
	local tag="t-$ticket" state="" found=0 l=""
	state=$(stack_state_dir) || { printf 'tidy.sh: cannot find the git common dir\n' >&2; exit 1; }
	local coord="${STACK_LOCK_COORD_FILE:-$state/coord.md}"
	local lockscript="${TIDY_STACK_LOCK:-$SELF_DIR/../../shared-stack/stack-lock.sh}"

	# A lock held by this ticket, or one that names no holder at all, means a run may not be over: hold everything.
	# Checked first and again right before each deletion, since a session can take a lock while tidy runs.
	stack_busy() {
		local l="" holder="" busy=""
		for l in "$state"/*.lock; do
			[ -d "$l" ] || continue
			holder=$(cat "$l/tag" 2>/dev/null) || holder=""
			if [ -z "$holder" ]; then
				busy="$busy $(basename "$l" .lock) (unattributed: no holder tag)"
			elif ticket_tag "$holder" "$tag"; then
				busy="$busy $(basename "$l" .lock) (held by '$holder')"
			fi
		done
		[ -n "$busy" ] && printf 'lock in use:%s; release it first' "$busy"
	}
	local busy=""
	busy=$(stack_busy)
	if [ -n "$busy" ]; then
		emit HELD stack "$tag" "$busy"
		return 0
	fi

	# Queue entries: a live waiter (polled within the TTL) is held. Entries past the TTL are pruned by
	# `stack-lock.sh queued`, which drops every stale entry under the queue mutex, so a waiter that polls again
	# in between is never removed.
	local q="" name="" qt="" qe="" age=0 now="" ttl="${STACK_LOCK_QUEUE_TTL:-300}"
	now=$(date +%s)
	for q in "$state"/*.queue; do
		[ -f "$q" ] || continue
		name=$(basename "$q" .queue)
		local stale=()
		while IFS=$'\t' read -r qe qt; do
			ticket_tag "$qt" "$tag" || continue
			found=1
			age=$((now - qe))
			if [ "$age" -le "$ttl" ]; then
				emit HELD queue "$name: $qt" "live waiter, polled ${age}s ago (TTL ${ttl}s)"
			elif [ "$dry" = 1 ]; then
				emit WOULD-DELETE queue "$name: $qt" "stale entry, polled ${age}s ago (TTL ${ttl}s)"
			else
				stale+=("$qt")
			fi
		done < <(cut -f1,2 "$q" 2>/dev/null)
		[ ${#stale[@]} -gt 0 ] || continue
		if ! (STACK_LOCK_DIR="$state" STACK_LOCK_QUEUE_TTL="$ttl" "$lockscript" queued "$name" >/dev/null 2>&1); then
			for qt in "${stale[@]}"; do emit HELD queue "$name: $qt" "stack-lock.sh queued failed ($lockscript)"; done
			continue
		fi
		for qt in "${stale[@]}"; do
			if cut -f2 "$q" 2>/dev/null | grep -qxF -- "$qt"; then
				emit HELD queue "$name: $qt" "polled again while tidy ran: a live waiter"
			else
				emit DELETED queue "$name: $qt" "stale entry, past the TTL (${ttl}s)"
			fi
		done
	done

	# Handover notes left by `stack-lock.sh dirty`: "<lock> dirty: <tag> images <date> <time>". This ticket's note
	# goes (through `stack-lock.sh clean`); a note naming another ticket, or not in that form, is held and reported.
	local d="" note="" ntag="" out=""
	for d in "$state"/*.dirty; do
		[ -f "$d" ] || continue
		name=$(basename "$d" .dirty)
		note=$(head -n 1 "$d")
		ntag=$(printf '%s\n' "$note" | sed -n "s/^$name dirty: \(.*\) images [0-9-]* [0-9:]*\$/\1/p")
		if [ -z "$ntag" ]; then
			emit HELD dirty "$name" "handover note not in the stack-lock.sh form: $note"
		elif ! ticket_tag "$ntag" "$tag"; then
			emit HELD dirty "$name" "note names another ticket ($ntag): $note"
		else
			found=1
			if [ "$dry" = 1 ]; then
				emit WOULD-DELETE dirty "$name" "handover note of $tag: $note"
			else
				busy=$(stack_busy)
				if [ -n "$busy" ]; then
					emit HELD dirty "$name" "$busy"
				elif out=$(STACK_LOCK_DIR="$state" "$lockscript" clean "$name" "$ntag" 2>&1) && [ "$out" = "cleaned $name" ]; then
					emit DELETED dirty "$name" "handover note of $tag: $note"
				else
					emit HELD dirty "$name" "stack-lock.sh clean kept it: $(printf '%s\n' "$out" | head -n 1)"
				fi
			fi
		fi
	done

	# Claims: lines whose tag (before the first " · ", after an optional "- " or "* ") belongs to the ticket. The dry
	# run only reads; the real run goes through `stack-lock.sh unclaim`, which rewrites the file under the same mutex
	# every other coordination-file write takes, so no appended line is lost.
	if [ -L "$coord" ]; then
		emit HELD claim "$coord" "coordination file is a symlink; edit it by hand"
	elif [ -f "$coord" ]; then
		local claims=""
		if [ "$dry" = 1 ]; then
			claims=$(T="$tag" awk 'BEGIN { t = ENVIRON["T"] } function mine(l,  i, f) { sub(/^[-*] /, "", l); i = index(l, " · "); if (i == 0) return 0; f = substr(l, 1, i - 1); return f == t || index(f, t " ") == 1 } mine($0)' "$coord")
			[ -z "$claims" ] || found=1
			[ -z "$claims" ] || printf '%s\n' "$claims" | while IFS= read -r l; do emit WOULD-DELETE claim "$l" "claim line of $tag in $coord"; done
		elif busy=$(stack_busy) && [ -n "$busy" ]; then
			found=1
			emit HELD claim "$coord" "$busy"
		else
			# --unless-held repeats the lock check under the coordination-file mutex (exit 3 when a lock is in use).
			local rc=0
			claims=$(STACK_LOCK_DIR="$state" STACK_LOCK_COORD_FILE="$coord" "$lockscript" unclaim "$tag" --unless-held 2>&1) || rc=$?
			if [ "$rc" = 0 ]; then
				[ -z "$claims" ] || found=1
				[ -z "$claims" ] || printf '%s\n' "$claims" | while IFS= read -r l; do emit DELETED claim "$l" "claim line of $tag in $coord"; done
			elif [ "$rc" = 3 ]; then
				found=1
				emit HELD claim "$coord" "lock in use: $(printf '%s\n' "$claims" | head -n 1)"
			else
				found=1
				emit HELD claim "$coord" "stack-lock.sh unclaim failed: $(printf '%s\n' "$claims" | head -n 1)"
			fi
		fi
	fi

	# Overrides: regular files <name>.t-<ticket>.yml or .yaml in <state>/overrides/.
	local f=""
	if [ -L "$state/overrides" ]; then
		found=1
		emit HELD override "$state/overrides" "overrides dir is a symlink; check it by hand"
	else
	for f in "$state/overrides/"*".$tag.yml" "$state/overrides/"*".$tag.yaml"; do
		[ -e "$f" ] || [ -L "$f" ] || continue
		found=1
		if [ -L "$f" ] || [ ! -f "$f" ]; then
			emit HELD override "$f" "not a regular file"
		elif [ "$dry" = 1 ]; then
			emit WOULD-DELETE override "$f" "override named for $tag, no lock held by it"
		elif busy=$(stack_busy) && [ -n "$busy" ]; then
			emit HELD override "$f" "$busy"
		elif rm -f -- "$f"; then
			emit DELETED override "$f" "override named for $tag, no lock held by it"
		else
			emit HELD override "$f" "rm failed"
		fi
	done
	fi

	# Images: tag exactly t-<ticket> (any repository), and no container, running or stopped, uses it.
	local docker="${TIDY_DOCKER:-docker}" images="" ref="" users="" err=""
	if ! command -v "$docker" >/dev/null 2>&1; then
		emit HELD image "*:$tag" "$docker not on PATH; check for images tagged $tag by hand"
		return 0
	fi
	if ! images=$("$docker" image ls --format '{{.Repository}}:{{.Tag}}' 2>&1); then
		emit HELD image "*:$tag" "$docker image ls failed: $(printf '%s\n' "$images" | head -n 1)"
		return 0
	fi
	while IFS= read -r ref; do
		[ "${ref##*:}" = "$tag" ] || continue
		found=1
		if ! users=$("$docker" ps -a -q --filter "ancestor=$ref" 2>&1); then
			emit HELD image "$ref" "$docker ps failed: $(printf '%s\n' "$users" | head -n 1)"
		elif [ -n "$users" ]; then
			emit HELD image "$ref" "used by container $(printf '%s\n' "$users" | head -n 3 | join_lines)"
		elif [ "$dry" = 1 ]; then
			emit WOULD-DELETE image "$ref" "tagged $tag, no container uses it"
		elif busy=$(stack_busy) && [ -n "$busy" ]; then
			emit HELD image "$ref" "$busy"
		elif err=$("$docker" image rm -- "$ref" 2>&1); then
			emit DELETED image "$ref" "tagged $tag, no container uses it"
		else
			emit HELD image "$ref" "$docker image rm failed: $(printf '%s\n' "$err" | head -n 1)"
		fi
	done <<<"$images"

	[ "$found" = 1 ] || emit ABSENT stack "$tag" "no queue entry, claim, override or image tagged $tag"
}

SELF_DIR=$(cd -P -- "$(dirname -- "$0")" && pwd -P)
dir=""
while [ $# -gt 0 ]; do
	case "$1" in
	-C) need_arg "$1" $#; dir="$2"; shift 2 ;;
	-h | --help) usage; exit 0 ;;
	*) break ;;
	esac
done
[ $# -gt 0 ] || die_usage "missing subcommand"
sub="$1"
shift
case "$sub" in
branch | folder | candidates | unused | stack) ;;
*) die_usage "unknown subcommand: $sub" ;;
esac

if [ -n "$dir" ]; then
	cd -- "$dir" 2>/dev/null || { printf 'tidy.sh: cannot cd to %s\n' "$dir" >&2; exit 1; }
fi
TOP=$(git rev-parse --show-toplevel 2>/dev/null) || { printf 'tidy.sh: not in a git repository\n' >&2; exit 1; }
cd -- "$TOP" || exit 1
TOP=$(pwd -P)

case "$sub" in
branch) cmd_branch "$@" ;;
folder) cmd_folder "$@" ;;
candidates) cmd_candidates "$@" ;;
unused) cmd_unused "$@" ;;
stack) cmd_stack "$@" ;;
esac
