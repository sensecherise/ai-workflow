# On Pi each stage is its own `pi -p` process, continued by session id

Pi has no subagent tool (Pi 1.10.0; its subagent support is an example extension, not a built-in). So on Pi the orchestrator starts each stage through `bash` as `pi -p --model <model> --thinking <effort> --session-id <id>`, run in the stage's working folder with the brief on stdin. The stage gets a fresh context, Pi's own prompt and the core rules from the user `AGENTS.md`, and runs on exactly the model and thinking level its command line names, so every value in the model setting applies and Pi needs no reduced form. A stage that needs an answer ends with its question, as on Codex, Cursor and Antigravity. The orchestrator continues the same session with `--session-id <id>` and the answer on stdin, so ADR 0008's reason for preferring subagents over a headless second process (a stage's question would end the run) does not hold on Pi. We chose this over shipping a Pi extension that registers a subagent tool, which would be the plugin's first TypeScript to maintain and review, and over running stages in the orchestrator's own session, which gives no fresh context.

## Considered Options

- A Pi extension modelled on Pi's subagent example: a `stage` tool that spawns the same `pi` process and streams its progress. Better to watch, but the same process underneath, plus executable code that every Pi session loads. Left for later if the person wants live progress.
- Installing the dependencies as Pi packages (`pi install git:...`). Not possible as is: none of mattpocock-skills, pstack or diagram-design ships a Pi manifest, and a package filter can only narrow what a manifest exposes. They are cloned and listed in `settings.json` `skills` instead, as Antigravity lists them in `skills.json`.

## Consequences

- **Packaging.** The repo root's `package.json` is the Pi manifest (`pi.skills` names `./plugins/ai-workflow/skills`), so `pi install git:github.com/sensecherise/ai-workflow` works. It carries the plugin version, and `release-version.sh` now checks five manifests.
- **Core rules.** `setup-machine` writes the same marked block as on Codex into `<agent dir>/AGENTS.md`, which every `pi` process loads, stages included.
- **The orchestrator waits.** A `bash` call blocks until its `pi -p` ends, so stages run one at a time and the orchestrator sees nothing until a stage reports.
- **Nested sessions.** Every `pi` the workflow starts carries `AI_WORKFLOW_PARENT=pi`, so a session started by another one never orchestrates.
- **Model patterns.** `--model` takes a pattern, and one that matches several providers makes `pi -p` stop and ask. The orchestrator checks each stage model with `pi --list-models` before the route's first dispatch.
- **Live checks.** `tests/pi/live/run.sh` runs a real `pi` against a scripted local model server, so install, setup, dispatch, the question round trip and nested stages are proven without a sign-in (results in `docs/work/008-pi-harness/checks-pi.md`). What a real model does with a brief still needs a signed-in run, as ADR 0008's done bar says.

Source: the person's ask to support the Pi harness (2026-12-18), and `docs/work/008-pi-harness/checks-pi.md`.
