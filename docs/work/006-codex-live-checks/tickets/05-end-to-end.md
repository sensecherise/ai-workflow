# 05 end-to-end: a one-line chore through the Codex orchestrator, with a verify override

**Status:** done (C8 passes after two adapter fixes, 2026-12-15, codex-cli 0.177.4; evidence in ../evidence/C8.md. Left open: the orchestrator committed its chore record on develop then reset it, and overruled verify's high finding)
**Blocked by:** 02, 03, 04
**Covers:** C8. D3, D4, D5. AC1, AC2, AC10, AC11, AC12 (including the wording once all eight are recorded), AC13.

Commands and pass lines are in [spec.md](../spec.md), section C8. Driven headless with `codex exec` and `codex exec resume` (D3). This is the last ticket, so it also closes the doc wording that depends on all eight results.

## Boxes

- [x] Signed in. Shared setup is done, and the plugin is installed from this ticket's worktree with matching version and `cmp`.
- [x] The model setting is written with `model_setting.py plan` / `apply` into the temp `XDG_CONFIG_HOME` only: default A, plus `verify.model=B` and `verify.effort=B`. `resolve codex verify` prints B.
- [x] The throwaway repo is set up through `ai-workflow:setup-project` in a `codex exec` run, with base branch `develop`. Each question is answered by `codex exec resume`.
- [x] The chore run shows the orchestrate skill loaded, `codex_setup.py check` run, `model_setting.py resolve` run, and the model/effort notice given to the person.
- [x] The implement `spawn_agent` carried A. The verify `spawn_agent` carried `model` B and `reasoning_effort` B.
- [x] The verify subagent's rollout shows B, or, where ticket 02 recorded a Codex limit, the guard fired as `harness/codex.md:57` says.
- [x] `README.md` on the chore's branch has `hello`, and verify committed nothing. `evidence/C8.md` is written.
- [x] Each adapter failure is fixed test-first and rerun until it passes, or named as a Codex limit with a guard in the three docs.
- [x] ADR 0008's Codex item 8 (C8) carries a dated result with the Codex version, the plugin version and the worktree commit.
- [x] With all eight recorded: README line 217 ("What is not yet confirmed on Codex…") and the ADR 0008 "Open live checks" intro ("Only the Claude Code checks have run so far") are reworded to the results.
- [x] `tests/codex/check.sh` ends with `0 failed`. No manifest version changed, and no tag or release.

## Needs live check

All of it, headless in the throwaway home. After merge, tidy (not this ticket) reinstalls from GitHub `develop` and reruns C1 and C6 (spec AC14).
