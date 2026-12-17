# Harness file: Claude Code

The orchestrate skill and `briefs.md` name a step "from your harness file". On Claude Code, this file gives it. Every other harness has its own file beside this one.

## Harness id and plugin listing

- Harness id for the model setting: `claude-code`.
- Plugin listing: `claude plugin list --json`. Each plugin has `id`, `version` and `installPath`.
- `<installPath>` of a plugin is its `installPath` in that listing.
- Plugin ids: ai-workflow `ai-workflow@ai-workflow`, pstack `pstack@cursor-plugins`, Matt `mattpocock-skills@claude-plugins-official`, diagram-design `diagram-design@diagram-design`.
- Skills-only install: the listing has no `ai-workflow@*` entry enabled outside project or local scope (none at all, or only a disabled one, or one enabled only at project or local scope), so ai-workflow came from `npx skills add`. Never read a version or `installPath` from such an entry. Then the ai-workflow `<installPath>/skills` below is the folder that holds this skill's folder (the parent of the base directory Claude Code shows for this skill), the installed ai-workflow version is the `v…` on the first line of `<that folder>/setup-machine/core-rules.md`, and every skill, ai-workflow's and its dependencies', is named without a plugin prefix: in this skill and in every brief, `ai-workflow:tidy` is `tidy` and `diagram-design:diagram-design` is `diagram-design`.

## Version check

Run `claude plugin list --json` and compare the installed `ai-workflow@ai-workflow` version (skills-only install: see Harness id and plugin listing) with the marker's `v<version>`. If they differ, the marker has none, or `claude` won't run, send the orchestrator one question (installed version, marker version, go ahead or rewrite the brief) and wait.

## Not top-level

- The desktop's "You are a session started from another session" context is present. Do not route, grill or dispatch. Tell your starter, with `SendMessage` to its `local_…` id, that only a top-level session orchestrates, so the person should give the task to their own top-level session. Then stop.
- You run as an Agent subagent. Never orchestrate: do only the piece your starter delegated, and stop reading the orchestrate skill.

## Asking the person

Before each grill question, send the comparison visual with `SendUserFile`, then ask with `AskUserQuestion`. For a stage's question, the same: `SendUserFile` for its files, then `AskUserQuestion`.

## Loading skills

The Skill tool refuses a skill whose frontmatter sets `disable-model-invocation: true`, in this session and in every stage session, and its refusal asks you not to copy that skill's workflow. Most pstack skills and some of Matt's set it; check the frontmatter, not a list. Never load such a skill, and never read its `SKILL.md` or any file in its folder by path to get around the flag. The orchestrator's Grill section and each stage brief describe that work themselves instead.

Model-invocable skills load through the Skill tool: Matt `pr`, `grilling` and `domain-modeling`, `diagram-design:diagram-design`, and ai-workflow's own skills (`diagrams`, `pr-flow`, `ui-check`, `contracts`, `tidy`, `shared-stack`). A slash command written into a brief is not expanded, so never rely on one.

## Model setting

`<installPath>` is the `installPath` of `ai-workflow@ai-workflow` (skills-only install: see Harness id and plugin listing). Resolve with:

```
python3 -I "<installPath>/skills/model-setting/model_setting.py" resolve claude-code <stage>
```

It prints `model=`, `effort=` and `agent_model=` (the alias form the `Agent` tool and pstack take).

Guard on the desktop. `start_session` ignores a `model` above yours, starts an unknown model name such as `sonet` on your own model, and silently caps an `effort` above yours to your own instead of refusing it. So a stage can be silently downgraded. Before each dispatch, read your own `model` and `effort` with `get_session` for `"self"`. If the resolved effort is above yours on the ladder `low`, `medium`, `high`, `xhigh`, `max`, or the resolved `agent_model` is not your own model's family, tell the person what the setting names and what you run on, and dispatch only on their go-ahead. After each `start_session`, call `get_session` with the new session's id. It reports `model` (a full id, `claude-<family>-<version>`) and `effort`. They match when the effort is equal and either the model is equal or the id's family equals `agent_model`. On a mismatch, stop that session with `stop_session`, tell the person what you asked for and what started, and dispatch nothing more until they answer. If `get_session` reports no model or effort, tell the person once per feature which model and effort you asked for, and that `start_session` may start it on your own model or cap its effort at your own.

