# Harness file: Codex

The orchestrate skill and `briefs.md` name a step "from your harness file". On Codex, this file gives it. The facts behind it are in `docs/work/004-multi-harness/checks-codex.md` of the ai-workflow repo in the pre-public history at commit `b73c6f4` (not in this repo; the open live checks are in `docs/adr/0008-subagent-per-stage-reduced-form.md`) (Codex 0.156.1). The live checks in that ADR ran on Codex 0.177.4. Each stage runs as a Codex subagent (`spawn_agent`).

## Harness id and plugin listing

- Harness id for the model setting: `codex`.
- Plugin listing: `codex plugin list --json`. Each entry under `installed` has `pluginId`, `version` and `enabled`. A plugin from a local marketplace also has `source.path`, the marketplace's checkout: never run the plugin's scripts or read its skills from there, only from `<plugin folder>` below (Codex 0.177.4).
- `<plugin folder>` of a plugin `<plugin>@<marketplace>` is `${CODEX_HOME:-$HOME/.codex}/plugins/cache/<marketplace>/<plugin>/<version>`, with `<version>` from that listing.
- Plugin ids: ai-workflow `ai-workflow@ai-workflow`, pstack `pstack@cursor-plugins`, Matt `mattpocock-skills@mattpocock`, diagram-design `diagram-design@diagram-design`.
- Core rules reach a session through a marked block in `${CODEX_HOME:-$HOME/.codex}/AGENTS.md`, which `setup-machine` writes. Codex has no plugin dependencies, so `setup-machine` also installs the three plugins above.

## Version check

Run `codex plugin list --json` and compare the `version` of `ai-workflow@ai-workflow` with the marker's `v<version>`. If they differ, the marker has none, or `codex` won't run, ask the orchestrator one question (installed version, marker version, go ahead or rewrite the brief) the way the brief's Asking section says.

## Not top-level

Codex tells a subagent its task name, such as `/root/004_t02`. A session whose task name is not `/root`, with no stage marker, never orchestrates: do only the piece your starter delegated, and stop reading the orchestrate skill.

## Asking the person

Codex has no file-sending tool. Before each grill question, give the comparison visual's file path in your message, then ask one plain-text question with its options, your recommendation first. Use `request_user_input` instead only when it is in your tools this turn. For a stage's question, do the same with the paths it sent.

## Loading skills

Codex lists each installed plugin's skills in your context as `<plugin>:<skill>`, each with its `SKILL.md` file. Read a listed skill's file in full and follow it, and read each file it names the same way.

A skill that is not in that list is still on disk: `find <plugin folder>/skills -path '*/<skill>/SKILL.md'`. Matt nests skills under a category folder.

A skill whose frontmatter sets `disable-model-invocation: true` is one its author keeps out of model-started sessions. Most pstack skills and some of Matt's set it; check the frontmatter, not a list. Never follow such a skill, and never read its `SKILL.md` or any file in its folder to get around the flag. The orchestrator's Grill section and each stage brief describe that work themselves instead.

Briefs and skills written for Cursor or Claude Code name their tools. On Codex, read them as:

| A brief or skill says | On Codex |
|---|---|
| `Task`, a subagent | `spawn_agent` with `fork_turns: "none"`, `model` and `reasoning_effort` from the brief's pin line, and a self-contained `message` |
| A model slug or a role in `pstack-models` | The brief's pin line. There is no pstack role file on Codex |
| `readonly: true` | Say "do not edit files" in the message, then check `git status` |
| `environment: "cloud"`, a worktree per subagent | Not available: every agent shares your working folder. Give parallel subagents disjoint files |
| `run_in_background` | Subagents run in the background. Call `wait_agent` only when you need the result next |
| `AskQuestion` | The brief's Asking section |
| Run another skill (`/name`) | Read its `SKILL.md` as above |

## Model setting

Resolve with:

```
python3 -I "<ai-workflow plugin folder>/skills/model-setting/model_setting.py" resolve codex <stage>
```

It prints `model=`, `effort=` and `agent_model=`. On Codex `agent_model` is the model itself.

Guard. `spawn_agent` takes `model` and `reasoning_effort` only with `fork_turns` set to `"none"` (or a number); a full-history fork inherits yours. With `fork_turns: "none"` the subagent runs on the model and effort it was given (checked on Codex 0.177.4, ADR 0008). So:

- Before the first `spawn_agent` of a route, run `resolve` for every stage on the route line and send the person one message that names each stage with its model and effort, such as `implement gpt-6-luna/low · verify gpt-5.6-luna/medium`. Send it once for the route, not per stage before each dispatch. `list_agents` reports only each agent's `agent_name` and `agent_status`, not its model or effort, so you can't read them back after a dispatch. Always pass `fork_turns: "none"` with both values, or the stage silently runs on yours.
- Codex does not check an effort before the request. An effort the model does not offer fails at the API, so the model check below matters.

