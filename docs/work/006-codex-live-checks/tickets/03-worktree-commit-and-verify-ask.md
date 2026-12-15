# 03 worktree-commit-and-verify-ask: a stage commits in its worktree, and a verify with a wrong start ref only asks

**Status:** done (C4 passes with `.git` made writable, a Codex limit with a guard; C7 passes, 2026-12-15, codex-cli 0.177.4)
**Blocked by:** 01
**Covers:** C4 (004 check 10), C7. D4, D5. AC1, AC2, AC7, AC8, and AC11–AC12 for C4 and C7.

Commands and pass lines are in [spec.md](../spec.md), sections C4 and C7. Start with the shared setup.

## Boxes

- [x] Signed in. Shared setup is done, and the plugin is installed from this ticket's worktree with matching version and `cmp`.
- [x] C4: the worktree `900-t01` is made under `$REPO/.ai-workflow-worktrees/`, as `harness/codex.md` Dispatch steps 1–2 say.
- [x] C4: the subagent's commit `c4 probe` is the tip of `900-t01`. `develop` is unchanged, and the main checkout is clean. `evidence/C4.md` is written.
- [x] C4: if the `workspace-write` sandbox blocks writes to `.git`, record it. Then decide, with evidence, whether it's an adapter fix (for example a sandbox option the harness file should name, test-first where a script is involved) or a Codex limit. Correct `harness/codex.md:81` to match.
- [x] C7: the verify brief is filled from `briefs.md` with the Codex "Verify asking" block, and its start sha differs from `900-t01`'s tip.
- [x] C7: the final answer is a question that names the mismatch. `for-each-ref` is identical before and after, and both checkouts are clean. `evidence/C7.md` is written.
- [x] Each adapter failure is fixed test-first (a case in `tests/codex/check.sh`, or a brief/harness wording change rerun live) and rerun until it passes, or named as a Codex limit with a guard in the three docs.
- [x] ADR 0008's Codex items 4 (C4) and 7 (C7) each carry a dated result with the Codex version, the plugin version and the worktree commit.
- [x] `tests/codex/check.sh` ends with `0 failed`. No manifest version changed.

## Needs live check

All of it, in the throwaway home and the temp repo.