Guard in the terminal fallback. The `Agent` tool's `model` takes only the aliases its schema lists. If `agent_model` is not one of them, do not dispatch: tell the person the terminal fallback takes only those aliases, and to set one with the `ai-workflow:model-setting` skill.

Pre-dispatch check, on a skills-only install only (see Harness id and plugin listing). Before the first dispatch, run `python3 -I "<installPath>/skills/setup-machine/setup_machine.py" plan --core-rules-only`. Its `rules/ai-workflow-core.md` line is `[unchanged]` when the core rules file matches the installed skills. Any other line means the file is missing or from another version, for example after `npx skills update`. So does a non-zero exit with no such line, for example when `claude` is not on PATH. Show that line or the error, tell the person to run the `setup-machine` skill, and dispatch nothing.

For the model-setting skill on Claude Code:

- **Suggestion.** The model and effort this session runs on: on the desktop, the `model` and `effort` that `get_session` reports for `"self"`, otherwise this session's own model id and effort.
- **Model check.** Work out each model's `agent_model`: the model itself when it is an alias, or the word after `claude-` in a full id. Compare it with the `model` values your own `Agent` tool schema offers in this session. A value outside them breaks the terminal fallback, the pstack roles and the model pinned in every stage brief. If this session has no `Agent` tool, say that you could not check the models.
- **pstack rule.** Refresh it after a change: `python3 -I "<skill dir>/../setup-machine/setup_machine.py" plan --rule-only`, then `apply --plan <digest> --rule-only` on yes.

## Dispatch

Stamp the marker's `v<version>` with the `version` of `ai-workflow@ai-workflow` from `claude plugin list --json` (skills-only install: see Harness id and plugin listing), the installed copy the stage checks against, never the repo's `plugin.json`.

Desktop, with `mcp__ccd_session__start_session`:

| Parameter | Value |
|---|---|
| `initiation` | `"user_asked"`, only after the person's go-ahead on the route. |
| `context` | `"fresh"` |
| `prompt` | the brief |
| `background` | 80 characters or more: the goal, the decisions so far, how this stage fits the route |
| `model` | `model` from `resolve` for this stage |
| `effort` | `effort` from `resolve` for this stage |
| `use_worktree` | `true` for every stage that writes. `false` for verify: it is read-only and shares your checkout. |
| `source_branch` | spec + tickets: the `<NNN>-grill` branch the Grill made. Implement (feature and chore), repro + fix, tidy: the base branch. PR: the branch of the last code stage (the fix-round branch when a fresh fix-round session ran). Docs PR: the spec branch. Verify: omit, and name that same branch in its brief. |
| `branch_name` | `<NNN>-<stage>` or `<NNN>-t<ticket>` |
| `title`, `name` | a title under 60 characters, and a short `name` such as `001-t05-implement` |

The PR stage opens its PR from its own branch, which starts at the last code stage's tip, or, for the docs PR, at the spec branch's tip.

The grill runs in your own worktree, not a stage's. Before Grill step 1, add `/.ai-workflow-worktrees/` to `.git/info/exclude` once, then run `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"` with Bash. You write and commit the grill records there, never in your own checkout, and spec + tickets' `source_branch` is that branch.

Every brief names its start ref in its Start ref section, even when you pass `source_branch`. The start ref is the same branch as that stage's `source_branch` (verify: the branch it reviews). Keep passing `source_branch`; the start ref is the backstop when a dispatch falls back to a proposal card, which drops `source_branch` and cuts the worktree from the base branch. Known limits: the reset overwrites an ignored file at a path the start ref tracks, and a worktree cut from `origin/<base>` while local `<base>` is behind counts as not fresh, so the stage asks.

Terminal fallback, when there is no `start_session` tool: `Agent` with `model` set to `agent_model` and `effort` set to `effort` from `resolve` for this stage, `isolation: "worktree"`, and the same brief. An `Agent` subagent never gets the core rules, so it can't check the version itself. Before each `Agent` dispatch, run `claude plugin list --json` and compare the installed `ai-workflow@ai-workflow` version (skills-only install: see Harness id and plugin listing) with the marker's `v<version>` in the brief you are about to send. If they differ or the marker has none, rebuild the brief from the current `briefs.md` and stamp it again, or ask the person. Never send a brief whose marker doesn't match.

