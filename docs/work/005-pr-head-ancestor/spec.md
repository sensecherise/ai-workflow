# 005 spec: --pr-head accepts an ancestor of the PR head

Source: [grill.md](grill.md), decisions 1–3 (D1–D3 below). Base branch: `develop`.

## Problem

`tidy.sh branch` deletes a branch's worktrees, its local branch and its remote branch only once it proves the branch's tip is merged. `merge_proof` (`plugins/ai-workflow/skills/tidy/scripts/tidy.sh`, inside `cmd_branch`) accepts two proofs:

1. the tip is an ancestor of `<remote>/<base>`, or
2. the tip equals the `--pr-head` sha.

A squash merge leaves no ancestor link to `<remote>/<base>`, so only proof 2 can apply. When the PR stage commits on top of tidy, tidy's tip T sits one commit below the PR head P. T ≠ P, so the tidy branch stays HELD (`not merged into <remote>/<base>`) on all three targets. ADR 0006 records this as a known limit, and the orchestrate skill's prune step 5 tells the person to expect it.

There is a second gap. If P is not in the local repo, the proof fails silently and the HELD reason says "not merged", which hides the real cause.

## Decisions

### D1. Proof rule: a tip that is an ancestor of `--pr-head` counts as merged

With `--pr-head P`, a tip T counts as merged when `git merge-base --is-ancestor T P` succeeds. That also covers T == P, today's case.

There is no extra check that P is on the remote. The orchestrator passes P only when the host says the PR is MERGED and gives P as its head, so P is trusted input. The ancestor-of-`<remote>/<base>` proof is unchanged.

Visual: [visuals/q1-proof-rule.html](visuals/q1-proof-rule.html).

### D2. A `--pr-head` commit missing from the local repo holds, with a named reason

After tidy.sh's own fetch, P may not be a commit in the local repo. Then every target the proof would cover is HELD, with a reason that names the missing commit, such as `--pr-head <P> is not in the local repo`.

There is no fetch by sha. This fails safe: the person fetches P and runs tidy.sh again. The existing fetch-failed path (HELD on every target with `fetch failed, …`) is unchanged and still comes first.

Visual: [visuals/q2-missing-pr-head.html](visuals/q2-missing-pr-head.html).

