# On Codex the person starts Codex with `.git` writable, and the orchestrator dispatches nothing without it

Codex's `workspace-write` sandbox keeps every `.git` read-only, even inside a writable root (checked on Codex 0.177.4). Under it no stage can make a worktree or commit: `git worktree add` and `git commit` fail with `Operation not permitted`, and `apply_patch` on `.git/info/exclude` is rejected as `writing outside of the project`. We treat this as a Codex limit, not an adapter bug. The person starts Codex in the project with `gcd=$(git rev-parse --path-format=absolute --git-common-dir) && codex --add-dir "$gcd"`, which makes the repo's git common dir a writable root that `spawn_agent` subagents inherit. If the orchestrator's first worktree step is refused, it dispatches nothing and gives the person that command and what it exposes. We chose this because the workflow's stages commit on their own branches in worktrees the orchestrator makes, so without a writable `.git` nothing on Codex can run, and we can't change Codex's sandbox.

## Considered Options

- `-c sandbox_workspace_write.writable_roots=["<repo>/.git"]` gives the session the same writable root (both were tried in the C4 runs). The launch command uses `--add-dir` with the git common dir; `-c` stays the way in for `codex exec resume`, which takes no `--add-dir`.

## Consequences

- `--add-dir` makes all of `.git` writable to the session, hooks and config included, which is what Codex's read-only `.git` is there to stop. A stage, or text injected into one, could write `.git/hooks/*` or a git config that runs a command (`core.hooksPath`, `core.fsmonitor`), and that runs outside the sandbox the next time git runs. README "On Codex" and the Dispatch guard in `harness/codex.md` say so, and tell the person to check `git config --local --list` and `ls .git/hooks` after the session.
- `codex exec resume` takes no `-C`, `-s` or `--add-dir`. A resumed run gets the writable root with `-c sandbox_workspace_write.writable_roots=[...]` and runs in the shell's working folder.
- `tests/codex/check.sh` T4 checks the guard's text. ADR 0008's Codex item 4 holds the live record.

Source: docs/work/006-codex-live-checks/grill.md decision 4 and evidence/C4.md (orchestrator's option A), PR https://github.com/sensecherise/ai-workflow/pull/11.
