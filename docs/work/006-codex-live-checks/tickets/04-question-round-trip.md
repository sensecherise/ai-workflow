# 04 question-round-trip: a stage's question goes to the orchestrator and the answer comes back

**Status:** open
**Blocked by:** 02, 03
**Covers:** C5 (004 check 11). D3, D4, D5. AC1, AC2, AC9, and AC11–AC12 for C5.

Commands and pass lines are in [spec.md](../spec.md), section C5. The stage needs the core rules (02) and must commit in its worktree (03). Driven headless with `codex exec` and `codex exec resume`. The person runs nothing interactively (D3).

## Boxes

- [ ] Signed in. Shared setup is done, and the plugin is installed from this ticket's worktree with matching version and `cmp`.
- [ ] A stage brief is built from `briefs.md` with the Codex "Asking" block, for feature `900` in worktree `900-t02`, with the `alpha.txt`/`beta.txt` question.
- [ ] C5a: in one `codex exec`, the stage commits a note and ends with the question. The parent relays `beta.txt` with `followup_task`, and `beta.txt` is then committed on `900-t02`.
- [ ] C5b: the first `codex exec` ends with the stage's question, and the note commit is on `900-t02`. The session id is taken from `thread.started`.
- [ ] C5b: `codex exec resume <id>` relays `beta.txt`. `list_agents` no longer lists the stage, so a fresh `spawn_agent` starts from the same brief, with the answer, the note path and the branch tip. `beta.txt` is committed on `900-t02`.
- [ ] `evidence/C5.md` holds both runs.
- [ ] Each adapter failure (`harness/codex.md` "Relaying and follow-ups", or the Asking block) is fixed test-first where a script is involved, otherwise by rerunning live after the wording fix, until it passes. A Codex limit is named with a guard in the three docs.
- [ ] ADR 0008's Codex item 5 (C5) carries a dated result with the Codex version, the plugin version and the worktree commit.
- [ ] `tests/codex/check.sh` ends with `0 failed`. No manifest version changed.

## Needs live check

All of it, headless in the throwaway home.
