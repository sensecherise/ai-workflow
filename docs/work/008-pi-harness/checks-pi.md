# Pi harness facts and live checks

The facts behind `harness/pi.md`, `setup-machine/pi_setup.py` and the `pi` harness in `model-setting/model_setting.py`. The `checks-pi.md row N` comments in those files cite the rows below.

Pi is the `pi` coding agent, npm package `@earendil-works/pi-coding-agent` (earlier `@mariozechner/pi-coding-agent`, repo `earendil-works/pi`). Every row was read on Pi 1.10.0 (2026-12-11), from its docs and code in the npm package, or from `pi` itself run in a temp agent folder with no model credentials. No row comes from a model run: those are the live checks at the end.

## Facts

| Row | Fact | Source |
|---|---|---|
| 1 | The agent folder is `~/.pi/agent`, or `$PI_CODING_AGENT_DIR`, or `--agent-dir <dir>`, which a `pi` passes on to the processes it starts. | `docs/configuration.md`, `docs/cli.md` |
| 2 | User settings are `<agent dir>/settings.json`. Paths in it resolve from the agent folder; absolute paths and `~` work. | `docs/settings.md` "Resources" |
| 3 | `<agent dir>/AGENTS.md` (or `CLAUDE.md`) loads into every session in every folder, as do `AGENTS.md` and `CLAUDE.md` from the working folder and its parents. Context files load whatever the project-trust decision. | `docs/configuration.md` "Context files", `docs/security.md` |
| 4 | Skills load from `<agent dir>/skills`, `~/.agents/skills`, project `.pi/skills` and `.agents/skills` (trusted only), packages, and `skills` paths in settings, all searched recursively. The system prompt lists each under `<available_skills>` with its bare `name`, `description` and `location`. A skill with `disable-model-invocation: true` is left out of that list. On a name collision the first one found wins, with a warning. | `docs/skills.md`, `dist/core/skills.js` |
| 5 | `pi list` prints `User packages:`, then per package its source on a line indented two spaces and the folder Pi loads it from, indented four. It prints no version. `Project packages:` follows when a project declares any. | run: `pi install <folder>`, `pi install git:github.com/sensecherise/ai-workflow@develop`, then `pi list` |
| 6 | `pi install git:github.com/<owner>/<repo>` clones into `<agent dir>/git/github.com/<owner>/<repo>` and loads what the root `package.json`'s `pi` key names (`pi.skills`, globs allowed); without a `pi` key it loads only the conventional `skills/`, `extensions/`, `prompts/`, `themes/` folders. A local folder loads in place. A Pi package can't pull in another Pi package, and package filters only narrow what a manifest exposes. | `docs/packages.md`; run as in row 5 |
| 7 | None of mattpocock-skills, pstack (`cursor/plugins`) and diagram-design ships a `pi` manifest. `mattpocock/skills` has a `package.json` without one, so a git install would load all of `skills/`, its `deprecated` and `in-progress` folders included. | shallow clones, 2026-12-18 |
| 8 | `pi -p` (`--print`) runs the prompt to the end and writes only the final assistant text to stdout. Piped stdin is prepended to the first prompt, so `pi -p < brief.md` sends the brief as is. `--session-id <id>` opens the working folder's session with that id, or creates it; a second `pi -p --session-id <id>` from the same folder continues it. `--no-session` keeps nothing. `--tools read,grep,find,ls` leaves only those tools. | `docs/cli.md` |
| 9 | `--model` takes an exact id, `provider/id` or a fuzzy match; when several providers match, Pi prefers one with credentials, otherwise it asks for `--provider`. `--thinking` takes `off`, `minimal`, `low`, `medium`, `high`, `xhigh` or `max` and is clamped to what the model offers. `pi --list-models <search>` lists matches. | `docs/cli.md` |
| 10 | The `bash` tool has no default timeout, so a `bash` call that runs a stage waits for it. | `dist/core/tools/bash.js` |
| 11 | A `pi` process gets no permission prompt per tool call. Project trust only gates `.pi/` resources, `.agents/skills` and project packages; a saved decision for a parent folder covers the worktrees under it. | `docs/security.md` |
| 12 | Of the skills ai-workflow loads with its three dependencies, two names collide: `tdd` (Matt's, and pstack's with `disable-model-invocation`) and `teach` (both hidden). `setup-machine` lists Matt's folders first, so Matt's `tdd` wins. | the clones of row 7 |

## Live checks

`tests/pi/live/run.sh` runs these with no model sign-in. A real `pi` talks to `tests/pi/live/mock_llm.py`, a scripted OpenAI-compatible server on 127.0.0.1, set up in `models.json` as provider `mock`, in a temp HOME, agent folder, model setting and git repo. The mock does what a brief's `MOCK-BASH:` lines say, so the checks prove the plumbing around the model: what Pi sends it, which process runs where, and what comes back. They don't prove what a real model decides to do with a brief.

Run 2026-12-18, Pi 1.10.0, plugin 0.12.9 from this branch (installed once from GitHub with `pi install git:github.com/sensecherise/ai-workflow@<branch>`, and by the script from the checkout): all 11 pass.

- **P1 install and setup.** Pass. `pi install` then `pi_setup.py plan`, `apply` (three real clones from GitHub) and `check` exit 0. A stage's system prompt lists 27 skills by bare name, `orchestrate` at `<agent dir>/git/github.com/sensecherise/ai-workflow/plugins/ai-workflow/skills/orchestrate/SKILL.md`, and `tdd` from Matt's folder (row 12). `grill-with-docs` and `poteto-mode` are on disk but not listed: both set `disable-model-invocation: true`, which Pi hides, as `harness/pi.md` says.
- **P2 a stage runs on its model and thinking level.** Pass. The request carries `model: stage-model` and `reasoning_effort: xhigh` from the command line, the session file records `model_change` and `thinking_level_change` to them, and the system prompt holds the `ai-workflow:core-rules` block from `AGENTS.md`. The stage committed in its own worktree, and its final text was `pi -p`'s whole stdout.
- **P3 a question round trip.** Pass. A second `pi -p --session-id <id>` from the same folder sent the brief, the stage's question and the answer, at the same thinking level. A new id (`<id>-2`) started with the brief alone.
- **P4 nested sessions.** Plumbing passes: a `pi -p` that a stage starts sees `AI_WORKFLOW_PARENT=pi` without setting it, and one started with `--tools read,grep,find,ls` gets "Tool bash not found". Not proven: that a real model, seeing the variable and no marker, declines to orchestrate.
- **P5 end to end.** Plumbing passes: a top-level `pi` on `orch-model` ran the Dispatch command through its `bash` tool, which waited while the stage ran on `stage-model`/`xhigh` and committed, then got the stage's report back. Pi's "No project session found with id" warning goes to stderr and reaches the orchestrator's `bash` output; it is harmless. Not proven: a real model driving the orchestrate skill through grill, PR and merge, which needs a signed-in Pi.

What still needs a real sign-in: P4's and P5's model behaviour, as ADR 0008's Codex C8 run proved it for Codex.
