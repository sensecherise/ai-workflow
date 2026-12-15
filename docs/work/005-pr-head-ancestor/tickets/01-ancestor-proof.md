# 01: --pr-head proves a tip that is an ancestor of the PR head

**Status:** open
**Blocked by:** none
**Decisions:** grill D1 and D3. Spec: [../spec.md](../spec.md), AC1–AC5 and AC10–AC14.

## What

In `tidy.sh`'s `merge_proof` (inside `cmd_branch`), with `--pr-head P`, a tip T counts as merged when `git merge-base --is-ancestor T P` succeeds. The ancestor-of-`<remote>/<base>` proof still comes first, and nothing else changes. The rule covers all three targets that use `merge_proof`: worktrees, the local branch and the remote branch.

There are two proof strings:
- T == P gives `MERGED-BY-PR: <T> equals --pr-head`, which is unchanged.
- Otherwise it gives `MERGED-BY-PR: <T> is an ancestor of --pr-head <P>`.

This ticket's docs ship in the same change.

## Test first (tests/tidy/check.sh)

Write these cases first and watch them fail against today's `tidy.sh`. The T == P and base-proof cases already pass and stay as guards.

Squash fixture: build a bare remote and a clone, then:
1. Push `feat`.
2. Add commit P on `feat` and push it.
3. Squash `feat` into `develop` and push.
4. Put local `feat` and a worktree at T = P~1.

The boxes:
- [ ] AC1: squash fixture with worktree, local `feat` and remote `feat` at T, `--pr-head P`. `--dry-run` prints `WOULD-DELETE` on all three, then a real run prints `DELETED` on all three. Each line carries `MERGED-BY-PR: <T> is an ancestor of --pr-head <P>`.
- [ ] AC2: T == P, `--pr-head P`, squash merge. The lines print `DELETED` with `MERGED-BY-PR: <T> equals --pr-head`.
- [ ] AC3: T has a commit that P lacks, `--pr-head P`, squash merge. Every target is HELD as not merged, and the branch still exists locally and on the remote.
- [ ] AC4: only remote `feat` at T, with no local branch and no worktree. The output shows `ABSENT branch` and `DELETED remote-branch` with the ancestor proof. The remote push keeps its `--force-with-lease` on T.
- [ ] AC5: a `--no-ff` merged tip (the `mk` fixture) with and without `--pr-head` still prints `MERGED: <T> is an ancestor of origin/develop`. Every existing case passes unchanged.

## Code
- [ ] `merge_proof` uses `git merge-base --is-ancestor "$tip" "$pr_head"` and picks the right string for each case.
- [ ] Usage text (AC10): line 10 says the tip is merged into `<remote>/<base>`, or is an ancestor of (or equals) `--pr-head`.

## Docs (same change)
- [ ] AC11: in `plugins/ai-workflow/skills/tidy/SKILL.md` step 10, the `--pr-head` bullet says it proves a tip that is an ancestor of, or equals, the PR head.
- [ ] AC11: in `plugins/ai-workflow/skills/orchestrate/SKILL.md`, prune step 3 says the same.
- [ ] AC11: in the same file, prune step 5 drops only the sentences "Known limit: … stays HELD even with `--pr-head`. That HELD is expected; the person decides." The rest of step 5 is unchanged.
- [ ] AC12: add a new `docs/adr/0018-pr-head-accepts-an-ancestor.md`.
  - It retires ADR 0006's known limit and cites `docs/work/005-pr-head-ancestor/grill.md` decisions 1–3.
  - It states that P is trusted input and that no remote check is made.
  - It lists the considered options from the grill visuals.
- [ ] AC12: ADR 0006 gains an `Amended by ADR 0018: …` line after its 0011 line. Its other text is unchanged.

## Done when
- [ ] AC13: no version change in any `plugins/ai-workflow/**/plugin.json`, and no release commit or tag.
- [ ] AC14: `bash tests/tidy/check.sh` prints `all checks passed`.
- [ ] OWASP check: `pr_head` is still validated as a full lowercase sha before it reaches git, and no new input reaches a shell unquoted.

## Needs live check
On a real GitHub squash merge where the PR stage committed on top of tidy, run these steps from the orchestrator's top-level checkout:
1. `gh pr view <url> --json state,headRefOid`. Expect `MERGED`.
2. `bash <tidy.sh> branch --base develop --pr-head <headRefOid> --dry-run <tidy-branch>`. Expect `WOULD-DELETE` on each worktree, the local branch and the remote branch (if the host kept it), each with `MERGED-BY-PR: <T> is an ancestor of --pr-head <headRefOid>`.
3. Run the same command without `--dry-run`. Expect `DELETED` on the same targets.

Azure DevOps (`lastMergeSourceCommit`) is not verified here, because this repo has no Azure remote.