Pre-dispatch check. Before the first dispatch, run:

```
python3 -I "<ai-workflow plugin folder>/skills/setup-machine/codex_setup.py" check
```

It exits non-zero while `ai-workflow@ai-workflow` is missing or disabled, while a second `ai-workflow@*` entry is enabled, while mattpocock-skills, pstack or diagram-design is missing or disabled, or while the core-rules block in `AGENTS.md` is missing or differs from the installed `ai-workflow@ai-workflow` version. Show its lines, tell the person to run the `ai-workflow:setup-machine` skill, and dispatch nothing.

For the model-setting skill on Codex:

- **Suggestion.** The model and effort this session runs on: `model` and `model_reasoning_effort` in `${CODEX_HOME:-$HOME/.codex}/config.toml`. Where either is unset, the first model `codex debug models` lists with `visibility` `list`, and that model's `default_reasoning_level`.
- **Model check.** Run `codex debug models`. Each model in the plan should be a `slug` there, and its effort one of that model's `supported_reasoning_levels`. Name any value that is not. Codex can also use other providers' models, so apply such a value only on the person's explicit yes.
- **pstack rule.** None on Codex. Skip the refresh step.

## Dispatch

Stamp the marker's `v<version>` with the `version` of `ai-workflow@ai-workflow` from `codex plugin list --json`. Before each dispatch, run the version check above yourself against the brief you are about to send, so a marker that doesn't match is caught before the stage starts. A `fork_turns: "none"` subagent does get the core rules from `AGENTS.md` (Codex 0.177.4, ADR 0008). Never send a brief whose marker doesn't match.

Working folder. Every agent shares your working folder, so a code stage cannot get its own worktree from Codex. Make it yourself:

1. Add `/.ai-workflow-worktrees/` to `.git/info/exclude` once, so the folders stay out of `git status`.
2. `git worktree add -b <NNN>-<stage or t<ticket>> "<repo root>/.ai-workflow-worktrees/<same name>" <start branch>`. The folder sits under your workspace root, so the subagent can write its files there. Its commits write to the repo's `.git`, which Codex's `workspace-write` sandbox keeps read-only (Codex 0.177.4, ADR 0008). The guard below covers that. For spec + tickets, `<start branch>` is `<NNN>-grill`, the branch the Grill made. For implement (feature and chore), repro + fix and tidy, it is the base branch. For the docs PR, it is the spec branch.
3. In the brief's Start ref section, add a line: "Your working folder is `<absolute path>`. Run every command there (`cd <path> && …` or `git -C <path> …`) and edit only files under it."

The Grill's own worktree is made the same way, before the first grill question: `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"`. You write and commit the grill records there, never in your own checkout. If it is refused, the guard below applies.

Guard. If step 1 or 2 is refused, the sandbox is keeping `.git` read-only, so no stage could commit. A shell command then says `Operation not permitted`, and `apply_patch` says the patch is rejected as `writing outside of the project`. Dispatch nothing. Tell the person to quit and restart Codex in the project with:

```
gcd=$(git rev-parse --path-format=absolute --git-common-dir) && codex --add-dir "$gcd"
```

The `&&` stops it when the folder is not a git repo, instead of starting Codex with an empty `--add-dir`.

Also say that this makes all of `.git` writable to the session, hooks and config included. Codex keeps `.git` read-only to stop exactly that. A stage, or text injected into one through a file, page or tool output it reads, could then write `.git/hooks/*` or a git config that runs a command, such as `core.hooksPath` or `core.fsmonitor`. That code runs outside the sandbox the next time you or a tool run git in this repo. After the session, check with `git config --local --list` and `ls .git/hooks`, and remove anything you did not put there.

Run implement, fix-round and repro + fix stages one at a time, since nothing stops two subagents writing the same file. Verify stays read-only in your own checkout, as its brief says. Tidy and the PR stage get their own folder like any code stage.

Start the stage with `spawn_agent`:

| Field | Value |
|---|---|
| `task_name` | `<NNN>_<stage>` or `<NNN>_t<ticket>`. Codex refuses any character but lowercase letters, digits and underscores. The branch and its folder keep their hyphens |
| `message` | the brief, built from `briefs.md` word for word: every section of the base template and the stage's variant, with this file's Brief text blocks (Load the playbook, Headless rule, Asking or Verify asking) pasted in whole. Never send a shorter brief of your own (Codex 0.177.4, ADR 0008) |
| `fork_turns` | `"none"` |
| `model` | `model` from `resolve` for this stage |
| `reasoning_effort` | `effort` from `resolve` for this stage |

