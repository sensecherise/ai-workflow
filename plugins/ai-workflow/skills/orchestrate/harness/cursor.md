# Harness file: Cursor

The orchestrate skill and `briefs.md` name a step "from your harness file". On Cursor, in the editor and in the `agent` CLI, this file gives it. The facts behind it are in `docs/work/004-multi-harness/checks-cursor.md` of the ai-workflow repo in the pre-public history at commit `b73c6f4` (not in this repo; the open live checks are in `docs/adr/0008-subagent-per-stage-reduced-form.md`) (Cursor 3.10.17, read from its own code: most are not yet confirmed by a run). Each stage runs as a Cursor subagent, started with the Task tool.

## Harness id and plugin listing

- Harness id for the model setting: `cursor`.
- Plugin listing: Cursor has no plugin-list command. ai-workflow is the local plugin at `$HOME/.cursor/plugins/local/ai-workflow`, and its installed version is `version` in that folder's `.cursor-plugin/plugin.json`.
- `<plugin folder>` of each plugin:
  - ai-workflow: `$HOME/.cursor/plugins/local/ai-workflow`.
  - mattpocock-skills: `$HOME/.cursor/plugins/local/mattpocock-skills`, else the user skills folder that holds `grill-with-docs` (`$HOME/.agents/skills` or `$HOME/.cursor/skills`).
  - pstack: the folder under `$HOME/.cursor/plugins/cache/` named `<marketplace>/pstack/<version>` that holds a `.cache-complete` file, else the user skills folder that holds `poteto-mode` (`$HOME/.agents/skills` or `$HOME/.cursor/skills`). A copy in `$HOME/.cursor/plugins/local/pstack` does not count: pstack loads from Cursor's marketplace only (checks-cursor row 14).
  - diagram-design: `$HOME/.cursor/plugins/local/diagram-design`.
- A folder in `$HOME/.cursor/plugins/local/` that is a symlink pointing outside that folder does not count either: Cursor skips it (checks-cursor row 1).
- Core rules reach a session through ai-workflow's own `sessionStart` hook (`hooks/hooks-cursor.json`). Cursor plugins have no dependencies, so `setup-machine` installs the three plugins above.

## Version check

Read `version` from `$HOME/.cursor/plugins/local/ai-workflow/.cursor-plugin/plugin.json` and compare it with the marker's `v<version>`. If they differ, the marker has none, or the file can't be read, ask the orchestrator one question (installed version, marker version, go ahead or rewrite the brief) the way the brief's Asking section says.

## Not top-level

A Task started you if your system prompt says you run one ai-workflow stage, or your starter handed you a task. With no stage marker, never orchestrate: do only the piece your starter delegated, and stop reading the orchestrate skill.

## Asking the person

Cursor has no file-sending tool. Before each grill question, give the comparison visual's file path in your message, then ask one plain-text question with its options, your recommendation first. Use `AskQuestion` instead only when it is in your tools this turn. For a stage's question, do the same with the paths it sent.

## Loading skills

Cursor lists the skills of each plugin it loaded by their bare name, without a `<plugin>:` prefix: ai-workflow's `diagrams`, not `ai-workflow:diagrams`. Read a listed skill's `SKILL.md` in full and follow it, and read each file it names the same way.

A skill that is not listed is still on disk: `find <plugin folder>/skills -path '*/<skill>/SKILL.md'`. Matt nests skills under a category folder.

A skill whose frontmatter sets `disable-model-invocation: true` is one its author keeps out of model-started sessions. Most pstack skills and some of Matt's set it; check the frontmatter, not a list. Never follow such a skill, and never read its `SKILL.md` or any file in its folder to get around the flag. The orchestrator's Grill section and each stage brief describe that work themselves instead.

Briefs and skills written for Cursor name `Task`, `readonly` and `AskQuestion`, which are Cursor's own. Two differ in this workflow:

| A brief or skill says | In an ai-workflow stage on Cursor |
|---|---|
| A model slug or a role in `pstack-models` | The brief's pin line. ai-workflow writes no pstack role file on Cursor |
| `environment: "cloud"`, a worktree per subagent | Not used: give parallel subagents disjoint files in your working folder |

## Model setting

Resolve with:

```
python3 -I "$HOME/.cursor/plugins/local/ai-workflow/skills/model-setting/model_setting.py" resolve cursor <stage>
```

It prints `model=`, `effort=` and `agent_model=`. On Cursor `agent_model` is the model itself. The stage runs on the subagent file `setup-machine` wrote from the setting: `$HOME/.cursor/agents/ai-workflow-<stage>.md`, with `model: <model>[effort=<effort>]`, or the model as is when it already holds a `[...]` variant.

Guard. Cursor reads a subagent file's `model`, but no run has yet shown that the stage runs on it, or that every model takes `effort` as its parameter (some take `reasoning`). So:

- Before the first dispatch of a feature, tell the person once which model and effort each stage will ask for, and that Cursor has not yet been shown to honour a subagent's own model and effort. A value with no effect is reported, not refused (decision 8).
- If the Task result or the subagent's own report names the model it ran on, compare it after each dispatch. On a mismatch, tell the person what you asked for and what ran, and dispatch nothing more until they answer.

Pre-dispatch check. Before the first dispatch, and again after the person changes the model setting, run:

```
python3 -I "$HOME/.cursor/plugins/local/ai-workflow/skills/setup-machine/cursor_setup.py" check
```

It exits non-zero while the copy in `$HOME/.cursor/plugins/local/ai-workflow` is a symlink Cursor skips, while a stage subagent file is missing or differs from the model setting, or while mattpocock-skills, pstack or diagram-design is not found. It runs from that copy, so it can't report the copy missing (the command then fails to start, which also means stop) or at another version than the person's checkout (it compares the copy with itself). Only `cursor_setup.py plan` run from a fresh checkout names an old copy; the Version check above catches a copy replaced in the middle of a task. Show its lines, tell the person to run the `ai-workflow:setup-machine` skill, and dispatch nothing. A `[note]` line never blocks: show it once.

For the model-setting skill on Cursor:

- **Suggestion.** The model and effort this session runs on, as Cursor's model picker shows them. If you can't tell, ask the person to read them from the picker.
- **Model check.** Cursor has no model-list command here. Ask the person to confirm each model in the plan is in their Cursor model picker, and apply only on their yes.
- **pstack rule.** None on Cursor. Its place is the stage subagent files: after the setting is written, run `cursor_setup.py plan`. If it shows changes to `agents/ai-workflow-<stage>.md`, show them and run `apply --plan <digest>` on the person's yes.

## Dispatch

Stamp the marker's `v<version>` with the installed version from the Version check above. Before each dispatch, run that check yourself against the brief you are about to send, since a subagent may not get the core rules.

Working folder. A Task subagent shares your working folder, so a code stage cannot get its own worktree from Cursor. Make it yourself:

1. Add `/.ai-workflow-worktrees/` to `.git/info/exclude` once, so the folders stay out of `git status`.
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`. For spec + tickets, `<start branch>` is `<NNN>-grill`, the branch the Grill made. For implement (feature and chore), repro + fix and tidy, it is the base branch. For the docs PR, it is the spec branch.
3. In the brief's Start ref section, add a line: "Your working folder is `<absolute path>`. Run every command there (`cd <path> && …` or `git -C <path> …`) and edit only files under it."

The Grill's own worktree is made the same way, before the first grill question: `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"`. You write and commit the grill records there, never in your own checkout.

Run implement, fix-round and repro + fix stages one at a time, since nothing stops two subagents writing the same file. Verify stays read-only in your own checkout, as its brief says. Tidy and the PR stage get their own folder like any code stage.

Start the stage with the Task tool:

| Field | Value |
|---|---|
| `subagent_type` | `ai-workflow-<stage>`, with `<stage>` as `resolve` names it |
| `description` | `<NNN> <stage>` or `<NNN> t<ticket>` |
| `prompt` | the brief |

