# ai-workflow

A Claude Code plugin that gives every project the same AI workflow. You talk to one **orchestrator** session. It grills you on what you want, then sends each stage of the work (spec, implement, verify, PR, tidy) to a fresh **stage session** running on the model and effort you chose in your **model setting**. A short set of core rules (secrets, OWASP, git, docs, models) loads into every session. Specs live in one place per repo, `docs/work/`, and are cleaned up after merge. The plugin builds on three other plugins and installs them with it: [mattpocock-skills](https://github.com/mattpocock/skills) for grilling and PR bodies, [pstack](https://github.com/cursor/plugins), whose skills you can run yourself (each stage brief states its own steps, see [ADR 0010](docs/adr/0010-briefs-describe-the-work.md)), and [diagram-design](https://github.com/cathrynlavery/diagram-design) for every diagram.

## Install

### Claude Code

Claude Code 2.1.292 or later. ai-workflow builds on three plugins from three other marketplaces, and Claude Code installs a dependency only from a marketplace you have already added. So add those three first, then install ai-workflow with one command, which also adds its marketplace:

```sh
claude plugin marketplace add anthropics/claude-plugins-official   # already there on most machines
claude plugin marketplace add cursor/plugins
claude plugin marketplace add cathrynlavery/diagram-design
claude plugin install ai-workflow --marketplace sensecherise/ai-workflow
```

Run these in a terminal. `claude-plugins-official` is added the first time you start Claude Code interactively, so its line usually just says it is already there. Skip a marketplace you already have (`claude plugin marketplace list` shows them). Inside a session the last line is `/plugin install ai-workflow --marketplace sensecherise/ai-workflow` (2.1.275 or later). If the install warns `dependency "…" was not installed (no marketplace you have added lists it)` and `claude plugin list` shows ai-workflow `✘ failed to load`, a dependency marketplace is missing: add it with its line above. Adding it installs the missing dependency, and ai-workflow then loads in a new session; running the install again is not needed (it says already installed).

Then run `/ai-workflow:setup-machine` once: it also offers to turn on auto-update, so new versions arrive by themselves (see [Updating](#updating)).

On a Claude Code older than 2.1.292, replace the last line with the two-step form:

```sh
claude plugin marketplace add sensecherise/ai-workflow
claude plugin install ai-workflow@ai-workflow
```

### Any agent (npx)

```sh
npx skills@latest add sensecherise/ai-workflow
```

Pick all 14 skills: they name each other's files. Pick each agent you use, and choose Global when it asks for the scope (or add `-g`): setup-machine, the core rules it writes and the model setting are per machine, so a copy in one project's `.claude/skills` would leave every other project without them. The workflow also uses three other skill sets, which install the same way:

```sh
npx skills@latest add mattpocock/skills
npx skills@latest add cursor/plugins
npx skills@latest add cathrynlavery/diagram-design
```

`cursor/plugins` holds pstack and a few other Cursor skills. Pick pstack's, `setup-pstack` included: setup-machine reads its role list there. Both `cursor/plugins` and `mattpocock/skills` have a skill named `tdd`, and both install it to the same `skills/tdd` folder, so whichever you add second replaces the first. Pick `tdd` from one of them only (ai-workflow needs neither).

Then run the `setup-machine` skill (in Claude Code, `/setup-machine`). Without the plugin, nothing loads the core rules into a session. On Claude Code, setup-machine writes them to `~/.claude/rules/ai-workflow-core.md`, which Claude Code loads into every session. If you later install the plugin, run setup-machine again: it removes that file, so the rules never load twice. Update with `npx skills update`, then run `setup-machine` again so the rules file carries the new version. Remove with `npx skills remove`, then delete `~/.claude/rules/ai-workflow-core.md`.

On Codex, Cursor, Antigravity and Pi the npx route gives you the skills only. The core rules, the stage files and the orchestrator's version check come from that harness's plugin or package install: see [On Codex](#on-codex), [On Cursor](#on-cursor), [On Antigravity](#on-antigravity) and [On Pi](#on-pi).

**Supported agents.** Claude Code (plugin or npx), Codex, Cursor and Antigravity CLI (plugin install), and Pi (package install). The npx route also puts the skills into any other agent the skills CLI supports, as plain skills. Why the skills-only install is shaped this way: [ADR 0012](docs/adr/0012-skills-only-install.md).

**Licence.** MIT, see [LICENSE](LICENSE).

## Getting started

Six steps take you from nothing to your first task on Claude Code. Steps 2 and 3 are the [Install](#install) commands, explained. Steps 1 to 4 happen once per Mac. Step 5 happens once per project. Step 6 is how you start every task after that.

![Three rows of steps: once per Mac, once per project, and every task](docs/readme/setup.png)

### 1. Check you have the tools

You need four things:

- **Claude Code** 2.1.292 or later, with the `claude` command in your terminal. Tested on 2.1.332.
- **The Claude desktop app.** Each stage of the work opens there as its own session in the sidebar, so you can watch it. Without the app, a plain terminal `claude` works too: the stages then run as helpers (subagents) inside your one session.
- **Python 3** and **git**. Setup and tidy run small Python and shell scripts.

Check them in a terminal:

```sh
claude --version
python3 --version
git --version
```

### 2. Add the dependency marketplaces

A marketplace is a list of plugins that Claude Code can install from. ai-workflow's three dependencies come from three marketplaces, and Claude Code installs a dependency only from a marketplace you have added. Run these in a terminal, not inside a Claude Code session:

```sh
claude plugin marketplace add anthropics/claude-plugins-official
claude plugin marketplace add cursor/plugins
claude plugin marketplace add cathrynlavery/diagram-design
```

This changes only Claude Code's own plugin settings. Skip any marketplace you already have: `claude plugin marketplace list` shows them. Inside a Claude Code session the same command is `/plugin marketplace add …`.

### 3. Install the plugin

```sh
claude plugin install ai-workflow --marketplace sensecherise/ai-workflow
```

This adds the `ai-workflow` marketplace, which tracks released versions on `main`, and installs the plugin (Claude Code 2.1.292 or later; older: `claude plugin marketplace add sensecherise/ai-workflow`, then `claude plugin install ai-workflow@ai-workflow`). Contributors who want unreleased changes can use `--marketplace sensecherise/ai-workflow@develop` instead. Skip the dependency marketplaces of step 2 and ai-workflow installs, but shows `✘ failed to load`. The install also installs the three plugins it builds on: mattpocock-skills, pstack and diagram-design. Check that all four loaded:

```sh
claude plugin list
```

Each of `ai-workflow@ai-workflow`, `mattpocock-skills@claude-plugins-official`, `pstack@cursor-plugins` and `diagram-design@diagram-design` must show `Status: ✔ enabled`.

### 4. Set up your Mac, once

Open a new Claude Code session in any folder and type:

```text
/ai-workflow:setup-machine
```

It first asks for your model setting if you have none (see [Model setting](#model-setting-ai-workflowmodel-setting)), then pins every pstack role to that setting's default, writes your personal `~/.claude/CLAUDE.md` (it asks you for each value), and turns off the superpowers plugin if you have it. Then it offers to turn on auto-update for ai-workflow (see [Updating](#updating)). It shows every change as a diff and writes nothing until you say yes. It backs up each file it replaces first, under `~/.claude/ai-workflow-backups/`. Start a new session afterwards. The full list is in [Once per Mac](#once-per-mac-ai-workflowsetup-machine).

### 5. Set up each project, once

Open Claude Code in the project's folder and type:

```text
/ai-workflow:setup-project
```

It asks a few questions, such as whether the project works off a `develop` branch. Then it adds a marked block to the project's `CLAUDE.md` and creates `docs/work/INDEX.md`, the list of work in progress. Like step 4, it shows a diff, waits for your yes, and backs up what it replaces (inside the repo's `.git` folder, which git never tracks). Commit the new files on a feature branch. The full list is in [Once per repo](#once-per-repo-ai-workflowsetup-project).

### 6. Start your first task

In the desktop app, open a new session in the project. Run it on a model and effort at least as high as your model setting names: a stage session can't run above the session that starts it, and the orchestrator tells you when one would be downgraded. Then type what you want after the orchestrate command:

```text
/ai-workflow:orchestrate add CSV export to the monthly report
```

Plain words without the command are meant to work too, because every session you open yourself acts as the orchestrator. The command makes sure.

What you will see:

1. **The route, in one line**, for example `grill → spec + tickets → docs PR → merge (auto) → prune → implement → verify → PR → merge (auto) → tidy → tidy PR → merge (auto) → prune`. Say go ahead. That one go-ahead covers every stage in the line: the orchestrator starts each next stage itself as soon as the last one reports.
2. **Grill questions**, one at a time, each with a small comparison picture. Answer them. A chore or a bug skips the grill.
3. **Stage sessions** appear in the sidebar, one per stage. Open one to watch it if you like. When a stage has a question, the orchestrator asks you and passes your answer back.
4. **A PR link**, from the PR stage. Review it if you like.
5. **The orchestrator merges.** On a feature, the first PR is the docs PR: it lands the feature folder (the grill, spec and tickets) and its INDEX line on your base branch before any implement starts. It has no verify; the orchestrator checks the spec stage's report at the PR's head, merges it once CI is green, prunes the grill and spec branches, and only then starts the first ticket. No tidy follows the docs PR. After that, each ticket gets its own PR: once verify passed and the PR's CI checks are green on that same head, it merges the PR, then runs tidy, which records lasting decisions and cleans up branches. Tidy opens one more small PR, which it merges the same way before pruning the last worktrees. Say "I'll merge" in the task, or put `merge: person` in the project's `CLAUDE.md`, and it stops at each open PR instead, tidy's included: merge it yourself and tell it the PR is merged. It always asks before a release (a PR into the default branch when your base branch is another one, such as develop into main), on a HELD prune line, and when a stage asks a question.

### If something goes wrong

- **`ai-workflow` is missing from `claude plugin list`, or shows `✘ failed to load`.** One dependency marketplace from step 2 is missing, so a dependency did not install. Run `claude plugin marketplace list`, add the missing one, then start a new session. See [Troubleshooting](#troubleshooting).
- **A stage session does not start.** The app refuses to start a session on a turn that a stage's message or an automated event started; the orchestrator then runs that stage as an `Agent` subagent with the same brief and pins. On a turn sent over Remote Control it may refuse too: type your go-ahead yourself into your own top-level session in the desktop app.
- **Nothing is dispatched.** Check that you have a model setting (`/ai-workflow:model-setting`), that the project's `CLAUDE.md` does not say `orchestrator: off`, and that you did not say "do it here". See [Troubleshooting](#troubleshooting).

> **Status: being built.** Released versions are published from `main` (see [Releases](#releases)); `develop` carries unreleased work. Built: the core rules, the orchestrator, `setup-machine`, `setup-project`, the stage skills (`ui-check`, `pr-flow`, `contracts`, `diagrams`, `tidy`, `shared-stack`) and four general skills. The first full run on this repo (the dogfood run) took one small feature from grill through tidy on 20 Nov 2026, and the orchestrator's six live checks passed in it. Still open: a stage start outside the orchestrator was needed, and a fresh session has not yet been shown to load the orchestrator with no command. The design decisions are in [docs/adr/](docs/adr/) and the terms in [GLOSSARY.md](GLOSSARY.md).

## Check, update, uninstall

**Check it worked**, beyond step 3:

```sh
claude plugin details ai-workflow@ai-workflow
```

It must list the ai-workflow skills and `Hooks (1)  SessionStart`. Then start a new Claude Code session and ask "what are the ai-workflow core rules?". It answers from `# ai-workflow core rules`, which the plugin's SessionStart hook loads into every session.

**Update:** see [Updating](#updating).

**Upgrading from 0.8.x to 0.9.0.** 0.9.0 stops hard-coding opus at medium effort. After you update, run `/ai-workflow:model-setting` once, before you ask the orchestrator for anything. Choose opus at medium effort to keep today's behaviour. Until you do, the orchestrator refuses to dispatch and tells you to run it. An orchestrator session opened before the update keeps the old skill text, so start a new session after you update.

**Uninstall:** `claude plugin uninstall ai-workflow@ai-workflow --prune`. `--prune` also removes dependencies that were installed only for `ai-workflow`. It never removes a plugin you installed yourself. `claude plugin prune --dry-run` lists what it would remove.

## Updating

These steps are for Claude Code. Codex, Cursor, Antigravity and Pi each have an **Update** paragraph in their own section below.

**Auto-update.** Claude Code updates a marketplace's plugins by itself only when that marketplace has auto-update on, and it is off by default for third-party marketplaces like this one. `/ai-workflow:setup-machine` offers to turn it on for you: it shows the one entry it would change, `extraKnownMarketplaces["ai-workflow"]` in `~/.claude/settings.json` (`$CLAUDE_CONFIG_DIR/settings.json` if you set one), and sets `"autoUpdate": true` there on your yes. It keeps the entry's source, for example `@develop`, keeps every other key, and backs up the file first. To do it by hand instead, open `/plugin` in a session, go to **Marketplaces**, pick `ai-workflow` and turn on auto-update.

With it on, Claude Code checks within about ten minutes of your first message in an interactive session and updates the installed plugin. The new version loads in your next session, or after `/reload-plugins`.

**Update by hand**, when auto-update is off:

```sh
claude plugin marketplace update ai-workflow
claude plugin update ai-workflow@ai-workflow
```

Then start a new session. There is no single command that updates every plugin.

**An update needs a version bump.** An update lands only when the plugin's `version` in `plugins/ai-workflow/.claude-plugin/plugin.json` has changed. Claude Code keeps installed plugins in a cache keyed by version, so a commit that changes files without bumping the version leaves you on the old copy, and `claude plugin update` says it is already at the latest version. Anyone changing this plugin bumps the version in the same change, in all five manifests, which must match (see [Releases](#releases)), then runs `sh .github/scripts/sync-core-rules.sh`, which writes the version into setup-machine's copy of the core rules.

**What switches auto-update off.** `DISABLE_AUTOUPDATER`, `DISABLE_UPDATES` or `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` turns off the plugin auto-update pass too, unless `FORCE_AUTOUPDATE_PLUGINS=1` is also set.

**For a team (optional).** Commit a project `.claude/settings.json` that declares the marketplace with auto-update on and enables the plugin:

```json
{
  "extraKnownMarketplaces": {
    "ai-workflow": {
      "source": { "source": "github", "repo": "sensecherise/ai-workflow" },
      "autoUpdate": true
    }
  },
  "enabledPlugins": {
    "ai-workflow@ai-workflow": true
  }
}
```

Claude Code reads a project's marketplaces only after you trust the folder in its workspace trust dialog, and `enabledPlugins` doesn't install anything. Each teammate trusts the folder once and runs `claude plugin install ai-workflow@ai-workflow` once. The dependency marketplaces from [step 2](#2-add-the-dependency-marketplaces) are still needed.

## Releases

Merging a version bump into `main` publishes a GitHub release named `v<version>`. The `Release` workflow (`.github/workflows/release.yml`) reads the version, creates the tag on the merged commit and writes the release notes from the merged pull requests. A merge into `main` that doesn't change the version finds the tag already there and releases nothing.

The workflow refuses to release unless all five manifests carry the same version:

- `plugins/ai-workflow/.claude-plugin/plugin.json` (Claude Code)
- `plugins/ai-workflow/.codex-plugin/plugin.json` (Codex)
- `plugins/ai-workflow/.cursor-plugin/plugin.json` (Cursor)
- `plugins/ai-workflow/plugin.json` (Antigravity)
- `package.json` at the repo root (Pi)

Each harness reads only its own manifest. If one lags, that harness reports the old version while the tag names the new one, and Claude Code, which caches installs by version, keeps users on the old copy. To check before you merge, run `sh .github/scripts/release-version.sh`: it prints the tag, or names each manifest and its version when they differ. It also fails while `plugins/ai-workflow/skills/setup-machine/core-rules.md`, the copy of `rules/core.md` that a skills-only install reads, is missing, carries another version or differs from `rules/core.md`; `sh .github/scripts/sync-core-rules.sh` rewrites it after a bump or any edit to `rules/core.md`. Its test is `sh tests/release/check.sh`. The release workflow doesn't run the test suites. The CI workflow (`.github/workflows/ci.yml`) runs every suite in `tests/` on macOS for each pull request to `develop` or `main` and each push to `develop`. `tests/autoupdate/mutations.sh` is too slow for CI, so run it locally.

## On Codex

ai-workflow also runs on the Codex CLI (tested on 0.177.4). There the orchestrator dispatches each stage as a Codex subagent, and the stages run one at a time in a worktree the orchestrator makes under `.ai-workflow-worktrees/`. All eight Codex live checks have run, with a one-line chore end to end among them: each passed, one only with `.git` made writable (see below). The results, and what is still open, are in [ADR 0008](docs/adr/0008-subagent-per-stage-reduced-form.md#open-live-checks) (the facts first read from Codex's code are `docs/work/004-multi-harness/checks-codex.md` in the pre-public history at `b73c6f4`, not in this repo).

**Install.** In a terminal:

```sh
codex plugin marketplace add sensecherise/ai-workflow
codex plugin add ai-workflow@ai-workflow
```

Codex plugins can't install their own dependencies. Setup installs them in the next step.

**Set up, once per machine.** Start a Codex session in any folder and ask it to run the `ai-workflow:setup-machine` skill. It asks for your model setting for Codex (a default model and effort, plus any per-stage override), then shows and, on your yes, runs:

- the core rules, written as a marked block into `~/.codex/AGENTS.md` (or `$CODEX_HOME/AGENTS.md`), so every Codex session loads them;
- `codex plugin marketplace add` and `codex plugin add` for mattpocock-skills (`mattpocock/skills`), pstack (`cursor/plugins`) and diagram-design (`cathrynlavery/diagram-design`), for each one that is missing.

Then start a new Codex session. Set up each project as in step 5, and start tasks as in step 6.

**Start Codex with `.git` writable.** Codex's `workspace-write` sandbox keeps `.git` read-only, so under it no stage can make a worktree or commit (checked on Codex 0.177.4). Start Codex in the project with:

```sh
gcd=$(git rev-parse --path-format=absolute --git-common-dir) && codex --add-dir "$gcd"
```

The `&&` stops it when the folder is not a git repo.

This makes all of `.git` writable to the session, hooks and config included, which is what Codex's read-only `.git` is there to stop. A stage, or text injected into one through a file, page or tool output it reads, could then write `.git/hooks/*` or a git config that runs a command, such as `core.hooksPath` or `core.fsmonitor`. That code runs outside the sandbox the next time you or a tool run git in this repo. After the session, check with `git config --local --list` and `ls .git/hooks`, and remove anything you did not put there. If you start Codex without it, the orchestrator dispatches nothing and tells you this command.

**Update.** `codex plugin marketplace upgrade ai-workflow`, then `codex plugin add ai-workflow@ai-workflow`, then run `ai-workflow:setup-machine` again so the rules block in `AGENTS.md` matches the new version. Until you do, the orchestrator refuses to dispatch and says so.

**Differences from Claude Code.**

- A stage can't message the orchestrator and wait. When it needs an answer, it commits its work, writes a note in the feature folder and ends with the question. The orchestrator asks you and continues the stage.
- Each stage runs on the model and effort it was given (checked on Codex 0.177.4). Codex can't report them back, so before the first stage starts the orchestrator sends you one message naming each stage's model and effort (checked on Codex 0.177.4).
- There is no pstack role file on Codex. Each brief names the model and effort for the subagents a stage starts.
- A stage's commits need `.git` writable: see "Start Codex with `.git` writable" above.

## On Cursor

ai-workflow also runs in Cursor (built against Cursor 3.10.17), in the editor and, once confirmed, in the `agent` CLI. There the orchestrator dispatches each stage as a Cursor subagent, and the stages run one at a time in a worktree the orchestrator makes under `.ai-workflow-worktrees/`. Most Cursor facts were read from Cursor's own code, not yet from a run: what is confirmed, and what still needs a live check, is in [ADR 0008](docs/adr/0008-subagent-per-stage-reduced-form.md#open-live-checks) (the full record is `docs/work/004-multi-harness/checks-cursor.md` in the pre-public history at `b73c6f4`, not in this repo).

**Install.** Cursor has no command that installs a plugin from GitHub, so you copy it into Cursor's local plugin folder. In a terminal:

```sh
git clone https://github.com/sensecherise/ai-workflow.git ~/src/ai-workflow
mkdir -p ~/.cursor/plugins/local
cp -R ~/src/ai-workflow/plugins/ai-workflow ~/.cursor/plugins/local/ai-workflow
```

It must be a copy: Cursor ignores a symlink there that points outside `~/.cursor/plugins/local`. Then reload the Cursor window.

**Set up, once per machine.** In a Cursor chat in any folder, ask the agent to run ai-workflow's `setup-machine` skill. It asks for your model setting for Cursor (a default model and effort, plus any per-stage override), then shows and, on your yes, runs:

- one subagent file per stage in `~/.cursor/agents/ai-workflow-<stage>.md`, carrying the model and effort your setting names for that stage;
- `git clone` of mattpocock-skills (`mattpocock/skills`) and diagram-design (`cathrynlavery/diagram-design`) into `~/.cursor/plugins/local/`, for each one that is missing.

pstack is in Cursor's own marketplace: install it there (Cursor Settings, Plugins). Setup shows this step and checks for it. Then start a new chat. Set up each project as in step 5, and start tasks as in step 6.

**The `agent` CLI.** Cursor's code suggests `agent` may not read `~/.cursor/plugins/local`. Until a live check settles it, start `agent` with `--plugin-dir ~/.cursor/plugins/local/ai-workflow` if the core rules are missing from a session.

**Update.** `git -C ~/src/ai-workflow pull`, replace `~/.cursor/plugins/local/ai-workflow` with a fresh copy, then run `setup-machine` again. Until the stage files match the model setting, the orchestrator refuses to dispatch and says so. That check runs from the copy itself, so it can't tell you forgot to replace the copy. To confirm the update, run `python3 -I ~/src/ai-workflow/plugins/ai-workflow/skills/setup-machine/cursor_setup.py plan` from the checkout: it refuses a copy of another version. Each stage's version check catches a copy replaced in the middle of a task. Re-run `setup-machine` after you change the model setting too, so the stage files follow it.

**If Claude Code also has these plugins.** Cursor also loads the plugins Claude Code has enabled while "Include third-party Plugins, Skills, and other configs" is on in Cursor's settings, so it would load a second copy of ai-workflow, mattpocock-skills, pstack or diagram-design. Setup tells you which apply. Turn the setting off, or accept both.

**Differences from Claude Code.**

- A stage can't message the orchestrator and wait. When it needs an answer, it commits its work, writes a note in the feature folder and ends with the question. The orchestrator asks you and resumes the stage.
- Cursor has not yet been shown to run a subagent on the model and effort its file names. The orchestrator tells you once per feature what each stage asked for.
- Cursor skills are listed without the `ai-workflow:` prefix: ask for `setup-machine`, not `ai-workflow:setup-machine`.
- There is no pstack role file on Cursor. Each brief names the model and effort for the subagents a stage starts.

## On Antigravity

ai-workflow also runs on Antigravity CLI (`agy`, built against agy 1.0.5), in **reduced form**. There the orchestrator dispatches each stage as an Antigravity subagent, and code stages run one at a time in a worktree the orchestrator makes under `.ai-workflow-worktrees/`. Most Antigravity facts come from agy's own `plugin validate`, its binary and Antigravity's docs, not yet from a run: what is confirmed, and what still needs a live check, is in [ADR 0008](docs/adr/0008-subagent-per-stage-reduced-form.md#open-live-checks) (the full record is `docs/work/004-multi-harness/checks-antigravity.md` in the pre-public history at `b73c6f4`, not in this repo).

**Install.** agy 1.0.5 accepts the plugin folder (its root `plugin.json` passes `agy plugin validate`). Antigravity's docs say `agy plugin install` takes a local folder; that install has not yet been run, so it is a live check:

```sh
git clone https://github.com/sensecherise/ai-workflow.git ~/src/ai-workflow
agy plugin install ~/src/ai-workflow/plugins/ai-workflow
```

Per the docs, agy keeps its copy in `~/.gemini/config/plugins/ai-workflow`, which is where setup looks for it. Don't replace that folder with a symlink to a folder outside `~/.gemini/config/plugins`: setup refuses one.

**Set up, once per machine.** In an agy session in any folder, ask the agent to run ai-workflow's `setup-machine` skill. It asks for your model setting for Antigravity (a default model and effort, plus any per-stage override), tells you which of those values have no effect on Antigravity, then shows and, on your yes, writes or runs:

- `~/.gemini/config/rules/ai-workflow-core.md`, the core rules as an always-on rule, so they load into every agy session;
- one subagent file per stage in `~/.gemini/config/agents/ai-workflow-<stage>.md`, with `model:` set to `flash_lite`, `flash` or `pro` when your setting names one of them for that stage, and `inherit` otherwise;
- `git clone` of mattpocock-skills (`mattpocock/skills`), pstack (`cursor/plugins`) and diagram-design (`cathrynlavery/diagram-design`) into `~/.gemini/config/ai-workflow-deps/`, for each one that is missing. Their skill folders are then added to `~/.gemini/config/skills.json`, keeping anything already in it.

Then start a new agy session **on your default model and effort** (`agy --model <slug>`, or `/model`), since the session carries them. Set up each project as in step 5, and start tasks as in step 6.

**Update.** `git -C ~/src/ai-workflow pull`, run `agy plugin install ~/src/ai-workflow/plugins/ai-workflow` again, then run `setup-machine` again so the core rule carries the new version. Until the rule and stage files match, the orchestrator refuses to dispatch and says so. That check runs from the installed copy, so it can't tell you forgot to reinstall. To confirm the update, run `python3 -I ~/src/ai-workflow/plugins/ai-workflow/skills/setup-machine/antigravity_setup.py plan` from the checkout: it refuses a copy of another version. Re-run `setup-machine` after you change the model setting too, so the stage files follow it.

**Reduced form: what your model setting can and can't do here.**

- A stage subagent takes only `inherit`, `flash_lite`, `flash` or `pro` as its model, and no effort at all. Your default model and effort apply only as the model and effort you start agy on; a stage with no `flash_lite`, `flash` or `pro` override runs on that session's own model and effort.
- Every effort you set (default or per stage), and every stage model other than those three, is saved but has no effect on Antigravity. The setting skill and `setup-machine` list each one, and the orchestrator tells you once per feature before it dispatches.
- agy 1.0.5 has no `--effort` flag. The effort comes with the model you pick in `/model` or the slug you pass to `--model`.

**Other differences from Claude Code.**

- A stage can't be relied on to message the orchestrator and wait. When it needs an answer, it commits its work, writes a note in the feature folder and ends with the question. The orchestrator asks you and sends the answer to that stage.
- agy has not yet been shown to run a subagent on the model its file names. The orchestrator compares when a stage reports its model.
- Whether agy lists skills with or without the `ai-workflow:` prefix is not confirmed yet. If `ai-workflow:setup-machine` isn't found, ask for `setup-machine`.
- There is no pstack role file on Antigravity. Each brief names the model for the subagents a stage starts.

## On Pi

ai-workflow also runs on [Pi](https://pi.dev), the `pi` coding agent (built against Pi 1.10.0), as a Pi package. Pi has no subagent tool, so the orchestrator starts each stage as its own `pi -p` process, with the stage's model and thinking level on its command line. Every model and effort in your setting applies: nothing runs in reduced form. Code stages run one at a time in a worktree the orchestrator makes under `.ai-workflow-worktrees/`. The Pi facts come from Pi's docs, its package and its own `pi install` and `pi list` runs, and from `tests/pi/live/run.sh`, which runs a real `pi` against a scripted local model server to prove install, setup, dispatch, the question round trip and nested stages without a sign-in. What a real model does with a brief is not yet proven: see [checks-pi.md](docs/work/008-pi-harness/checks-pi.md).

**Install.** The repo root's `package.json` is ai-workflow's Pi manifest, so Pi installs it straight from GitHub:

```sh
pi install git:github.com/sensecherise/ai-workflow
```

Pi clones it to `~/.pi/agent/git/github.com/sensecherise/ai-workflow` and loads the skills under `plugins/ai-workflow/skills`. A local checkout works too (`pi install ~/src/ai-workflow`), loaded in place. Install it once: with two copies, Pi loads every skill twice, and setup refuses.

**Set up, once per machine.** In a `pi` session in any folder, ask for the `setup-machine` skill (Pi lists skills without the `ai-workflow:` prefix; `/skill:setup-machine` forces it). It asks for your model setting for Pi (a default model and thinking level, plus any per-stage override), then shows and, on your yes, writes or runs:

- a marked core-rules block in `~/.pi/agent/AGENTS.md`, which Pi loads into every session, every `pi -p` stage included. Text outside the block is kept;
- `git clone` of mattpocock-skills (`mattpocock/skills`), pstack (`cursor/plugins`) and diagram-design (`cathrynlavery/diagram-design`) into `~/.pi/agent/ai-workflow-deps/`, for each one that is missing. Their skill folders are then added to `skills` in `~/.pi/agent/settings.json`, keeping everything already in it.

With `PI_CODING_AGENT_DIR` set, every `~/.pi/agent` path above is that folder instead. Then start a new `pi` session (or `/reload`). Set up each project as in step 5, and start tasks as in step 6.

**Update.** `pi update git:github.com/sensecherise/ai-workflow` (or `pi update --extensions`), then run `setup-machine` again so the rules block carries the new version. Until it does, the orchestrator refuses to dispatch and says so.

**Differences from Claude Code.**

- A stage can't message the orchestrator and wait. When it needs an answer, it commits its work, writes a note in the feature folder and ends with the question. The orchestrator asks you and continues that stage's own Pi session with your answer (`pi -p --session-id`), so it keeps its context.
- The orchestrator waits on each stage's `pi -p` until it ends, so stages run one after another and you see a stage's report when it finishes.
- A model in your setting is a pattern `pi --model` takes. Use the `provider/id` form when a name matches more than one provider; the orchestrator checks each with `pi --list-models` before it dispatches. Pi lowers a thinking level a model can't take, without an error.
- There is no pstack role file on Pi. Each brief names the model and effort for the subagents a stage starts, which it runs as `pi -p` too.

## What setup changes

### Once per Mac: `/ai-workflow:setup-machine`

Run from [step 4](#4-set-up-your-mac-once). It:

- runs `/ai-workflow:model-setting` first when you have no Claude Code model setting.
- writes `~/.claude/rules/pstack-models.md`, which pins every pstack role to your model setting's default model and effort. The role list is read from the installed pstack, so it stays right when pstack changes.
- creates your personal `~/.claude/CLAUDE.md` from a template, asking you for each value. If you already have one, it proposes a slimmed copy that keeps only personal sections (greeting, accounts, time-boxed tool exceptions), drops what the core rules now cover, and lists project-specific sections for you to move into that project's `CLAUDE.md`.
- disables the superpowers plugin if it is enabled, because its skills overlap with this workflow.
- offers to turn on auto-update for the `ai-workflow` marketplace in `~/.claude/settings.json`, as a separate yes you can skip (see [Updating](#updating)).
- after a skills-only install ([Any agent (npx)](#any-agent-npx)), writes the core rules to `~/.claude/rules/ai-workflow-core.md`. With the plugin enabled outside project or local scope (user or synced) it writes no such file, and removes one left from an earlier skills-only setup.

It shows every change as a diff and writes nothing until you say yes. Each file it replaces is first backed up under `~/.claude/ai-workflow-backups/<UTC stamp>/` (under `$CLAUDE_CONFIG_DIR` if you set one). Running it again reports `nothing to change`. Start a new session afterwards so the rule file and your personal file load.

### Model setting: `/ai-workflow:model-setting`

The skill is `ai-workflow:model-setting`. On Claude Code, type `/ai-workflow:model-setting`; on Codex, ask the session to run the `ai-workflow:model-setting` skill. On Cursor, skills are listed without the plugin prefix, so ask for the `model-setting` skill (and `setup-machine`, `setup-project` the same way). On Antigravity, ask for `ai-workflow:model-setting`, or `model-setting` if that isn't found: which form agy lists is not confirmed yet. On Pi, ask for `model-setting`: Pi lists skills without the plugin prefix.

One file per machine, `${XDG_CONFIG_HOME:-$HOME/.config}/ai-workflow/model-setting.json`, holds one section per harness (`claude-code`, `codex`, `cursor`, `antigravity`, `pi`). Each holds your default model and effort for that harness, plus optional overrides for named stages (`spec`, `implement`, `verify`, `fix-round`, `pr`, `tidy`, `repro-fix`). An override that sets only the effort keeps the default model, so "verify at high effort" is one line. It lives outside `~/.claude` and outside every project, so no harness update overwrites it and no project can force models on its team. The file is mode 0600 in a 0700 folder.

The skill shows your current setting, asks for the default (suggesting the model and effort your session runs on, or nothing when it can't read them) and for any overrides, shows the change as a diff and writes it only on your yes, backing up the file it replaces. Then it refreshes `~/.claude/rules/pstack-models.md` the same way, so pstack follows the new default. Run it again any time your plan changes. The workflow was built and tested on opus at medium effort, so pick that to get the behaviour it was tested with. The model is an alias such as `sonnet` or a full id such as `claude-sonnet-4-6`; effort is one of `low`, `medium`, `high`, `xhigh`, `max`. There is no built-in model list, so a typo shows up when the orchestrator reads back the started session. On Cursor, the model is a Cursor model id, optionally as a full variant such as `gpt-5.5[reasoning=high]`, effort may also be `extra-high`, and the refresh rewrites the stage files in `~/.cursor/agents/` (through `setup-machine`) instead of the pstack role file. On Antigravity, the model is `flash_lite`, `flash` or `pro` for a stage, or the slug you start agy on (`agy models` lists them), and effort is one of `low`, `medium`, `high`, `xhigh`, `max`. Values a subagent can't take are saved and listed as having no effect (see [On Antigravity](#on-antigravity)). The refresh rewrites the stage files in `~/.gemini/config/agents/` (through `setup-machine`).

### Once per repo: `/ai-workflow:setup-project`

Run from [step 5](#5-set-up-each-project-once), in the repo. It detects the layout and asks a few questions once: does the repo work off a `develop` branch, and do parallel sessions share one running stack (database, containers). It then:

- adds a marked block to the project's `CLAUDE.md` (see [Override per project](#override-per-project)). Text outside the block is never touched, and a missing `CLAUDE.md` is created.
- creates `docs/work/INDEX.md`, the work index agents read first.
- creates a local `develop` branch if you said yes and there is none. It never pushes it.
- in a monorepo, adds `GLOSSARY-MAP.md` with one line per package.
- in a folder of several git repos, offers to make the folder a small workspace repo of its own (see the layouts below).
- writes `docs/agents/issue-tracker.md`, which points work at `docs/work/`, and an `## Agent skills` section in `CLAUDE.md` outside the ai-workflow block.
- offers to write a verify skill, `.claude/skills/verify-<app>/`, from your repo's own commands: how to start the app, the checks, how to exercise a change for real, how to stop. You can decline.

It shows every change as a diff and writes nothing until you say yes. A file it replaces is backed up under `$(git rev-parse --git-common-dir)/ai-workflow/backups/<UTC stamp>/`, which git never tracks. Running it again reports `nothing to change`. Review what it wrote and commit it on a feature branch.

![Three file trees: single repo, monorepo and multi-repo workspace after setup-project](docs/readme/layouts.png)

| Layout | What setup-project writes |
|---|---|
| Single repo | `CLAUDE.md` block, `docs/work/INDEX.md` |
| Monorepo (pnpm, npm or yarn workspaces, lerna, `go.work`, Cargo workspace) | the same, plus `GLOSSARY-MAP.md` with one line per package |
| Multi-repo workspace (a folder holding two or more git repos that is not a repo itself) | on your yes: `git init`, a whitelist `.gitignore` that ignores every sub-repo and `.env*` file, `CLAUDE.md` block with the repo map, `GLOSSARY-MAP.md`, `contracts/README.md`, `docs/work/INDEX.md` |

`GLOSSARY.md`, `docs/adr/` and per-package glossaries are created by Matt's skills the first time they are needed.

## How you work with it

![Feature, bug and chore routes across seven stages, with the skill behind each stage](docs/readme/routes.png)

**Say what you want.** Every session you open is the orchestrator by default, with no command needed:

```text
add CSV export to the monthly report
```

The orchestrator reads `docs/work/INDEX.md`, picks a route from the kind of task, shows you the route in one line, and waits for your go-ahead. The go-ahead covers every stage in the line; after it, the orchestrator dispatches each next stage as soon as the last one reports and its evidence checks out:

| Route | Stages |
|---|---|
| Feature | grill → spec + tickets → docs PR → merge (auto) → prune → implement → verify → PR → merge (auto) → tidy |
| Bug | repro + fix → verify → PR → merge (auto) → tidy |
| Chore | implement → PR → merge → tidy |

Verify grades each finding high, medium or low. High and medium findings always get a fix round and block the PR stage. Lows get at most one fix round per change; any left after it go into the PR's Merge Danger as known follow-ups. Ask for strict verify, or let the orchestrator name it for a security-sensitive change, and every finding blocks (ADR 0009). The orchestrator grills you itself, one question at a time, each with a comparison diagram. It answers questions, reads code and makes one-line edits to its own records (an INDEX line, `grill.md`, the lows-round line) itself. It commits the grill records on its own `<NNN>-grill` branch, in its own worktree, and only until the spec stage starts; after that it never writes to that branch, a decision you answer later goes to the stage that asked, which adds it to `grill.md`, and the lows-round line goes in the route line it shows you, on every route. It never writes feature code, and it sends every task through its stages, however small, unless you say "do it here".

**Stage sessions.** Every other stage runs in a fresh session on the model and effort your model setting names for that stage, code stages in their own git worktree. In the desktop app these are real sessions you can open from the sidebar to watch or steer. In a plain terminal they are `Agent` subagents with the same pins. A stage session never asks you directly: its question goes to the orchestrator, which asks you and relays your answer. You answer and approve. The orchestrator merges a PR itself once verify passed its merge gate and the PR's CI is green (`merge (auto)`); a chore with no verify, "I'll merge" or `merge: person` leaves the merge to you. On a feature, the docs PR merges first, before any implement stage: the orchestrator's recheck of the spec stage's report stands in for verify, and it is merged the same way, `merge (auto)` or yours. It is followed by the prune of `<NNN>-grill`, the spec branch and the docs PR's branch, not by tidy, and then the first implement stage starts from the base, which now holds the docs. After each ticket's, chore's or bug's merge, the orchestrator's or yours, it dispatches tidy, which promotes lasting decisions to `docs/adr/` and `GLOSSARY.md`, deletes the feature folder, and prunes merged worktrees and branches. A stage can't delete its own worktree, so after tidy's PR merges the orchestrator runs the same `tidy.sh` checks on every branch it dispatched for the feature, tidy's, its PR stage's and any later stage's included, and removes the ones left.

**The stage marker.** Each stage brief starts with `[ai-workflow stage: <stage> · <feature folder> · v<version>]`, where the version is the installed ai-workflow version the orchestrator ran. A session whose first message starts with `[ai-workflow stage:` is a stage session: it does that one stage and never dispatches. Before acting, a stage session compares the version with its own installed plugin and, on a mismatch or a missing version, asks the orchestrator before doing anything. In a plain terminal a stage is an `Agent` subagent, which never gets the core rules, so the orchestrator makes that check before it dispatches. Paste a brief that starts with the marker to run a stage by hand. A hand-pasted brief needs the current version too. Each brief also names the ref its stage starts at, and a fresh stage worktree whose HEAD is elsewhere resets to it, so a stage started from a proposal card still builds on the right branch. A session started by another session without the marker never orchestrates: it tells its starter that only a top-level session orchestrates, and stops. An `Agent` subagent never orchestrates either: it does only the piece its starter delegated.

**Opting out.**

- Say **"do it here"** to keep one task in the current session, under the core rules, without dispatch.
- Put `orchestrator: off` in a project's `CLAUDE.md` to turn dispatch off for that whole project.
- Run `/ai-workflow:orchestrate <task>` to start the orchestrator explicitly.

The orchestrator must run on a model and effort at least as high as your model setting names. A stage session can't run above the session that started it. With no model setting the orchestrator stops before its first dispatch and tells you to run the `ai-workflow:model-setting` skill (on Claude Code, type `/ai-workflow:model-setting`). After each dispatch it reads back the started session's model and effort, and stops a session that runs on something else.

Where the work lives in every repo:

```text
docs/work/INDEX.md                 # one line per piece of work; agents read this first
docs/work/<NNN-slug>/              # exists only while the work is live
├── grill.md
├── spec.md
└── tickets/NN-slug.md
docs/adr/                          # lasting decisions, promoted at tidy
GLOSSARY.md                        # the project's words
```

When the project has a shared stack, sessions in different worktrees take turns on it through one first-come-first-served lock, the shared-stack skill's `stack-lock.sh`. Its locks, queues and coordination file live under `$(git rev-parse --git-common-dir)/ai-workflow/`, so every worktree sees them and git never tracks them.

## Override per project

Project facts go in the project's own `CLAUDE.md`. `setup-project` writes this block:

```markdown
<!-- ai-workflow:project begin -->
## ai-workflow
- **Layout:** single
- **Stack:** TypeScript, Next.js, Postgres
- **Verify commands:**
  - `pnpm test`
  - `pnpm typecheck`
- **Base branch:** `develop`. Feature branches start from it. Never commit on it or on the default branch.
- **UI check widths:** 1280, 1440, 1920 px.
- **Verify skill:** `.claude/skills/verify-my-app/`
- **Shared stack:** …
<!-- ai-workflow:answers {…} -->
<!-- ai-workflow:project end -->
```

| Key | What reads it | Default |
|---|---|---|
| UI check widths | `ui-check`, before any UI change counts as done. Any `UI widths:` or `UI check widths:` line in `CLAUDE.md` counts. | 1280, 1440, 1920 |
| Verify commands, Verify skill | verify stages | taken from package scripts, Makefile or CI |
| Base branch | every stage: never commit on it, branch from it | `develop` if you said yes, else the default branch |
| Shared stack | the `shared-stack` skill: start and stop commands, the gate command, branch image naming, exclusive specs, machine limits | absent (no shared stack) |
| Layout | how the work index and glossary map are kept | detected |

Change the block's answers by re-running `/ai-workflow:setup-project`, not by hand: it keeps your answers in the `ai-workflow:answers` comment and rewrites the block from them. Everything outside the block is yours:

- **Diagram folder.** Add a line naming it, for example `- **Diagram folder:** docs/diagrams/`. The `diagrams` skill saves there, else in the feature folder's `visuals/`.
- **Orchestrator off.** Add the line `orchestrator: off`.
- **You merge.** Add the line `merge: person`. The orchestrator then stops at each open PR and waits for you to say it is merged.
- **Anything else** a core rule allows a project to set, such as how to start its stack.
- **Per-project skills** go in the repo's `.claude/skills/<name>/SKILL.md`, like the verify skill `setup-project` offers to create. Claude Code loads them for that repo only.

## Skills reference

Every ai-workflow skill can be typed as a slash command, and each also loads on its own when its trigger matches.

| Skill | Trigger |
|---|---|
| `ai-workflow:orchestrate` | Any feature, bug or chore in a session without the stage marker. Also `/ai-workflow:orchestrate <task>` |
| `ai-workflow:setup-machine` | Once per Mac, or to re-check one |
| `ai-workflow:setup-project` | Once per repo, or to re-check one |
| `ai-workflow:tidy` | After a PR merges: you tell the orchestrator, or run `/ai-workflow:tidy` |
| `ai-workflow:ui-check` | A change that alters what a screen looks like, in an implement or verify stage |
| `ai-workflow:pr-flow` | A PR stage, or before any PR create or edit |
| `ai-workflow:contracts` | Changing, or depending on, an API or shared schema that crosses repos |
| `ai-workflow:diagrams` | Anything drawn, including grill comparison visuals |
| `ai-workflow:shared-stack` | Before any run against a shared database or containers, when the project has one |
| `ai-workflow:tackling-hard-tasks` | An ambiguous task with no single obvious edit, or being stuck after repeated failed attempts |
| `ai-workflow:capturing-ui-evidence` | Screenshot evidence for a test case: framed captures, several locales, transient UI |
| `ai-workflow:user-manual-screenshots` | An end-user manual with real Playwright screenshots, built into a PDF |
| `ai-workflow:editing-xlsx-preserving-dropdowns` | Writing cells into someone else's `.xlsx` without losing dropdowns, validation or formatting |

The stages also use these skills, or steps written into the stage brief. You don't type them: the orchestrator names them in each stage brief. A skill whose frontmatter sets `disable-model-invocation` (most of pstack, and some of Matt's) can't be loaded by a stage, so no stage names one; the brief describes that work itself (see [ADR 0010](docs/adr/0010-briefs-describe-the-work.md)).

| Stage | Skill or steps |
|---|---|
| Grill | `mattpocock-skills:grilling` (+ `domain-modeling` for terms), against your glossary and ADRs |
| Spec + tickets | steps in the brief: spec from `grill.md`, then one ticket per verifiable slice |
| Implement, bug repro + fix | steps in the brief: data shape first, smallest change, each behaviour test written first and shown failing before the change and passing after, proof on the real artifact; exempt, with the exemption named per box: docs-only or config-only changes that change no behaviour, a change only to how a screen looks (layout, styling, copy), where ui-check's screenshots at every check width are the proof and any behaviour the same box adds still needs its test, a spike the ticket calls one, and a pure refactor whose existing tests cover the moved code; verify grades a behaviour box with neither as medium; a bug is reproduced and gets a failing test first |
| Verify | 2–3 independent reviewers per the brief (correctness, security, spec fit), each finding rerun before it counts, + the project's verify skill (+ `ui-check` for UI) |
| PR | `ai-workflow:pr-flow`: `mattpocock-skills:pr` for the body, commit and title rules inline |

## Troubleshooting

**`ai-workflow` shows `✘ failed to load` with `Dependency "…" is not installed`.** A dependency marketplace is missing. Add it with its line from [step 2](#2-add-the-dependency-marketplaces), for example `claude plugin marketplace add cursor/plugins`. Adding it installs the missing dependency, and `claude plugin list` then shows `ai-workflow` enabled. Start a new session (or run `/reload-plugins` in an open one). Prefer this over `claude plugin install pstack@cursor-plugins`, which marks pstack as installed by you, so a later prune keeps it. If the marketplace is already listed, run `claude plugin marketplace update` and check again.

**The Skill tool refuses a pstack or Matt skill in a stage.** Skills whose frontmatter sets `disable-model-invocation` are user-only: you can type them, but the Skill tool refuses them, and a slash command written into a stage brief is not expanded. Stages never load them and never read their files by path; each brief describes the work instead. If a stage reports this error, its brief is wrong (`tests/harness/check.sh` guards against it): rebuild the brief from the current `briefs.md`.

**superpowers is disabled.** `setup-machine` disables it on purpose, because its TDD, planning and review skills overlap with Matt's and pstack's and would trigger alongside them. To turn it back on, run `claude plugin enable <its plugin id>` (find it with `claude plugin list`), but expect duplicate skills to compete. The `settings.json` from before the change is under `~/.claude/ai-workflow-backups/`.

**An update didn't change anything.** The plugin version didn't change. See [Updating](#updating).

**The orchestrator didn't dispatch.** Check for `orchestrator: off` in the project's `CLAUDE.md`, that you didn't say "do it here", and that you have a model setting (`/ai-workflow:model-setting`). A session whose first message starts with `[ai-workflow stage:` never dispatches. A session started from another session never orchestrates, so give the task to a session you started yourself.

**A stage asks about the plugin version.** Its brief's marker names a different ai-workflow version from the one installed, or none, so the brief may come from an old template. Update the plugin (see [Updating](#updating)) or have the orchestrator rewrite the brief from the current template, then answer go ahead.

## Dependencies

`ai-workflow` lists its three dependencies in `plugins/ai-workflow/.claude-plugin/plugin.json`. Claude Code installs them for you, but only from marketplaces you have added, which is why [step 2](#2-add-the-dependency-marketplaces) adds those three before the install adds this one:

| Dependency | Marketplace name |
|---|---|
| `mattpocock-skills@claude-plugins-official` | `claude-plugins-official` |
| `pstack@cursor-plugins` | `cursor-plugins` |
| `diagram-design@diagram-design` | `diagram-design` |

**If one is missing**, `ai-workflow` still installs, but it does not load, and neither do its core rules. The install prints a warning, and `claude plugin list` shows the error:

```text
Warning: dependency "pstack@cursor-plugins" was not installed (no marketplace you have added lists it). "ai-workflow" will not load without it
Status: ✘ failed to load
Error: Dependency "pstack@cursor-plugins" is not installed — run `claude plugin install pstack@cursor-plugins`, or check that its marketplace is added
```

The fix is to add the missing marketplace. That installs the dependency too, and `ai-workflow` loads. See [Troubleshooting](#troubleshooting).
 The marketplace allows dependencies from the three other marketplaces through `allowCrossMarketplaceDependenciesOn` in `.claude-plugin/marketplace.json`. Without that list, Claude Code would skip them. superpowers is not a dependency. Why they are hard dependencies: [ADR 0001](docs/adr/0001-hard-plugin-dependencies.md).

This plugin does not pin its dependencies. Each follows its own marketplace: `claude-plugins-official` pins mattpocock-skills to a commit, while pstack and diagram-design track the latest commit of `cursor/plugins` and `cathrynlavery/diagram-design`. Trusting those marketplaces is part of installing `ai-workflow`.

## Diagrams

The three images come from `docs/readme/gen.py` (diagram-design, default profile, `.diagram-design` at the repo root). After editing it, run `python3 -I docs/readme/gen.py` to rebuild the HTML next to it. Then export the PNGs with `/diagram-design:export-diagram`.
