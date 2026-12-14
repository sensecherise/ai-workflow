# 005 grill: --pr-head accepts an ancestor of the PR head

Task: `tidy.sh branch` holds the tidy branch after a squash merge when the PR stage added a commit on top of tidy (ADR 0006 known limit). Base branch: `develop`. Route: grill → spec + tickets → implement (test-first) → verify → fix round if needed → PR → merge (auto) → tidy → tidy PR → merge (auto) → prune.

## Decisions

1. **Proof rule.** With `--pr-head P`, a tip T counts as merged when `git merge-base --is-ancestor T P` succeeds (this covers T == P). No extra check that P is on the remote: the orchestrator passes P only when the host says the PR is MERGED and gave P as its head, so P is trusted input. Visual: [visuals/q1-proof-rule.html](visuals/q1-proof-rule.html).
2. **P missing locally.** When the `--pr-head` commit is not in the local repo after tidy.sh's own fetch, every target the proof would cover is HELD with a reason naming the missing commit (such as `--pr-head <P> is not in the local repo`). No fetch by sha. Fail safe: the person fetches it and runs again. Visual: [visuals/q2-missing-pr-head.html](visuals/q2-missing-pr-head.html).
3. **Scope** (settled by the orchestrator, no open choice). The rule applies wherever `merge_proof` is used today: worktrees, the local branch and the remote branch. The proof line says the tip is an ancestor of `--pr-head` (or equals it). In the same change: `tidy.sh` usage text, the `--pr-head` lines in the tidy and orchestrate skills (drop the "Known limit … stays HELD" sentence in the orchestrate skill's prune step 5), and an amendment to ADR 0006 retiring its known limit. Tests go in `tests/tidy/check.sh`, which has no `--pr-head` case yet. No version bump or release in this feature.
