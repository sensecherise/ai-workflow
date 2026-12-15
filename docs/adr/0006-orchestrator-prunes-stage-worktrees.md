# The orchestrator prunes a feature's stage branches after tidy's PR merges

A stage session cannot delete the worktree it runs in, and tidy cannot delete its own branch or the branches of stages still open. So after the person says tidy's PR is merged, the orchestrator runs `tidy.sh branch --base <base> --dry-run <branch>` and then without `--dry-run`, from its own top-level checkout, for every branch it dispatched for the feature, including the tidy branch and the PR stage that opened tidy's PR. It builds the list from its own dispatches, never from a report; a branch already gone prints `ABSENT`. We chose the orchestrator over leaving them to the next feature's tidy because stale worktrees otherwise sit around until then, and `tidy.sh` still does every removal, so each still needs a clean worktree and a merge-proven branch. A HELD line goes to the person, never worked around.

## Consequences

- `tidy.sh` is located via the ai-workflow `installPath` from `claude plugin list --json`.
- Tidy briefs no longer carry "the previous tidy run's branch".
- Known limit: on a squash merge where the PR stage added a commit on top of tidy, the tidy branch stays HELD even with `--pr-head`, because only the PR head equals that sha. Fails safe: the person decides.

Source: docs/work/003-dogfood-limits/grill.md decision 5, pre-public PR 18.

Amended by ADR 0011: the prune now follows the orchestrator's own merge of tidy's PR, or the person saying it is merged when they merge.

Amended by ADR 0018: `--pr-head` now proves a tip that is an ancestor of the PR head, so the known limit above is retired; a tidy branch below a PR stage commit is pruned after a squash merge.