Refused start. On the desktop, the app refuses `start_session` on a turn that a stage's message started (a `SendMessage` from a stage session, a subagent hand-back) or that an automated event started (a background command finishing, such as `gh pr checks <n> --watch`, or a side-sessions event). Its refusal says to start sessions only on the user's own words. Auto-advance still holds: the person's go-ahead on the route covers the stage. So when `start_session` is refused for that reason, dispatch the same stage as an `Agent` subagent with the same brief: `model` set to `agent_model` and `effort` set to `effort` from `resolve` for this stage, `isolation: "worktree"` for every stage that writes, and no isolation for verify, which stays read-only in your checkout. First make the same version check as the terminal fallback, and keep its alias guard. Note the worktree branch the `Agent` result names: the prune after tidy, and the prune after the docs PR, build their lists from your dispatches. Fix rounds sent with `SendMessage` to a live implement session are unaffected, since they start nothing. A refusal for any other reason goes to the person.

Never start a session, with `start_session` or `Agent`, to orchestrate.

Briefs: fill `<model>` and `<effort>` with that stage's `agent_model` and `effort`. On desktop, the app tells each session you start its parent's `local_…` id, so the brief's asking rule points there. In the terminal fallback, a subagent reaches you as `main`.

## Relaying and follow-ups

- **A stage's question.** Relay the person's answer to that session's `local_…` id with `SendMessage`, quoting their words verbatim.
- **Fix rounds.** Send the findings with `SendMessage` to the implement session that already holds the context, by its `local_…` id. If that session is gone, start a fresh one from the fix-round brief with `source_branch` set to the implement branch. If that start is refused (see Refused start in Dispatch), use the `Agent` fallback there.
- **PR stage.** After opening, the PR stage handles CI and review comments itself, as its brief's follow-up line says, or hands them to the desktop Auto-fix. You merge once the merge gate and CI hold, as the orchestrate skill's Merge the PR says, unless the route shows plain `merge`: after the CI wait, re-read the head and merge with `--match-head-commit <V>`, the sha verify passed at. The PR stage, or the desktop Auto-fix it hands CI to, is the one writer that fixes red CI; its push moves the head, so re-verify before merging. Run `gh pr checks <n> --watch` in the background, since it can run past two minutes; its exit wakes you on an automated turn, so the dispatch after the merge usually goes through Refused start: tidy, or, after the docs PR, never tidy but the prune after the docs PR and then the first implement stage.

## Brief text

`briefs.md` names these blocks. Paste each one where its `<harness: …>` line stands. A verify brief takes Verify asking in place of Asking, since verify never commits.

### Load the playbook

```text
Load <model-invocable skills> with the Skill tool. Never load a skill whose frontmatter sets
`disable-model-invocation`, and never read its files by path: this brief gives the steps.
A slash command written here would not expand.
```

### Headless rule

```text
- Never read a working directory outside this repo, even one the user settings attach. In a
  headless `claude -p` run, block each attached directory with a deny rule
  (`--settings '{"permissions":{"deny":["Read(//<dir>/**)"]}}'`) and check the log for reads there.
```

### Asking

```text
Never ask the person directly: no AskUserQuestion, approval prompts or wrap-up questions. Send
each question to the orchestrator with SendMessage (to: the `local_…` id of the session that
started you, or "main" if you are a subagent), with the options, your recommendation first, and
the paths of any files that show the choice. Then end your turn idle and wait for the relayed
answer.
```

### Verify asking

```text
Never ask the person directly: no AskUserQuestion, approval prompts or wrap-up questions. Send
each question to the orchestrator with SendMessage (to: the `local_…` id of the session that
started you, or "main" if you are a subagent), with the options, your recommendation first, and
the paths of any files that show the choice. Then end your turn idle and wait for the relayed
answer.
```

### PR follow-up

```text
After opening, watch CI: on a failure, read the failing job's log, fix the cause on this branch and push again. Answer each review comment with a fix or a reply. Never weaken, skip or delete a check to make it pass, never force-push, and never merge. Or hand both to the desktop Auto-fix.
```

### PR CI

```text
CI is green, or handed to Auto-fix
```
