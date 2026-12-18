---
name: model-setting
description: Show or change the person's per-machine model setting for ai-workflow, the default model and effort per harness plus per-stage overrides, then refresh the pstack rule to match. Use when setup-machine finds no setting, when the orchestrator refuses to dispatch for lack of one, or whenever the person wants a different model or effort.
---

# model-setting

The script does every read and write. You ask the person, show the diff, and get their yes.

`<skill dir>` is the folder of this `SKILL.md`. On Claude Code it is `${CLAUDE_PLUGIN_ROOT}/skills/model-setting`, or the base directory Claude Code shows when this skill loads. On Codex it is the folder of the file Codex's skills list gives for this skill. On Cursor it is `$HOME/.cursor/plugins/local/ai-workflow/skills/model-setting`. On Antigravity CLI it is `$HOME/.gemini/config/plugins/ai-workflow/skills/model-setting`. On Pi it is the folder of the `location` Pi's skills list gives for this skill.

`<harness>` is the harness you run on: `claude-code`, `codex`, `cursor`, `antigravity` or `pi`. Your harness file is `<skill dir>/../orchestrate/harness/<harness>.md`. Its "Model setting" section gives the suggestion, the model check and the pstack rule step for your harness.

```
S="<skill dir>/model_setting.py"
python3 -I "$S" show
python3 -I "$S" resolve <harness> <stage|default>
python3 -I "$S" notes <harness>
python3 -I "$S" plan <harness> --model M --effort E [--override STAGE.FIELD=VALUE ...]
python3 -I "$S" apply <harness> --model M --effort E [--override STAGE.FIELD=VALUE ...] --plan DIGEST
```

The setting is one file per machine, `${XDG_CONFIG_HOME:-$HOME/.config}/ai-workflow/model-setting.json`, mode 0600 in a 0700 folder. It is never under `~/.claude` or in a project. `plan` takes the harness's whole section each time: the default and every override the person wants to keep. It writes nothing and prints a diff and a digest. `apply` writes only if the state still matches the digest and nothing is refused. It backs up a replaced file under `ai-workflow-backups/<UTC stamp>/` beside it, and rolls back on a failure part way. It never writes through a symlinked file or folder.

Values:

- **Model.** Letters, digits and `._:/-[]=`, at most 80 characters. On Claude Code, an alias, such as `sonnet`, or a full id, such as `claude-sonnet-4-6`; `resolve` also prints `agent_model`, the alias the `Agent` tool and pstack take: the model itself when it is an alias, or the word after `claude-` in a full id. On Codex, a model slug, and `agent_model` is the model itself. On Cursor, a model id from the model picker, or a full variant with one parameter, such as `<model>[reasoning=high]`; `agent_model` is the model itself, and `setup-machine` writes `<model>[effort=<effort>]` into each stage's subagent file, or a full variant as is. On Antigravity, `flash_lite`, `flash` or `pro` for a stage subagent, or the model slug the person starts agy on (`agy models` lists them); `agent_model` is the model itself when it is one of those three, otherwise `inherit`, the agy session's own model. On Pi, a model pattern `pi --model` takes, such as `anthropic/claude-sonnet-4-6` or an id `pi --list-models` lists; `agent_model` is the model itself. The script holds no model list, so it accepts a typo such as `sonet`. Step 5 checks each model before anything is saved.
- **Effort.** Claude Code: one of `low`, `medium`, `high`, `xhigh`, `max`. Codex: one of `low`, `medium`, `high`, `xhigh`, `max`, `ultra`; which of them a model takes depends on the model. Cursor: one of `low`, `medium`, `high`, `xhigh`, `extra-high`, `max`, provisional until a live run confirms it; a full variant in the model makes the effort have no effect, and the harness file says so. Antigravity: one of `low`, `medium`, `high`, `xhigh`, `max`, from its docs. Pi: one of `off`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`, its `--thinking` levels; Pi clamps a level to what the model offers.
- **No effect (reduced form).** A harness whose subagents can't take every value saves them anyway. `plan` and `notes <harness>` print one `[note] no effect on <harness>:` line per such value. On Antigravity that is every effort, default or override, and every model other than `flash_lite`, `flash` or `pro`: those stages run as `inherit`, on the agy session's own model and effort. Pi has none: each stage starts as its own `pi` process with its model and effort. Show these lines to the person with the plan, and tell them each value is saved but has no effect.
- **Overrides.** `STAGE.model=...` or `STAGE.effort=...`, for `spec`, `implement`, `verify`, `fix-round`, `pr`, `tidy` or `repro-fix`. A field an override leaves out comes from the default. `grill` can't be overridden: it runs in the orchestrator, on the session's own model.

## Steps

1. Run `show`. Tell the person their current setting, or that they have none.
2. Ask for the default model and effort. As the suggestion, offer the model and effort this session runs on, read as your harness file's "Suggestion" line says. If you can't read either one, offer no suggestion and just ask. Never guess one. A stage session can't run above the orchestrator, so a higher value is ignored. The suggestion is only a suggestion: write it only if the person picks it. Keep the current value when they say keep.
3. Ask whether any stage needs its own model or effort, for example verify at a higher effort, or verify on a different model from the one that wrote the code. Keep current overrides unless the person drops them.
4. Run `plan` with the full section. Show the full output verbatim, the diff included. A `refuse` line names its reason: fix the value with the person and plan again.
5. Check each model in the plan, the default and every override, before you ask for a yes, as your harness file's "Model check" line says.
   - If every model passes, ask for a yes to the plan.
   - If one does not, name it and say what it breaks. Apply only on an explicit yes to keep that value. Otherwise fix the value with them and go back to step 4.
   - If you could not check, say so, then ask for a yes to the plan.
6. On yes, run `apply` with the same arguments and `--plan <digest>`. If it says the state changed, go back to step 4.
7. Refresh the pstack rule, as your harness file's "pstack rule" line says. If it shows a change to `rules/pstack-models.md`, show it verbatim and ask for a yes. On Cursor and Antigravity that line refreshes the stage subagent files instead, the same way. Skip this step when `setup-machine` loaded this skill, since it writes these files itself, and on a harness whose line says to skip it.
8. Tell the person the setting applies to the next dispatch, and that a pstack rule change needs a new session to load.

In a dispatched stage session, send every question to the orchestrator instead of the person, per the core rules.
