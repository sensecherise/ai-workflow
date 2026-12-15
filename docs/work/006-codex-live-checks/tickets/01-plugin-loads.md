# 01 plugin-loads: the plugin's skills and core rules load in Codex

**Status:** done (2026-12-15, codex-cli 0.177.4; evidence in ../evidence/C1.md and C6.md)
**Blocked by:** none
**Covers:** the shared setup, C1 (004 checks 3 and 16), C6 (004 check 7). D1, D2, D4, D5. AC1–AC4, and AC11–AC12 for C1 and C6.

Every later ticket depends on this one: if Codex can't load the plugin, nothing else can run. Commands and pass lines are in [spec.md](../spec.md), sections "Shared setup for every live run", C1 and C6.

## Boxes

- [x] The throwaway home is signed in: `CODEX_HOME=~/.ai-workflow-codex-live codex login status` exits 0 and reports a login. If it doesn't, ask the orchestrator, and never read `auth.json`.
- [x] Shared setup is done in a temp `LIVE` folder, with `CODEX_HOME` set to the throwaway home and `XDG_CONFIG_HOME` under `LIVE`. `codex --version` is recorded.
- [x] `codex plugin marketplace add "<WT>"` and `codex plugin add ai-workflow@ai-workflow` succeed. If Codex refuses the repo's `.claude-plugin/marketplace.json` as a local marketplace, that's an adapter bug: write a failing case in `tests/codex/check.sh` first, then add the marketplace file Codex reads.
- [x] `codex plugin list --json` shows `ai-workflow@ai-workflow` enabled, at the worktree's manifest version. `cmp` of the cached `rules/core.md` against the worktree's copy shows no difference.
- [x] `codex_setup.py plan` / `apply --plan <digest>` / `check`, run from the cached plugin folder, ends with `check` exiting 0.
- [x] C1 meets its pass line in spec.md, and `evidence/C1.md` is written.
- [x] C6 step 1: whether Codex lists the ai-workflow hook at all is recorded in `evidence/C6.md`, with where it looked.
- [x] C6: if the hook is listed, ask the orchestrator and wait for the person's one interactive trust in the throwaway home. Never use `--dangerously-bypass-hook-trust`. If it isn't listed, write "no trust step" in the evidence.
- [x] C6: `## Secrets` occurs exactly once in each prompt input and each run's first model input.
- [x] (No check failed, so nothing needed a fix or a named limit.) Each failure is either fixed test-first (a new case in `tests/codex/check.sh` fails before the fix and passes after, then the check is rerun until it passes) or named as a Codex limit in README "On Codex", ADR 0008 and `harness/codex.md`, with a guard.
- [x] ADR 0008's Codex items 1 (C1) and 6 (C6) each carry a dated result with the Codex version, the plugin version and the worktree commit.
- [x] `tests/codex/check.sh` ends with `0 failed`.
- [x] No manifest version changed. The evidence holds no `auth.json` content and no run against `~/.codex`.

## Needs live check

All of it. The steps are in spec.md. The person is needed only for the sign-in, and for C6's hook trust if the hook turns out to be listed.
