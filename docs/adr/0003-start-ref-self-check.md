# Every stage checks its start ref and resets a fresh worktree to it

Every brief names the ref its stage starts at (`refs/heads/<branch>` and the expected commit). The stage runs `git log --oneline -1` first; if HEAD is elsewhere and the worktree is fresh, it runs `git reset --keep refs/heads/<branch>` and says so in its report, otherwise it asks the orchestrator. We chose a self-check in the stage over asking the person to fix the branch, because a stage started from a proposal card instead of `start_session` loses `source_branch` and is cut from the base branch; the self-check works the same on both paths. The orchestrator still passes `source_branch`; the start ref is the backstop.

**Fresh** means all four hold: a linked worktree (`git rev-parse --path-format=absolute --git-dir --git-common-dir` prints two different lines); its branch is not the base branch; `git merge-base --is-ancestor HEAD refs/heads/<base>` succeeds; and `git status --porcelain --untracked-files=all` prints nothing. So a hand-pasted brief in the main checkout never moves the base branch, and a reset never discards work.

## Known limits

Recorded by 003's verify at a5454f2 and confirmed at 9163445, not fixed:

- **Ignored files.** `git reset --keep` does not guard ignored files, so the reset overwrites an ignored file at a path the start ref tracks. Needs the two refs to disagree on `.gitignore`.
- **Cut from `origin/<base>`.** A worktree cut from `origin/<base>` while local `<base>` is behind fails the ancestor test, so the stage asks instead of resetting. Fails safe.

Source: docs/work/003-dogfood-limits/grill.md decision 2, PR https://github.com/sensecherise/ai-workflow/pull/18.
