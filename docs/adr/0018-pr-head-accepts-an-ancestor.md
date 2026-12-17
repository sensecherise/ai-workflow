# `tidy.sh --pr-head` proves a tip that is an ancestor of the PR head

With `--pr-head P`, `tidy.sh branch` counts a tip T as merged when `git merge-base --is-ancestor T P` succeeds, which also covers T == P. The proof that T is an ancestor of `<remote>/<base>` still comes first and is unchanged. The rule covers every target `merge_proof` checks: each worktree on the branch, the local branch and the remote branch. A tip equal to P keeps the proof `MERGED-BY-PR: <T> equals --pr-head`; a strict ancestor gets `MERGED-BY-PR: <T> is an ancestor of --pr-head <P>`. P is trusted input: the orchestrator and the tidy stage pass it only when the host says the PR is MERGED and gave P as its head (`gh pr view … headRefOid`, `az repos pr show … lastMergeSourceCommit`). So `tidy.sh` makes no check that P is on the remote. It still accepts P only as a full lowercase sha.

We chose this because a squash merge leaves no ancestor link to `<remote>/<base>`, so `--pr-head` was the only proof that could apply, and it needed T to equal P. When the PR stage commits on top of tidy, tidy's tip sits one commit below P, so the tidy branch stayed HELD on all three targets after every such merge. ADR 0006 recorded that as a known limit. Every commit below the PR head went into the squash, so an ancestor of P is as merged as P itself.

## Considered Options

- Keep the rule that the tip must equal P. Dropped: it holds the tidy branch after every squash merge where the PR stage added a commit, which is the case the known limit described.
- Ancestor of P, and P must also be reachable from a remote ref. Dropped: P comes from the host's own MERGED answer, so it is trusted input, and a remote check would only add another way to hold, with no safety the host's answer does not already give.
- When P is not in the local repo, fetch it by sha before the proof. Dropped: holding with a reason that names the missing commit fails safe and keeps `tidy.sh` to its one `git fetch --quiet <remote>`; the person fetches P and runs again.

## Consequences

- ADR 0006's known limit is retired. Its bullet stays as the record, with an `Amended by ADR 0018` line.
- The orchestrate skill's prune step 5 no longer tells the person to expect the tidy branch to stay HELD.
- `tests/tidy/check.sh` builds a squash-merge fixture and checks the ancestor proof on all three targets, the T == P guard, a tip with a commit P lacks (HELD), a remote-only branch, and that the base proof still comes first.
- A `--pr-head` commit missing from the local repo after `tidy.sh`'s one fetch holds each target the base proof does not cover, with `--pr-head <P> is not in the local repo`. There is no fetch by sha: the person fetches P and runs again. A P that is in the repo but is not a commit (an annotated tag would otherwise be peeled to its commit) holds the same targets with `--pr-head <P> is not a commit (<type>)`. A tip proven by the base is still deleted, and a failed fetch still holds every target with `fetch failed, …` first.

Source: docs/work/005-pr-head-ancestor/grill.md decisions 1–3 and spec.md Q1–Q3, PR https://github.com/sensecherise/ai-workflow/pull/9.