Then wait for its final answer with `wait_agent`, using long timeouts. Tell the person which stage is running.

Briefs: fill `<model>` and `<effort>` with that stage's `model` and `effort`.

## Relaying and follow-ups

A stage that needs an answer ends with the question as its final answer, after committing its work and writing a note (see Asking below).

- **A stage's question.** Ask the person, then call `list_agents`. If it still lists that stage, send their answer with `followup_task`, quoting their words verbatim. Otherwise start a fresh subagent with `spawn_agent`, in the same working folder, and the same brief word for word: every section, the marker line, Rules and Asking included. A shortened brief loses the stage's rules (Codex 0.177.4, ADR 0008). Change only three things: the Start ref commit becomes the stage branch's tip, Task gains the line "The person answered: <their words, verbatim>", and Read first gains the note's path. Give it a new task name, such as `<NNN>_t<ticket>_2`.
- **Fix rounds.** Call `list_agents`. If it still lists the implement stage, send the findings with `followup_task`. Otherwise start a fresh subagent with `spawn_agent`, in the implement stage's working folder, from the whole fix-round brief word for word: every section, the marker line, Rules and Asking included. A shortened brief loses the stage's rules (Codex 0.177.4, ADR 0008). Give it a new task name, such as `<NNN>_fix_round`.
- **PR stage.** After opening, the PR stage handles CI and review comments itself, as its brief's follow-up line says. Codex has no Auto-fix. Once the merge gate and CI hold, you merge the PR yourself, as the orchestrate skill's Merge the PR says, unless the route shows plain `merge`: wait for CI once with `gh pr checks <n> --watch`, re-read the head, and merge with `--match-head-commit <V>`, the sha verify passed at. The PR stage alone fixes red CI; its push moves the head, so re-verify before merging.
- **Auto-advance.** When a stage's final answer is a report rather than a question, recheck it and start the next stage on the route straight away, as the orchestrate skill's Auto-advance says: the person's go-ahead on the route covers it. After you merge a PR, start tidy the same way, and after tidy's PR merges, run the prune. After the docs PR merges, never start tidy: run the orchestrate skill's Prune after the docs PR merges, then start the first implement stage the same way. Stop and ask the person in every case the orchestrate skill's Auto-advance lists, and before every release that its Merge the PR names.

## Brief text

`briefs.md` names these blocks. Paste each one where its `<harness: …>` line stands. A verify brief takes Verify asking in place of Asking, since verify never commits.

### Load the playbook

```text
Load <model-invocable skills>. Codex lists each installed plugin's skills in your context as
plugin:skill, each with its file: read that file in full and follow it. If a skill is not
listed, run `codex plugin list --json` and take its plugin's `version`. `<installPath>` is
`${CODEX_HOME:-$HOME/.codex}/plugins/cache/`, then the part of the plugin id after `@`, the part
before it and that version, joined by `/`. Find the file with
`find <installPath>/skills -path '*/NAME/SKILL.md'`, NAME being the skill's name.
Read each file it names the same way. Never follow a skill whose frontmatter sets
`disable-model-invocation`, and never read its files: this brief gives the steps.
```

### Headless rule

```text
- Never read a working directory outside this repo. Run any headless `codex exec` with a temp
  `CODEX_HOME` and `-C <tmp>`, never against your own profile.
- Your harness CLI is `codex`. Check the stage marker's version with `codex plugin list --json`,
  never another harness's CLI.
```

### Asking

```text
Never ask the person directly. You cannot wait for a reply, so when you need an answer:
1. Commit your work so far on this branch.
2. Write a hand-over note at docs/work/<NNN-slug>/notes/<stage>-<short sha>.md: what is done,
   what is left, and the question. Commit it.
3. End your turn. Your final answer is the question, with the options, your recommendation
   first, the paths of any files that show the choice, and the note's path. Put it there, not
   in a `send_message`: a message ends the orchestrator's wait and your turn is cut off.
The orchestrator asks the person and continues you, or starts a fresh subagent at your branch tip.
```

### Verify asking

```text
Never ask the person directly, and never commit: you share the orchestrator's checkout. You
cannot wait for a reply, so when you need an answer, end your turn. Your final answer is what you
have checked so far, then the question, with the options, your recommendation first, and the
paths of any files that show the choice. Put it there, not in a `send_message`: a message ends
the orchestrator's wait and your turn is cut off. If this session has a shared notes folder, put the same
in your findings note there. The orchestrator asks the person and starts a fresh verify with the
answer.
```

### PR follow-up

```text
After opening, watch CI: on a failure, read the failing job's log, fix the cause on this branch and push again. Answer each review comment with a fix or a reply. Never weaken, skip or delete a check to make it pass, never force-push, and never merge.
```

### PR CI

```text
CI is green, or its failures are reported with their logs
```
