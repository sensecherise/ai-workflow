# Harness file: Antigravity CLI

The orchestrate skill and `briefs.md` name a step "from your harness file". On Antigravity CLI (`agy`) this file gives it. The facts behind it are in `docs/work/004-multi-harness/checks-antigravity.md` of the ai-workflow repo in the pre-public history at commit `b73c6f4` (not in this repo; the open live checks are in `docs/adr/0008-subagent-per-stage-reduced-form.md`) (agy 1.0.5, from its own `plugin validate` runs, its binary and Antigravity's docs: most are not yet confirmed by a model run). Each stage runs as an Antigravity subagent.

Antigravity runs the workflow in reduced form (ADR 0008): a stage subagent takes only `inherit`, `flash_lite`, `flash` or `pro` as its model and no effort. The agy session's own model and effort carry the default, and a stage override applies only as far as that allows.

## Harness id and plugin listing

- Harness id for the model setting: `antigravity`.
- Plugin listing: agy installs a plugin into `$HOME/.gemini/config/plugins/<name>/`. ai-workflow's installed version is `version` in `$HOME/.gemini/config/plugins/ai-workflow/plugin.json`. `agy plugin list` names the imported plugins.
- `<plugin folder>` of each plugin:
  - ai-workflow: `$HOME/.gemini/config/plugins/ai-workflow`.
  - mattpocock-skills: `$HOME/.gemini/config/ai-workflow-deps/mattpocock-skills`, else the user skills folder that holds `grill-with-docs/SKILL.md` directly (`$HOME/.gemini/config/skills`, `$HOME/.gemini/antigravity-cli/skills` or `$HOME/.gemini/skills`).
  - pstack: `$HOME/.gemini/config/ai-workflow-deps/pstack/pstack` (a clone of `cursor/plugins`, whose `pstack` folder is the plugin), else `$HOME/.gemini/config/plugins/pstack`, else the user skills folder that holds `poteto-mode/SKILL.md` directly.
  - diagram-design: `$HOME/.gemini/config/ai-workflow-deps/diagram-design`, else the user skills folder that holds `diagram-design/SKILL.md` directly.
- A user skills folder is not a plugin folder: its skills sit one level down, at `<user skills folder>/<skill>/SKILL.md`, and `setup-machine` looks no deeper there.
- The clones in `ai-workflow-deps` load through the `entries` that `setup-machine` adds to `$HOME/.gemini/config/skills.json`.
- Core rules reach a session through the always-on rule `$HOME/.gemini/config/rules/ai-workflow-core.md`, which `setup-machine` writes from the plugin's `rules/core.md`. Antigravity plugins have no dependencies, so `setup-machine` installs the three plugins above.

## Version check

Read `version` from `$HOME/.gemini/config/plugins/ai-workflow/plugin.json` and compare it with the marker's `v<version>`. If they differ, the marker has none, or the file can't be read, ask the orchestrator one question (installed version, marker version, go ahead or rewrite the brief) the way the brief's Asking section says.

## Not top-level

A subagent call started you if your prompt says you run one ai-workflow stage, or your starter handed you a task. With no stage marker, never orchestrate: do only the piece your starter delegated, and stop reading the orchestrate skill.

## Asking the person

agy has no file-sending tool. Before each grill question, give the comparison visual's file path in your message, then ask one plain-text question with its options, your recommendation first. For a stage's question, do the same with the paths it sent.

## Loading skills

agy lists each loaded skill with its path. Whether it shows a plugin skill by its bare name (`diagrams`) or with the plugin prefix (`ai-workflow:diagrams`) is not confirmed yet (Antigravity's docs show bare names; no session has listed skills, checks-antigravity row 16), so look for either form. Read a listed skill's `SKILL.md` in full and follow it, and read each file it names the same way. Antigravity's docs say agy activates a skill itself, without asking the person first; no run has confirmed it yet (checks-antigravity row 3). If agy does ask, the person approves it.

A skill that is not listed is still on disk. In a plugin folder or a clone: `find <plugin folder>/skills -path '*/<skill>/SKILL.md'`. In a user skills folder: `<user skills folder>/<skill>/SKILL.md`. Matt nests skills under a category folder.

A skill whose frontmatter sets `disable-model-invocation: true` is one its author keeps out of model-started sessions. Most pstack skills and some of Matt's set it; check the frontmatter, not a list. Never follow such a skill, and never read its `SKILL.md` or any file in its folder to get around the flag. The orchestrator's Grill section and each stage brief describe that work themselves instead.

Briefs and skills written for Cursor or Claude Code name their tools. They map to agy like this in an ai-workflow stage:

| A brief or skill says | In an ai-workflow stage on Antigravity |
|---|---|
| `Task` or a subagent | `invoke_subagent` |
| A model slug or a role in `pstack-models` | The brief's pin line, as far as a subagent takes it: `flash_lite`, `flash`, `pro` or `inherit`, no effort. ai-workflow writes no pstack role file on Antigravity |
| `readonly` | Tell the subagent in its prompt to change no file |
| `AskQuestion` | A plain-text question |
| `environment: "cloud"`, a worktree per subagent | Not used: give parallel subagents disjoint files in your working folder |

## Model setting

Resolve with:

```
python3 -I "$HOME/.gemini/config/plugins/ai-workflow/skills/model-setting/model_setting.py" resolve antigravity <stage>
```

It prints `model=`, `effort=` and `agent_model=`. On Antigravity `agent_model` is what the stage subagent runs on: the model itself when it is `flash_lite`, `flash` or `pro`, otherwise `inherit`, which is your own session's model and effort. The stage runs on the subagent file `setup-machine` wrote from the setting, `$HOME/.gemini/config/agents/ai-workflow-<stage>.md`, whose `model:` is that `agent_model`.

Guard (reduced form, decision 8):

- Before the first dispatch of a feature, run `python3 -I "$HOME/.gemini/config/plugins/ai-workflow/skills/model-setting/model_setting.py" notes antigravity` and show its `[note]` lines to the person once. Each names a value that will not apply. They are reported, not refused.
- Compare the default model and effort with your own session's. If they differ, tell the person once per feature: stages without a `flash_lite`, `flash` or `pro` model run on your session's model and effort, not the default's. Go on, since decision 8 accepts this.
- No run has yet shown that a subagent honours its file's `model`. If the subagent's report names the model it ran on, compare it after each dispatch. On a mismatch, tell the person what you asked for and what ran, and dispatch nothing more until they answer.

Pre-dispatch check. Before the first dispatch, and again after the person changes the model setting, run:

```
python3 -I "$HOME/.gemini/config/plugins/ai-workflow/skills/setup-machine/antigravity_setup.py" check
```

It exits non-zero while `$HOME/.gemini/config/plugins/ai-workflow` is a symlink out of `plugins/`, while the core rule or a stage subagent file is missing or stale, or while mattpocock-skills, pstack or diagram-design is not found. It runs from the installed copy, so it compares that copy with itself: it can't see the copy at another version than the person's checkout. Only `antigravity_setup.py plan` run from a fresh checkout names an old copy; the Version check above catches a copy replaced in the middle of a task. Show its lines, tell the person to run the `ai-workflow:setup-machine` skill, and dispatch nothing.

For the model-setting skill on Antigravity:

- **Suggestion.** The model and effort this agy session runs on (agy shows them in its status line and `/model`). If you can't tell, ask the person. For a stage override, the only models with an effect are `flash_lite`, `flash` and `pro`.
- **Model check.** Ask the person to confirm the default model is one `agy models` lists, and apply only on their yes. `flash_lite`, `flash` and `pro` need no check.
- **pstack rule.** None on Antigravity. Its place is the stage subagent files: after the setting is written, run `antigravity_setup.py plan`. If it shows changes to `agents/ai-workflow-<stage>.md`, show them and run `apply --plan <digest>` on the person's yes.

## Dispatch

Stamp the marker's `v<version>` with the installed version from the Version check above. Before each dispatch, run that check yourself against the brief you are about to send, since no run has yet shown that a subagent gets the core rule.

Working folder. Antigravity's docs offer a subagent workspace `branch` (its own git worktree), but agy 1.0.5 has not been shown to honour it. So make the worktree yourself:

1. Add `/.ai-workflow-worktrees/` to `.git/info/exclude` once, so the folders stay out of `git status`.
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`. For spec + tickets, `<start branch>` is `<NNN>-grill`, the branch the Grill made. For implement (feature and chore), repro + fix and tidy, it is the base branch. For the docs PR, it is the spec branch.
3. In the brief's Start ref section, add a line: "Your working folder is `<absolute path>`. Run every command there (`cd <path> && …` or `git -C <path> …`) and edit only files under it."

The Grill's own worktree is made the same way, before the first grill question: `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"`. You write and commit the grill records there, never in your own checkout.

Run implement, fix-round and repro + fix stages one at a time, since nothing stops two subagents writing the same file. Verify stays read-only in your own checkout, as its brief says. Tidy and the PR stage get their own folder like any code stage.

Start the stage with `invoke_subagent`, one entry in its `Subagents` list:

| Field | Value |
|---|---|
| `TypeName` | `ai-workflow-<stage>`, with `<stage>` as `resolve` names it |
| `Role` | `<NNN> <stage>` or `<NNN> t<ticket>` |
| `Prompt` | the brief |

Leave `Workspace` unset: the brief names the working folder. Keep the conversation id the result gives, for Relaying. Tell the person which stage is running. The subagent runs in the background; agy tells you when it reports.

Briefs: fill `<model>` and `<effort>` with that stage's `agent_model` and `effort`. A subagent the stage starts takes the model and ignores the effort.

## Relaying and follow-ups

A stage that needs an answer ends with the question as its report, after committing its work and writing a note (see Asking below).

- **A stage's question.** Ask the person. Then send their answer, quoting their words verbatim, with `send_message` to that stage's conversation id. If that fails, start a fresh subagent from the same brief, in the same working folder, with the answer, the note's path and the stage branch's tip as its start ref.
- **Verify's question.** Verify commits nothing and writes no note. Answer it the same way, or start a fresh verify from its brief with the answer.
- **Fix rounds.** Send the findings with `send_message` to the implement stage's conversation id. If that fails, start a fresh subagent from the fix-round brief in the implement stage's working folder.
- **PR stage.** After opening, the PR stage handles CI and review comments itself, as its brief's follow-up line says. Once the merge gate and CI hold, you merge the PR yourself, as the orchestrate skill's Merge the PR says, unless the route shows plain `merge`: wait for CI once with `gh pr checks <n> --watch`, re-read the head, and merge with `--match-head-commit <V>`, the sha verify passed at. The PR stage alone fixes red CI; its push moves the head, so re-verify before merging.
- **Auto-advance.** When a stage reports rather than asks, recheck it and start the next stage on the route straight away, as the orchestrate skill's Auto-advance says: the person's go-ahead on the route covers it. After you merge a PR, start tidy the same way, and after tidy's PR merges, run the prune. After the docs PR merges, never start tidy: run the orchestrate skill's Prune after the docs PR merges, then start the first implement stage the same way. Stop and ask the person in every case the orchestrate skill's Auto-advance lists, and before every release that its Merge the PR names.

## Brief text

`briefs.md` names these blocks. Paste each one where its `<harness: …>` line stands. A verify brief takes Verify asking in place of Asking, since verify never commits.

### Load the playbook

```text
Load <model-invocable skills>. agy lists each loaded skill with its file, by bare name or with
its plugin prefix: read that file in full and follow it. If a skill is not listed, find its
plugin's folder in ai-workflow's `skills/orchestrate/harness/antigravity.md` ("plugin folder"),
call it `<installPath>`, and find the file with `find <installPath>/skills -path '*/NAME/SKILL.md'`,
NAME being the skill's name; when `<installPath>` is a user skills folder, the file is
`<installPath>/NAME/SKILL.md`.
Read each file it names the same way. Never follow a skill whose frontmatter sets
`disable-model-invocation`, and never read its files: this brief gives the steps.
```

### Headless rule

```text
- Never read a working directory outside this repo. Run any headless `agy -p` only in `<tmp>`,
  with `HOME` set to a temp folder, never against your own profile.
```

### Asking

```text
Never ask the person directly. You cannot rely on a reply, so when you need an answer:
1. Commit your work so far on this branch.
2. Write a hand-over note at docs/work/<NNN-slug>/notes/<stage>-<short sha>.md: what is done,
   what is left, and the question. Commit it.
3. End your turn. Your report is the question, with the options, your recommendation first,
   the paths of any files that show the choice, and the note's path.
The orchestrator asks the person and messages you the answer, or starts a fresh subagent at your
branch tip.
```

### Verify asking

```text
Never ask the person directly, and never commit: you share the orchestrator's checkout. You
cannot rely on a reply, so when you need an answer, end your turn. Your report is what you have
checked so far, then the question, with the options, your recommendation first, and the paths of
any files that show the choice. If this session has a shared notes folder, put the same in your
findings note there. The orchestrator asks the person and messages you the answer, or starts a
fresh verify with the answer.
```

### PR follow-up

```text
After opening, watch CI: on a failure, read the failing job's log, fix the cause on this branch and push again. Answer each review comment with a fix or a reply. Never weaken, skip or delete a check to make it pass, never force-push, and never merge.
```

### PR CI

```text
CI is green, or its failures are reported with their logs
```
