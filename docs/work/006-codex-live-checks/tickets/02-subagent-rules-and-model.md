# 02 subagent-rules-and-model: a subagent gets the core rules and its own model and effort

**Status:** open
**Blocked by:** 01
**Covers:** C2 (004 check 5), C3 (004 check 8). D4, D5. AC1, AC2, AC5, AC6, and AC11–AC12 for C2 and C3.

Commands and pass lines are in [spec.md](../spec.md), sections C2 and C3. Start with the shared setup. The sign-in and install boxes from ticket 01 repeat here against this ticket's worktree.

## Boxes

- [ ] Signed in (`codex login status` with `CODEX_HOME` set to the throwaway home). Shared setup is done, and the plugin is installed from this ticket's worktree with matching version and `cmp`.
- [ ] C2: the `c2-probe` subagent's rollout holds `## Secrets`, and its answer quotes the first Secrets sentence with no file read or shell command. `evidence/C2.md` is written.
- [ ] C3: two model/effort pairs, A and B, are picked from `codex debug models` and recorded.
- [ ] C3: the subagent's rollout records model B and effort B, and the parent's records A. The JSON field names that carry them are recorded in `evidence/C3.md`.
- [ ] C3: whether `list_agents` reports a subagent's model and effort, and under which fields, is recorded. The guard at `harness/codex.md:57` is checked against that.
- [ ] If C3 fails because Codex ignores the subagent's model or effort: it is named as a Codex limit in README "On Codex", ADR 0008 and `harness/codex.md`, and the guard at `harness/codex.md:55–57` is checked to tell the person.
- [ ] If C3 passes: `harness/codex.md:55` "not confirmed yet", `:57` "has not yet been shown" and README line 240 "has not yet been shown" are reworded to the result.
- [ ] Each adapter failure is fixed test-first, with a case in `tests/codex/check.sh`, and the check is rerun until it passes.
- [ ] ADR 0008's Codex items 2 (C2) and 3 (C3) each carry a dated result with the Codex version, the plugin version and the worktree commit.
- [ ] `tests/codex/check.sh` ends with `0 failed`. No manifest version changed.

## Needs live check

All of it, in the throwaway home. Unknown until the run: the field names for a thread's model and effort.