**Settled at spec (Q1, the person's answer relayed by the orchestrator, 2026-12-15): the base proof wins.** "Every target the proof would cover" means every target whose tip is not an ancestor of `<remote>/<base>`. Such a target could only be proven by `--pr-head`. A tip that is an ancestor of `<remote>/<base>` is still proven by that ancestry and deleted, whether or not P is present, because P only matters when the base proof fails.

### D3. Scope

The new rule applies wherever `merge_proof` is used today:
- every worktree on the branch;
- the local branch;
- the remote branch.

The proof line says the tip is an ancestor of `--pr-head`, or equals it.

**Settled at spec (Q2, 2026-12-15): two proof strings, plus one HELD reason.** `<T>` and `<P>` are full shas.
- T == P: `MERGED-BY-PR: <T> equals --pr-head`. This is today's string, unchanged.
- T is a strict ancestor of P: `MERGED-BY-PR: <T> is an ancestor of --pr-head <P>`.
- P is missing (D2): the HELD reason is `--pr-head <P> is not in the local repo`.

The same change also updates:
- the `tidy.sh` usage text;
- the `--pr-head` line in the tidy skill;
- the `--pr-head` line in the orchestrate skill's prune step 3;
- the orchestrate skill's prune step 5, dropping its "Known limit … stays HELD" sentence;
- ADR 0006, with an amendment that retires its known limit.

**Settled at spec (Q3, 2026-12-15): a new ADR 0018 retires the known limit.** ADR 0018 cites `docs/work/005-pr-head-ancestor/grill.md` decisions 1–3. ADR 0006 gains an `Amended by ADR 0018: …` line, the same way ADR 0011 amended it (0006 line 13).

Tests go in `tests/tidy/check.sh`, which has no `--pr-head` case yet.

**Settled at spec (ticket split, 2026-12-15): docs land with their code.** There are two tickets, and each one updates the docs for its own behaviour. There is no separate docs ticket. Both tickets ship in the one feature PR.

## Scope

- `plugins/ai-workflow/skills/tidy/scripts/tidy.sh`: `merge_proof`, the P-presence check in `cmd_branch`, and the usage text (line 10, "or equals --pr-head").
- `plugins/ai-workflow/skills/tidy/SKILL.md`, the `--pr-head` bullet in step 10 (line 74).
- `plugins/ai-workflow/skills/orchestrate/SKILL.md`, prune step 3 (line 202) and step 5 (line 204).
- `docs/adr/0006-orchestrator-prunes-stage-worktrees.md`: an `Amended by ADR 0018` line. The known-limit bullet (line 9) stays as the historical record, like the trigger that 0011 amended.
- `docs/adr/0018-pr-head-accepts-an-ancestor.md` (new).
- `tests/tidy/check.sh`, new `--pr-head` cases.

## Non-goals

- **Checking that P is on the remote** (grill option B on Q1). P is trusted input from the host.
- **Fetching P by sha when it is missing** (grill option B on Q2). The person fetches it.
- **Changing the ancestor-of-`<remote>/<base>` proof, or any other HELD rule** (dirty, locked, live process, secret file, refusals, fetch failure).
- **A version bump or release.** None happens in this feature (D3).
- **Changing how the orchestrator or tidy stage gets P** (`gh pr view … headRefOid`, `az repos pr show … lastMergeSourceCommit`).

## Acceptance criteria

Each criterion names its decision. "The squash fixture" means: a bare remote and a clone; branch `feat` pushed; one more commit P added on `feat` (the PR stage's commit) and pushed; `feat`'s content squash-merged into `develop` and pushed; then local `feat` and a worktree on it reset to T = P~1, so the local tip is below P. Where the remote branch is tested at T, the remote `feat` is also pushed back to T with a lease. All cases run in temp folders through `tests/tidy/check.sh`.

| # | Decision | Criterion |
|---|---|---|
| AC1 | D1 | Squash fixture, worktree, local branch and remote branch all at T = P~1, `--pr-head P`. All three print `DELETED` (or `WOULD-DELETE` with `--dry-run`), and each proof is `MERGED-BY-PR: <T> is an ancestor of --pr-head <P>`. |
| AC2 | D1 | T == P, `--pr-head P`, squash merge. The targets print `DELETED`, and the proof is `MERGED-BY-PR: <T> equals --pr-head`. This guards today's case. |
| AC3 | D1 | T not an ancestor of P (a commit on `feat` that P does not contain), `--pr-head P`, squash merge. Every target is HELD as not merged, and nothing is deleted. |
| AC4 | D1, D3 | The ancestor rule covers all three targets: worktree, local branch and remote branch. AC1 shows all three deleted. A case with only the remote branch at T (no local branch) shows `DELETED remote-branch` with the ancestor proof. |
| AC5 | D1 | A tip that is an ancestor of `<remote>/<base>` still prints the `MERGED: … is an ancestor of <remote>/<base>` proof, with or without `--pr-head`. The existing check.sh cases still pass unchanged. |
| AC6 | D2 | P is a well-formed sha that is not a commit in the local repo (made in a second clone and never pushed), `--pr-head P`, squash merge so the base proof fails. The worktree, the local branch and the remote branch each print `HELD` with the reason `--pr-head <P> is not in the local repo`. Nothing is deleted. |
| AC7 | D2 | With P missing, a target that does not exist still prints `ABSENT`. A failed fetch still prints `fetch failed, …` on every target, not the missing-P reason. |
| AC8 | D2 | No `git fetch` by sha. `tidy.sh` runs exactly one fetch, `git fetch --quiet <remote>`, as today. A reviewer checks this by reading the diff. |
| AC9 | D2 (Q1) | P missing, T an ancestor of `<remote>/<base>` (the `--no-ff` fixture `mk`), `--pr-head P`. The base proof wins: the targets print `DELETED` with `MERGED: <T> is an ancestor of <remote>/<base>`, and no line carries the missing-P reason. |
| AC10 | D3 | `tidy.sh --help` usage text says the tip is merged into `<remote>/<base>` or is an ancestor of (or equals) `--pr-head`. It no longer says only "equals --pr-head". |
| AC11 | D3 | `tidy/SKILL.md` and orchestrate prune step 3 describe `--pr-head` as proving a tip that is an ancestor of (or equals) the PR head, and (after ticket 02) say that a `--pr-head` sha missing from the local repo holds the target with `--pr-head <P> is not in the local repo`, so the person fetches it and runs again. Orchestrate prune step 5 no longer has the "Known limit … stays HELD even with `--pr-head`" sentence. The rest of step 5 (HELD stops a target; the open-session hold) is unchanged. |
| AC12 | D3 (Q3) | A new `docs/adr/0018-*.md` retires ADR 0006's known limit and cites `docs/work/005-pr-head-ancestor/grill.md` decisions 1–3. ADR 0006 has an `Amended by ADR 0018: …` line. |
| AC13 | D3 | No version change in any `plugins/ai-workflow/**/plugin.json` (`plugin.json`, `.claude-plugin/`, `.codex-plugin/`, `.cursor-plugin/`), and no release commit or tag. |
| AC14 | D3 | `bash tests/tidy/check.sh` prints `all checks passed`, with the new `--pr-head` cases, and CI's `tidy` step runs it unchanged. |

### Needs live check

- **Real GitHub squash merge (AC1 on a real host).**
  1. Take a real feature PR on GitHub, squash-merged, where the PR stage committed on top of tidy.
  2. Run `gh pr view <url> --json state,headRefOid` and confirm `state` is `MERGED`.
  3. From the orchestrator's top-level checkout, run `bash <tidy.sh> branch --base develop --pr-head <headRefOid> --dry-run <tidy-branch>`.
  4. Expect `WOULD-DELETE` on every worktree, the local branch and the remote branch (if the host kept it), each with the ancestor-of-`--pr-head` proof.
  5. Then run it without `--dry-run` and expect `DELETED` on the same targets.
  The first feature pruned after this ships does this naturally at its prune step.

- **Azure DevOps (not verified here).** The same steps with `az repos pr show --id <n>` (`lastMergeSourceCommit`) as P. This repo has no Azure remote.
