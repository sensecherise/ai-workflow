# Harness file: Pi

The orchestrate skill and `briefs.md` name a step "from your harness file". On Pi (the `pi` coding agent) this file gives it. The facts behind it are in `docs/work/008-pi-harness/checks-pi.md` of the ai-workflow repo (Pi 1.10.0, read from Pi's docs, its package and its own runs; `tests/pi/live/run.sh` proves the dispatch, the question round trip and nested stages against a scripted local model, and what still needs a real model is listed there). Each stage runs as its own `pi -p` process.

Pi has no subagent tool, so a stage is a fresh `pi` process that the orchestrator starts through `bash`, with the stage's model and thinking level on its command line. Every model and effort in the setting applies; nothing runs in reduced form.

## Harness id and plugin listing

- Harness id for the model setting: `pi`.
- `<agent dir>` is `$PI_CODING_AGENT_DIR` when it is set, else `~/.pi/agent`.
- Plugin listing: `pi list`. Under `User packages:` it prints each package's source, then on the next line the folder Pi loads it from. ai-workflow is the package whose folder holds a `package.json` with `"name": "ai-workflow"`; for `pi install git:github.com/sensecherise/ai-workflow` that folder is `<agent dir>/git/github.com/sensecherise/ai-workflow`. Its installed version is `version` in that `package.json`. `pi list` shows no version itself.
- `<plugin folder>` of each plugin:
  - ai-workflow: `<package folder>/plugins/ai-workflow`, with `<package folder>` the folder `pi list` prints for it.
  - mattpocock-skills: `<agent dir>/ai-workflow-deps/mattpocock-skills`, else the user skills folder that holds `grill-with-docs/SKILL.md` (`<agent dir>/skills` or `~/.agents/skills`, searched like a plugin folder).
  - pstack: `<agent dir>/ai-workflow-deps/pstack/pstack` (a clone of `cursor/plugins`, whose `pstack` folder is the plugin), else the user skills folder that holds `poteto-mode/SKILL.md`.
  - diagram-design: `<agent dir>/ai-workflow-deps/diagram-design`, else the user skills folder that holds `diagram-design/SKILL.md`.
- The clones in `ai-workflow-deps` load through the paths that `setup-machine` adds to `skills` in `<agent dir>/settings.json`.
- Core rules reach a session through a marked block in `<agent dir>/AGENTS.md`, which `setup-machine` writes from the plugin's `rules/core.md`. Pi loads that file into every session, a `pi -p` stage included. Pi packages have no dependencies on other Pi packages, so `setup-machine` installs the three plugins above.

## Version check

Run `pi list`, take the folder it prints for ai-workflow, and read `version` from that folder's `package.json`. Compare it with the marker's `v<version>`. If they differ, the marker has none, or `pi` won't run, ask the orchestrator one question (installed version, marker version, go ahead or rewrite the brief) the way the brief's Asking section says.

## Not top-level

Every `pi` process the orchestrator or a stage starts runs with `AI_WORKFLOW_PARENT=pi` in its environment. If `printenv AI_WORKFLOW_PARENT` prints anything and your first message has no stage marker, another session started you: never orchestrate. Do only the piece your starter delegated, and stop reading the orchestrate skill.

## Asking the person

Pi has no file-sending tool and no question tool of its own. Before each grill question, give the comparison visual's file path in your message, then ask one plain-text question with its options, your recommendation first. For a stage's question, do the same with the paths it sent.

## Loading skills

Pi lists each loaded skill in your context under `<available_skills>`, by its bare name (`diagrams`, not `ai-workflow:diagrams`), with its description and the `location` of its `SKILL.md`. Read a listed skill's file in full and follow it, and resolve each path it names against that skill's folder. A skill whose name collides with one loaded earlier is dropped with a startup warning; if a skill you need is missing, look for it on disk.

A skill that is not listed is still on disk: `find <plugin folder>/skills -path '*/<skill>/SKILL.md'`. Matt nests skills under a category folder.

A skill whose frontmatter sets `disable-model-invocation: true` is one its author keeps out of model-started sessions. Pi leaves it out of the list; most pstack skills and some of Matt's set it. Never follow such a skill, and never read its `SKILL.md` or any file in its folder to get around the flag. The orchestrator's Grill section and each stage brief describe that work themselves instead.

Briefs and skills written for Cursor or Claude Code name their tools. They map to Pi like this in an ai-workflow stage:

| A brief or skill says | In an ai-workflow stage on Pi |
|---|---|
| `Task` or a subagent | `bash`: `AI_WORKFLOW_PARENT=pi pi -p --no-session --model <model> --thinking <effort> < <prompt file>` in your working folder, with the brief's pin line for the model and effort. Its stdout is the report |
| A model slug or a role in `pstack-models` | The brief's pin line. There is no pstack role file on Pi |
| `readonly: true` | Add `--tools read,grep,find,ls` to that `pi -p`, which leaves it no tool that writes |
| `run_in_background`, parallel subagents | Start each `pi -p` with `&` and `wait` for them in one `bash` call. They share your working folder, so give each disjoint files |
| `environment: "cloud"`, a worktree per subagent | Not available: every process shares your working folder |
| `AskQuestion` | A plain-text question |
| Run another skill (`/name`) | Read its `SKILL.md` as above |

## Model setting

Resolve with:

```
python3 -I "<ai-workflow plugin folder>/skills/model-setting/model_setting.py" resolve pi <stage>
```

It prints `model=`, `effort=` and `agent_model=`. On Pi `agent_model` is the model itself. `effort` is a Pi thinking level (`off`, `minimal`, `low`, `medium`, `high`, `xhigh`, `max`).

Guard. A stage runs on exactly the `--model` and `--thinking` its command line names: it inherits nothing from your session. Two things can still move it:

- `--model` takes a pattern. When it matches models from more than one provider, Pi picks the one with credentials, or stops and asks for `--provider`, which a `pi -p` can't answer. So, before the first dispatch of a route, run `pi --list-models <model>` for each stage's model. Each should list exactly one model; if one lists several, ask the person for the `provider/id` form and change the setting with the model-setting skill. Then send the person one message that names each stage with its model and effort, such as `implement anthropic/claude-sonnet-4-6/high · verify openai/gpt-5.5/medium`. Send it once for the route, not per stage.
- Pi clamps a thinking level to what the model offers, without an error. If `pi --list-models` shows the model takes no thinking, tell the person once per feature that its effort has no effect.

Pre-dispatch check. Before the first dispatch, and again after the person changes the model setting, run:

```
python3 -I "<ai-workflow plugin folder>/skills/setup-machine/pi_setup.py" check
```

It exits non-zero while ai-workflow is not installed for Pi or is installed twice, while the installed copy's version is not this one, while the core-rules block in `<agent dir>/AGENTS.md` is missing or stale, while the model setting has no `pi` section, or while mattpocock-skills, pstack or diagram-design is not found. It runs from the installed copy, so it compares that copy with itself: only `pi_setup.py plan` run from a fresh checkout names an old copy; the Version check above catches a copy replaced in the middle of a task. Show its lines, tell the person to run the `setup-machine` skill, and dispatch nothing.

For the model-setting skill on Pi:

- **Suggestion.** The model and effort this session runs on: Pi's footer shows them, and `defaultProvider`, `defaultModel` and `defaultThinkingLevel` in `<agent dir>/settings.json` hold the startup ones. Offer the model as `<provider>/<model id>`. If you can't tell, ask the person.
- **Model check.** Run `pi --list-models <model>` for each model in the plan. It should list exactly one model, and each effort should be one the model takes. Name any value that does not. Apply such a value only on the person's explicit yes.
- **pstack rule.** None on Pi. Skip the refresh step.

## Dispatch

Stamp the marker's `v<version>` with the installed version from the Version check above. Before each dispatch, run that check yourself against the brief you are about to send, so a marker that doesn't match is caught before the stage starts.

Working folder. Pi has no worktree of its own for a process it doesn't run in. So make the worktree yourself:

1. Add `/.ai-workflow-worktrees/` to `.git/info/exclude` once, so the folders stay out of `git status`.
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`. For spec + tickets, `<start branch>` is `<NNN>-grill`, the branch the Grill made. For implement (feature and chore), repro + fix and tidy, it is the base branch. For the docs PR, it is the spec branch.
3. In the brief's Start ref section, add a line: "Your working folder is `<absolute path>`. Run every command there (`cd <path> && …` or `git -C <path> …`) and edit only files under it."

The Grill's own worktree is made the same way, before the first grill question: `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"`. You write and commit the grill records there, never in your own checkout.

Run implement, fix-round and repro + fix stages one at a time, since nothing stops two processes writing the same file. Verify stays read-only in your own checkout, as its brief says, so its working folder is your repo root. Tidy and the PR stage get their own folder like any code stage.

Start the stage:

1. Write the brief, built from `briefs.md` word for word, to `<repo root>/.ai-workflow-worktrees/.briefs/<id>.md`, with `<id>` as `<NNN>-<stage>` or `<NNN>-t<ticket>`, plus `-2`, `-3` and so on for a later fresh start of the same stage, so a fresh stage never reopens an earlier one's session. That folder sits outside every stage's worktree and is covered by the exclude line above. Never pass a brief on the command line: it would be split and quoted by the shell.
2. Tell the person which stage is running, then start it with `bash` and no timeout:

```
cd "<working folder>" && AI_WORKFLOW_PARENT=pi pi -p --model "<model>" --thinking "<effort>" --session-id "<id>" < "<repo root>/.ai-workflow-worktrees/.briefs/<id>.md"
```

`<model>` and `<effort>` are `model` and `effort` from `resolve` for this stage. Pi runs the stage to its end and prints its final answer, which is the stage's report. The call blocks until then. Pi keeps the session under `<id>` for that working folder, for Relaying. Never add `--no-session`, `--approve`, `--tools`, `--extension` or `--system-prompt`: the stage needs its session kept, the project's own trust decision, every default tool, and Pi's own prompt with the core rules from `AGENTS.md`.

A non-zero exit, or an empty report, is a failed stage: show the person the last lines of its output and dispatch nothing more until they answer.

Briefs: fill `<model>` and `<effort>` with that stage's `model` and `effort`.

## Relaying and follow-ups

A stage that needs an answer ends with the question as its report, after committing its work and writing a note (see Asking below).

- **A stage's question.** Ask the person. Then write "The person answered: <their words, verbatim>" to `<repo root>/.ai-workflow-worktrees/.briefs/<id>-answer-<n>.md` and continue the same session from the same working folder: the start command above with the answer file in place of the brief. `--session-id "<id>"` reopens the stage's session, so it keeps its brief and its work. If that fails, start a fresh stage from the same brief word for word under a new `<id>` such as `<id>-2`, in the same working folder, with the answer, the note's path and the stage branch's tip as its start ref.
- **Verify's question.** Verify commits nothing and writes no note. Answer it the same way, or start a fresh verify from its brief with the answer.
- **Fix rounds.** Write the findings to `<repo root>/.ai-workflow-worktrees/.briefs/<id>-fix-<n>.md` and continue the implement stage's session the same way, from its working folder. If that fails, start a fresh stage from the whole fix-round brief word for word under a new `<id>` such as `<NNN>-fix-round`, in the implement stage's working folder.
- **PR stage.** After opening, the PR stage handles CI and review comments itself, as its brief's follow-up line says. Pi has no Auto-fix. Once the merge gate and CI hold, you merge the PR yourself, as the orchestrate skill's Merge the PR says, unless the route shows plain `merge`: wait for CI once with `gh pr checks <n> --watch`, re-read the head, and merge with `--match-head-commit <V>`, the sha verify passed at. The PR stage alone fixes red CI; its push moves the head, so re-verify before merging.
- **Auto-advance.** When a stage reports rather than asks, recheck it and start the next stage on the route straight away, as the orchestrate skill's Auto-advance says: the person's go-ahead on the route covers it. After you merge a PR, start tidy the same way, and after tidy's PR merges, run the prune. After the docs PR merges, never start tidy: run the orchestrate skill's Prune after the docs PR merges, then start the first implement stage the same way. Stop and ask the person in every case the orchestrate skill's Auto-advance lists, and before every release that its Merge the PR names.

## Brief text

`briefs.md` names these blocks. Paste each one where its `<harness: …>` line stands. A verify brief takes Verify asking in place of Asking, since verify never commits.

### Load the playbook

```text
Load <model-invocable skills>. Pi lists each loaded skill under available_skills by its bare
name, with the location of its SKILL.md: read that file in full and follow it, and resolve each
path it names against that skill's folder. If a skill is not listed, find its plugin's folder in
ai-workflow's `skills/orchestrate/harness/pi.md` ("plugin folder"), call it `<installPath>`, and
find the file with `find <installPath>/skills -path '*/NAME/SKILL.md'`, NAME being the skill's
name; when `<installPath>` is a user skills folder, search it the same way without `/skills`.
Read each file it names the same way. Never follow a skill whose frontmatter sets
`disable-model-invocation`, and never read its files: this brief gives the steps.
```

### Headless rule

```text
- Never read a working directory outside this repo. A subagent you start is
  `AI_WORKFLOW_PARENT=pi pi -p --no-session` in this working folder, as ai-workflow's
  `skills/orchestrate/harness/pi.md` maps it. Run any other headless `pi` only in `<tmp>`, with
  `--agent-dir <dir>` set to a temp folder, never against your own profile.
- Your harness CLI is `pi`. Check the stage marker's version with `pi list` and the `version` in
  the listed ai-workflow folder's `package.json`, never another harness's CLI.
```

### Asking

```text
Never ask the person directly. You cannot wait for a reply, so when you need an answer:
1. Commit your work so far on this branch.
2. Write a hand-over note at docs/work/<NNN-slug>/notes/<stage>-<short sha>.md: what is done,
   what is left, and the question. Commit it.
3. End your turn. Your final answer is the question, with the options, your recommendation
   first, the paths of any files that show the choice, and the note's path.
The orchestrator asks the person and continues this session with the answer, or starts a fresh
stage at your branch tip.
```

### Verify asking

```text
Never ask the person directly, and never commit: you share the orchestrator's checkout. You
cannot wait for a reply, so when you need an answer, end your turn. Your final answer is what you
have checked so far, then the question, with the options, your recommendation first, and the
paths of any files that show the choice. If this session has a shared notes folder, put the same
in your findings note there. The orchestrator asks the person and continues this session with the
answer, or starts a fresh verify with the answer.
```

### PR follow-up

```text
After opening, watch CI: on a failure, read the failing job's log, fix the cause on this branch and push again. Answer each review comment with a fix or a reply. Never weaken, skip or delete a check to make it pass, never force-push, and never merge.
```

### PR CI

```text
CI is green, or its failures are reported with their logs
```
