# 02: a --pr-head commit missing from the local repo holds with a named reason

**Status:** open
**Blocked by:** 01
**Decisions:** grill D2 and D3, with Q1 settled at spec. Spec: [../spec.md](../spec.md), AC6–AC9, AC11, AC13 and AC14.

## What

After `tidy.sh`'s own fetch, if `--pr-head P` is given and P is not a commit in the local repo (`git cat-file -e "$P^{commit}"` fails), each target that only `--pr-head` could prove is HELD with the reason `--pr-head <P> is not in the local repo`.

A target "only `--pr-head` could prove" is one whose tip is not an ancestor of `<remote>/<base>`. A tip that is an ancestor of `<remote>/<base>` is still proven and deleted as today, because the base proof wins (Q1).

There is no fetch by sha. The fetch-failed path and ABSENT stay as they are. This ticket's docs ship in the same change.

## Test first (tests/tidy/check.sh)

Write these cases first and watch them fail after ticket 01 lands. Make P in a second clone of the remote and never push it, so the sha is well-formed but unknown to the repo under test.

The boxes:
- [ ] AC6: squash fixture (from ticket 01), with worktree, local `feat` and remote `feat` at T and `--pr-head <missing P>`. Each of the three targets prints `HELD` with `--pr-head <P> is not in the local repo`, and nothing is deleted.
- [ ] AC7: with P missing, a missing local branch still prints `ABSENT branch`, and a missing remote branch still prints `ABSENT remote-branch`.
- [ ] AC7: with P missing and the remote down, every target prints `fetch failed, …`, and no line carries the missing-P reason.
- [ ] AC9: the `--no-ff` fixture `mk` with `--pr-head <missing P>`. The targets print `DELETED` with `MERGED: <T> is an ancestor of origin/develop`, and no line carries the missing-P reason.

## Code
- [ ] `cmd_branch` checks P once, after the fetch. A worktree, local branch or remote branch that the base proof does not cover gets the missing-P reason instead of `not merged into <remote>/<base>`.
- [ ] AC8: `tidy.sh` still runs exactly one fetch, `git fetch --quiet <remote>`, and never fetches by sha. A reviewer checks the diff.

## Docs (same change)
- [ ] AC11: the tidy skill's `--pr-head` bullet and orchestrate prune step 3 say that a `--pr-head` sha missing from the local repo holds the target with `--pr-head <P> is not in the local repo`, and that the person fetches it and runs again.
- [ ] ADR 0018 (from ticket 01) states the missing-P hold and that there is no fetch by sha (D2).

## Done when
- [ ] AC13: no version change in any `plugins/ai-workflow/**/plugin.json`, and no release commit or tag.
- [ ] AC14: `bash tests/tidy/check.sh` prints `all checks passed`.
- [ ] OWASP check: P is passed to git only after the sha regex check, and it is quoted.

## Needs live check
None beyond ticket 01's. This hold is fully covered headless by the unpushed-sha fixture.
