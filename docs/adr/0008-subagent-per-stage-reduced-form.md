# On other harnesses each stage is a subagent, in reduced form where the harness can't honour the setting

ai-workflow runs on Claude Code, Codex, Cursor and Antigravity CLI from one repo. The skills folder is shared. Each harness gets a thin manifest and a harness file beside the orchestrate skill, which says how to dispatch, read the installed version, ask a question and make worktrees there. On Codex, Cursor and Antigravity the orchestrator dispatches each stage as that harness's own subagent, with the brief as its prompt and the resolved model and effort in the subagent's own definition where the harness allows it. A harness that can't give a subagent its own model or effort still runs the workflow in **reduced form**. There the session's own model and effort carry the default, stage overrides apply as far as the harness allows, and the model-setting skill names the values that have no effect. Antigravity is that case: a subagent takes only `inherit`, `flash_lite`, `flash` or `pro`, and no effort. We chose a subagent per stage over a headless second CLI process, where a stage's question would end the run, and over no dispatch, which gives no fresh context and makes stage overrides meaningless. We chose reduced form over a headless dispatch on Antigravity only, which would mean two dispatch shapes to maintain, and over waiting for the harness. The cost: the person can't open or steer a stage there, only read its report.

## Considered Options

- Gemini CLI as the Google harness. Dropped: since 2026-06-18 it no longer serves consumer plans (Google's 2026-05-19 post moves the terminal agent to Antigravity CLI). Copilot CLI and OpenCode are left for later.

## Consequences

- **A stage's question.** Where a subagent can't wait for its starter's answer (Codex, Cursor, Antigravity), it commits its work so far and writes a note. It then ends with the question as its report. The orchestrator asks the person and continues the stage (Codex `followup_task`, Cursor Task `resume`, Antigravity `send_message`), or starts a fresh subagent at that branch's tip. Verify commits nothing, so it only asks.
- **Worktrees.** None of the three gives a subagent its own worktree that the adapters use. So the orchestrator runs `git worktree add` under `.ai-workflow-worktrees/`, names the path in the brief, and runs code stages one at a time.
- **Version check.** Where a subagent may not get the core rules, the orchestrator runs the ADR 0002 check before each dispatch against that harness's plugin listing.
- **Packaging.** Each harness manifest carries the plugin version, and a slice that changes one bumps them all. Antigravity 1.0.5 reads only a root `plugins/ai-workflow/plugin.json`, so that file sits beside the other harnesses' manifest folders.
- Most harness facts behind the adapters were read from each harness's code, binary or docs, not from a model run. The record is `docs/work/004-multi-harness/checks-{codex,cursor,antigravity}.md` in the pre-public history at commit `b73c6f4`, which is not in this repo. The `checks-<harness> row N` comments in `setup-machine/*_setup.py`, `model-setting/model_setting.py` and `tests/cursor/check.sh` cite those files.

## Open live checks

Each needs a signed-in harness, or the desktop app after updating the plugin, in a temp home and a throwaway repo, never the real config folders. The full steps and pass conditions are in `docs/work/004-multi-harness/tickets/0N-*.md` in the pre-public history at `b73c6f4`, under "Needs live check". Record each result here when it runs, and fix the adapter if one fails. Only the Claude Code checks have run so far, results below.

- **Claude Code model setting** (ticket 01; the desktop app after the plugin update). Run 2026-11-27 against installed plugin 0.12.1, orchestrator session on `claude-opus-5-5` at effort `medium`:
  1. **Read-back.** With default opus medium and `verify: {effort: high}`, dispatch one verify. Confirm it runs opus at high, and record whether `get_session` or `list_sessions` reports model and effort.
     *Partly done.* `get_session` reports `model` as a full id (`claude-opus-5-5`) and reports `effort`. Still open: a verify actually running at high. That needs an orchestrator at high effort or above, because `start_session` caps a session's effort at the orchestrator's own (see item 2).
  2. **Silent downgrade.** With the orchestrator on sonnet and the default on opus, the guard tells the person.
     *Open.* It needs a top-level orchestrator on sonnet. Observed meanwhile: `start_session` with effort `high` from a `medium` orchestrator started the session at `medium`. The effort was silently capped, not refused. The read-back guard (effort mismatch) is what catches it.
  3. **No setting.** With the setting file moved aside, the orchestrator stops before dispatch and names the skill.
     *Pass.* With no setting file, `resolve claude-code verify` exits 1 with "no model setting at …; run the ai-workflow:model-setting skill". Orchestrate SKILL.md step 3 stops before the first dispatch.
  4. **Terminal guard.** In plain-terminal `claude`, default `claude-foo-1 medium` is refused before dispatch, and an alias dispatches.
     *Checked against the rule only; the terminal run is still open.* `claude-foo-1` gives `agent_model` `foo`, which is not in the `Agent` tool's `model` enum (`sonnet`, `opus`, `haiku`, `fable`), so the guard refuses. `opus` is in the enum.
  5. **Typo path.** Default `sonet medium`: step 5 names it and asks before saving. Record what `start_session` does with it, and whether the read-back guard stops it.
     *Pass, with a finding.* `plan` accepts `sonet`. Step 5's model check names it, because `sonet` is not in the `Agent` enum, and asks before saving. `start_session` with `model: "sonet"` did not refuse: it started the session on the orchestrator's own model, `claude-opus-5-5`. The read-back guard catches it: family `opus` ≠ `agent_model` `sonet`, so it stops the session. The harness file now says this instead of "refuses an effort above yours".
  6. **Self-delivery.** After the update, run the setting skill once, then confirm the next dispatch carries the resolved values.
     *Pass.* The setting was saved as `claude-code` default opus medium (digest `0e62a35e28e5f7d5`), and `resolve` gave opus/medium/opus for every stage. A dispatch with those values read back `claude-opus-5-5` at `medium`, which matches. The pstack rule refresh after saving would only have rewritten the rule file's header comment, so the orchestrator left the user's rule file unchanged.
- **Codex** (ticket 02; a temp `CODEX_HOME` the person signed into):
  1. Checks 3 and 16: plugin skills are invocable through `codex exec`.
     *Pass.* Run 2026-12-15, `codex-cli 0.177.4`, plugin 0.12.8 installed from the 006 ticket-01 worktree at `d4a0395`. `codex debug prompt-input` lists `ai-workflow:orchestrate`, `ai-workflow:tidy` and `ai-workflow:setup-machine`. A `codex exec` read the cached `skills/tidy/SKILL.md` (a `cat` in the JSONL) and replied `name: tidy` with that path. Codex took the repo's `.claude-plugin/marketplace.json` as a local marketplace as it is. It lists every skill with an empty description. Evidence: `docs/work/006-codex-live-checks/evidence/C1.md`.
  2. Check 5: a `fork_turns: "none"` subagent gets the core rules.
     *Pass.* Run 2026-12-15, `codex-cli 0.177.4`, plugin 0.12.8 installed from the 006 ticket-02 worktree at `05e92f8`. A `spawn_agent` subagent with `fork_turns: "none"` had the `AGENTS.md` core-rules block, `## Secrets` included, in its first input. It quoted the first Secrets sentence word for word, with no tool call. The spec's wording ("quote … your instructions") made the parent refuse as prompt extraction, so the prompt names the rules as the person's own `AGENTS.md`. Found on the way: Codex refuses a `task_name` with a hyphen ("only lowercase letters, digits, and underscores"), so `harness/codex.md` now names stages `<NNN>_<stage>`, with test T1 in `tests/codex/check.sh`. Evidence: `docs/work/006-codex-live-checks/evidence/C2.md`.
  3. Check 8: a subagent runs on its own `model` and `reasoning_effort` (`codex exec --json`).
     *Pass.* Run 2026-12-15, `codex-cli 0.177.4`, plugin 0.12.8 from the 006 ticket-02 worktree at `05e92f8`. The parent ran `gpt-6-luna` at `low`, and `spawn_agent` with `fork_turns: "none"`, `model: "gpt-5.6-luna"`, `reasoning_effort: "medium"` started a subagent whose rollout records `gpt-5.6-luna`/`medium` (`turn_context` `model`/`effort`, and `thread_settings_applied` `thread_settings.model`/`.reasoning_effort`). The parent's rollout records `gpt-6-luna`/`low`. `list_agents` reports only `agent_name` and `agent_status`, so the orchestrator can't read a subagent's model back, and the `harness/codex.md` guard says so. Evidence: `docs/work/006-codex-live-checks/evidence/C3.md`.
  4. Check 10: a stage's commit lands in the named worktree.
  5. Check 11: the question-as-report round trip, with `followup_task` and again after the stage has ended.
  6. Check 7: core rules load once, not twice, after the hook is trusted.
     *Pass, no trust step.* Run 2026-12-15, `codex-cli 0.177.4`, plugin 0.12.8 from the 006 ticket-01 worktree at `d4a0395`. `codex features list` shows `plugin_hooks` at stage `removed`, and Codex listed no ai-workflow hook: no hook event in the JSONL, no `"hook":true` provenance in the rollout, no hook state in `config.toml`. So `hooks/hooks.json` is inert on Codex, and the rules come only from the `AGENTS.md` block. `## Secrets` occurs once in each `codex debug prompt-input` and once in the `codex exec` session's model input. Evidence: `docs/work/006-codex-live-checks/evidence/C6.md`.
  7. A verify with a wrong start ref asks, and commits nothing.
  8. End to end: install, a one-line chore dispatched with a `verify` override, the model shown in the run.
- **Cursor** (ticket 03; the `agent` CLI and the editor):
  1. Whether `agent` loads `~/.cursor/plugins/local/ai-workflow`, or needs `--plugin-dir`. This is the biggest open risk.
  2. In one sitting, checks 3, 4, 5, 8, 9 and 16: bare skill names, core rules in the editor and in `agent` (including the `${CURSOR_PLUGIN_ROOT}` hook path), core rules in a subagent, a subagent's model and effort, `[effort=…]` against `[reasoning=…]`, and `agent -p`.
  3. End to end in both surfaces, and the question-as-report round trip with Task `resume`.
  4. Dependencies 13–15: the clones plus the marketplace pstack. `check` exits 0.
  5. A symlinked local plugin is skipped, and the two accepted symlink cases load.
- **Antigravity** (ticket 04; agy 1.0.5):
  1. `agy plugin validate` and `agy plugin install` land in `~/.gemini/config/plugins/ai-workflow` at the manifest's version. Also check what `agy plugin import claude` converts and drops.
  2. Claude Code's `hooks/` folder (validate reports `hooks: 4 processed`) causes no hook error.
  3. Model runs with `agy -p` for checks 3, 4, 5, 8, 9 and 15: core rules, skills with no approval prompt (bare or `ai-workflow:` names), core rules in a subagent, its `model` (also `flash_lite`), and `agy models` slugs.
  4. Dependencies 12–14: agy lists `grill-with-docs`, `poteto-mode` and `diagram-design` from the `skills.json` entries.
  5. `skills.json` shape: whether an entry may point at a folder of skills, or must list each skill folder.
  6. Skill depth: whether agy lists a skill nested deeper than `<folder>/<skill>/SKILL.md` in a user skills folder.
  7. End to end with `verify: {model: flash, effort: high}`: the effort is reported as no effect, and verify runs on flash. Also the question-as-report round trip with `send_message`.
  8. Claude Code, Codex and the Cursor editor still load ai-workflow from their own manifests at 0.12.0, with the root `plugin.json` present.

## Follow-ups

- `tests/stack-lock/check.sh` prints `33 FAILED` with `LANG=en_US.UTF-8` set, and `ALL PASS` without it (develop `b73c6f4`). It already failed this way before feature 004. It is not part of this decision.

Source: docs/work/004-multi-harness/grill.md decisions 6, 7 and 8 (with its dated flash_lite note) and the orchestrator's "Packaging" item, pre-public PRs 22, 23 and 24.