Leave Task's own `model` unset: the subagent file carries it. Keep the agent id the result gives, for Relaying. Tell the person which stage is running.

Briefs: fill `<model>` and `<effort>` with that stage's `model` and `effort`.

## Relaying and follow-ups

A stage that needs an answer ends with the question as its final answer, after committing its work and writing a note (see Asking below).

- **A stage's question.** Ask the person. Then send their answer, quoting their words verbatim, with the Task tool's `resume` set to that stage's agent id. If the resume fails, start a fresh subagent from the same brief, in the same working folder, with the answer, the note's path and the stage branch's tip as its start ref.
- **Verify's question.** Verify commits nothing and writes no note. Resume it the same way, or start a fresh verify from its brief with the answer.
- **Fix rounds.** Send the findings with `resume` to the implement stage's agent id. If that fails, start a fresh subagent from the fix-round brief in the implement stage's working folder.
- **PR stage.** After opening, the PR stage handles CI and review comments itself, as its brief's follow-up line says. Once the merge gate and CI hold, you merge the PR yourself, as the orchestrate skill's Merge the PR says, unless the route shows plain `merge`: wait for CI once with `gh pr checks <n> --watch`, re-read the head, and merge with `--match-head-commit <V>`, the sha verify passed at. The PR stage alone fixes red CI; its push moves the head, so re-verify before merging.
- **Auto-advance.** When a stage's final answer is a report rather than a question, recheck it and start the next stage on the route straight away, as the orchestrate skill's Auto-advance says: the person's go-ahead on the route covers it. After you merge a PR, start tidy the same way, and after tidy's PR merges, run the prune. After the docs PR merges, never start tidy: run the orchestrate skill's Prune after the docs PR merges, then start the first implement stage the same way. Stop and ask the person in every case the orchestrate skill's Auto-advance lists, and before every release that its Merge the PR names.

## Brief text

`briefs.md` names these blocks. Paste each one where its `<harness: …>` line stands. A verify brief takes Verify asking in place of Asking, since verify never commits.

### Load the playbook

```text
Load <model-invocable skills>. Cursor lists the skills of each plugin it loaded by bare name,
each with its file: read that file in full and follow it. If a skill is not listed, find its
plugin's folder in ai-workflow's `skills/orchestrate/harness/cursor.md` ("plugin folder"), call
it `<installPath>`, and find the file with `find <installPath>/skills -path '*/NAME/SKILL.md'`,
NAME being the skill's name.
Read each file it names the same way. Never follow a skill whose frontmatter sets
`disable-model-invocation`, and never read its files: this brief gives the steps.
```

### Headless rule

```text
- Never read a working directory outside this repo. Run any headless `agent -p` only in `<tmp>`,
  with `HOME` set to a temp folder, never against your own profile.
```

### Asking

```text
Never ask the person directly. You cannot wait for a reply, so when you need an answer:
1. Commit your work so far on this branch.
2. Write a hand-over note at docs/work/<NNN-slug>/notes/<stage>-<short sha>.md: what is done,
   what is left, and the question. Commit it.
3. End your turn. Your final answer is the question, with the options, your recommendation
   first, the paths of any files that show the choice, and the note's path.
The orchestrator asks the person and resumes you, or starts a fresh subagent at your branch tip.
```

### Verify asking

```text
Never ask the person directly, and never commit: you share the orchestrator's checkout. You
cannot wait for a reply, so when you need an answer, end your turn. Your final answer is what you
have checked so far, then the question, with the options, your recommendation first, and the
paths of any files that show the choice. If this session has a shared notes folder, put the same
in your findings note there. The orchestrator asks the person and resumes you, or starts a fresh
verify with the answer.
```

### PR follow-up

```text
After opening, watch CI: on a failure, read the failing job's log, fix the cause on this branch and push again. Answer each review comment with a fix or a reply. Never weaken, skip or delete a check to make it pass, never force-push, and never merge.
```

### PR CI

```text
CI is green, or its failures are reported with their logs
```
