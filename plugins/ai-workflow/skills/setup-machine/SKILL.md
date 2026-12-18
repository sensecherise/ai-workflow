---
name: setup-machine
description: Machine setup for ai-workflow. Asks for the model setting. On Claude Code it pins every pstack role to its default, writes the personal CLAUDE.md, disables superpowers and offers to turn on plugin auto-update; after a skills-only install (npx skills) it also writes the core rules. On Codex it writes the core rules into AGENTS.md and installs mattpocock-skills, pstack and diagram-design. On Cursor it writes a subagent file per stage and installs the same three. On Antigravity CLI it writes the core rules as an always-on rule and a subagent file per stage, and installs the same three. On Pi it writes the core rules into Pi's AGENTS.md and installs the same three. Use once per machine and harness, or to re-check one.
---

# setup-machine

The script does every read and write. You build the personal CLAUDE.md proposal and get the user's yes.

`<skill dir>` is the folder of this `SKILL.md`. On Claude Code it is `${CLAUDE_PLUGIN_ROOT}/skills/setup-machine`, or the base directory Claude Code shows when this skill loads (the only form after a skills-only install). On Codex it is the folder of the file Codex's skills list gives for this skill.

On Codex, skip to "On Codex" at the end, on Cursor to "On Cursor", on Antigravity CLI to "On Antigravity", and on Pi to "On Pi". Everything before them is for Claude Code.

```
S="<skill dir>/setup_machine.py"
python3 -I "$S" plan [--personal PATH] [--rule-only | --autoupdate-only | --core-rules-only]
python3 -I "$S" apply --plan DIGEST [--personal PATH] [--rule-only | --autoupdate-only | --core-rules-only]
```

**Core rules.** The plugin loads the core rules into every session through its SessionStart hook. A skills-only install (`npx skills add sensecherise/ai-workflow`) has no hook, so the plan carries a `rules/ai-workflow-core.md` line: Claude Code loads every file in `<config dir>/rules/` into every session. Skills-only means `claude plugin list --json` has no `ai-workflow@*` entry enabled outside project or local scope (user or synced scope loads in every session); a disabled entry, or one enabled only at project or local scope, loads no rules in other sessions. Then the line writes `<skill dir>/core-rules.md` (the plugin's `rules/core.md` under a line naming its version) there, behind a marker line with that version. When the plugin is enabled outside project or local scope, nothing is written, and a file of ours left from an earlier skills-only setup is `remove`d (backed up first), so the rules never load twice. A file of that name without our marker is refused, or left alone while the plugin is enabled. `--core-rules-only` plans this line alone and needs neither the model setting nor pstack, but it does need the `claude` CLI on PATH, to read the plugin listing. pstack is read from its plugin, or after `npx skills add cursor/plugins` from `<config dir>/skills/setup-pstack/`.

The pstack rule's role values come from the Claude Code default in the model setting (`ai-workflow:model-setting`). With no setting the rule line is `needs-setting`, which blocks `apply` like a `refuse`. `--rule-only` limits the plan to the pstack rule. `--autoupdate-only` plans only the auto-update setting (step 7) and needs neither the model setting nor the `claude` CLI.

`plan` writes nothing. `apply` writes only if the state still matches the digest and no line is `refuse`, and backs up every file it replaces or removes to `<config dir>/ai-workflow-backups/<UTC stamp>/`. If a write or a plugin disable fails part way, it rolls back what it already changed, keeps the backups, and exits with a `setup-machine:` message. Disabling superpowers goes through `claude plugin disable`, which rewrites all of `settings.json` in the CLI's own formatting: keys and values are kept, layout and key order may change, and the backup keeps the original. Don't hand-edit `settings.json` to avoid this.

## Steps

1. Check the model setting first: run `python3 -I "<skill dir>/../model-setting/model_setting.py" resolve claude-code default`. If it exits non-zero, load `ai-workflow:model-setting` (or `model-setting`, after a skills-only install) with the Skill tool and follow it, skipping its "Refresh the pstack rule" step, since this skill writes the rule. Then come back here. If it exits 0, check the `agent_model` it prints before this skill writes the pstack rule. Compare it with the `model` values your own `Agent` tool schema offers in this session, as model-setting's alias check does. If it is one of them, go on. If it is not, name it and tell the person that it breaks the terminal fallback, the pstack roles and the model pinned in every stage brief. Go on only on an explicit yes. Otherwise load the model-setting skill to change it, as above. If this session has no `Agent` tool, say that you could not check the model, then go on. Never write a model or effort yourself, and never use the suggested one unless the person chose it.
2. Run `plan` with no `--personal`. A non-zero exit with a `setup-machine:` message is a blocker: show it and stop. A `needs-setting` line means step 1 did not finish: go back to it.
3. If `CLAUDE.md` is `needs-proposal`, build a proposal in a temp file outside the config dir:
   - **Absent.** Copy `<skill dir>/personal-template.md`. Ask the user for each `{{...}}` value. Drop any section they skip. Keep the first-line marker.
   - **Present without the marker.** Read it. Sort each `##` section:
     - **Shared, drop.** Secrets, security/OWASP, git/commits/branching/default branch, docs format, dependent artifacts, model or effort tables, ask-via-orchestrator, diagrams, UI check, PR format, cross-repo contracts, grill visuals, graphify, reuse-before-create. Core rules or stage skills cover these.
     - **Personal, keep.** Greeting, accounts or approval identity, time-boxed tool or seat exceptions.
     - **Project-specific, list.** Anything naming one project's paths, singletons or glossary links. Tell the user to move each into that project's CLAUDE.md. The backup keeps the original, so nothing is lost.
     Write the kept sections under the template's marker and header.
4. Run `plan --personal <tmp>`. Show the user the full output verbatim, every diff included. Ask for a yes. There is no partial apply: if they want only some changes, say so and stop.
5. On yes, run `apply --plan <digest> --personal <tmp>` with the digest from step 4. If it says the state changed, go back to step 4.
6. Run `plan` again. Show that it reports `nothing to change`.
7. Offer auto-update, even when an earlier step stopped: this step needs neither the model setting nor the `claude` CLI. Skip it on a skills-only install, when `claude plugin list --json` has no `ai-workflow@*` entry enabled outside project or local scope: there is no ai-workflow marketplace to update. Tell the person the skills update with `npx skills update`, and that this skill runs again after it. Claude Code updates a third-party marketplace's plugins only when the marketplace has `autoUpdate` on, and it is off by default. Run `plan --autoupdate-only`.
   - `[unchanged]`: auto-update is already on. Say so and go on.
   - `[create]` or `[replace]`: show the output verbatim and ask whether to turn auto-update on. The plan shows only the `extraKnownMarketplaces["ai-workflow"]` entry before and after, never the rest of `settings.json`, which can hold secrets in `env`. Within the entry it shows only the source type, `ref`, and a `repo` or `url` that holds no credential: a `repo` with no `@`, `?` or `#`, or a `url` that is `user@host:path`, `file:///path`, or a network URL whose only userinfo is a plain user name over `ssh://` (such as `ssh://git@host/...`). Neither may hold a query string or fragment; a `url` with no `@` is shown without them. Every other value is `***`, since a source can carry headers or tokens, and over https a user name can be a token. An existing entry keeps its source (for example `ref: develop`), and only `autoUpdate` is set. With no entry, the source Claude Code already registered is copied, else the released `sensecherise/ai-workflow` source is used. A registered source is never copied, and that is a refusal, when it carries credentials (`headers`, `headersHelper`, a query string, a fragment, a password in userinfo, or any userinfo on a URL that isn't `ssh://`) or when its `repo` or `url` can't be shown safely by the rule above. Other keys and their order are kept, and the file keeps its own indent and line ends. A symlinked config dir (a dotfiles setup) is followed, and the plan's `config dir:` line shows where it resolves; only `settings.json` itself must not be a symlink. On yes, run `apply --autoupdate-only --plan <digest>`, then `plan --autoupdate-only` again to show `nothing to change`.
   - `[refuse]`: show the reason and skip this step. The file is left alone (a symlink, read-only, a file over 1 MiB, invalid JSON, a leading byte-order mark, not an object, nested more than 64 deep, an `ai-workflow` entry of the wrong shape, a `url` that isn't a valid URL, or a registered source that carries credentials or can't be shown safely). For a refused registered source, point the person to the `/plugin` toggle below.
   - On no, or after a refusal, tell the person how to update without it: `claude plugin marketplace update ai-workflow`, then `claude plugin update ai-workflow@ai-workflow`, then a new session. Or, inside a session, `/plugin` → Marketplaces → `ai-workflow` → turn on auto-update.
   Auto-update runs within about ten minutes of the first message in an interactive session. The new version loads in the next session or after `/reload-plugins`, and only a version bump updates the plugin. `DISABLE_AUTOUPDATER`, `DISABLE_UPDATES` and `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` switch it off unless `FORCE_AUTOUPDATE_PLUGINS=1` is set. If any is set in this session's environment, say so.
8. Tell the user a new session is needed for the rule and CLAUDE.md to load, and that re-running this skill is safe. After a skills-only install, also tell them to re-run it after `npx skills update`, so `rules/ai-workflow-core.md` carries the new version.

A `refuse` line names its reason, and any `refuse` blocks the whole apply. For a proposal, fix it and re-plan. For a symlink, the script will not write through it: tell the user, and stop. Nothing applies until they replace the link with a regular file.

In a dispatched stage session, send every question to the orchestrator instead of the user, per the core rules.

## On Codex

`codex_setup.py` does every read, write and install. It manages two things:

- The core rules, as a marked block in `${CODEX_HOME:-$HOME/.codex}/AGENTS.md`, which Codex loads into every session. The block's begin line carries the plugin version. Text outside the block is never changed.
- mattpocock-skills, pstack and diagram-design. Codex plugins can't declare dependencies, so each missing one is installed from its fixed upstream marketplace: `mattpocock/skills`, `cursor/plugins` and `cathrynlavery/diagram-design`.

```
C="<skill dir>/codex_setup.py"
python3 -I "$C" plan
python3 -I "$C" apply --plan DIGEST
python3 -I "$C" check
```

1. Check the model setting: run `python3 -I "<skill dir>/../model-setting/model_setting.py" resolve codex default`. If it exits non-zero, load `ai-workflow:model-setting` and follow it, then come back here. Never write a model or effort yourself, and never use the suggested one unless the person chose it.
2. Run `plan`. A non-zero exit with a `codex_setup:` message is a blocker: show it and stop.
3. Show the full output verbatim, the `AGENTS.md` diff and every install command with its source included. Ask for a yes. There is no partial apply.
4. On yes, run `apply --plan <digest>`. If it says the state changed, go back to step 2. An install that fails stops the run. Installs already done stay, since a plugin install can't be rolled back. Show the message, and re-run `plan` once the cause is fixed.
5. Run `check`. Show that it exits 0.
6. Tell the person to start a new Codex session, so the rules and the new plugins load. Re-running this skill after a plugin update refreshes the rules block.

A `refuse` line names its reason and blocks the whole apply. A plugin that is installed but disabled is refused: tell the person to enable it in Codex. For a symlinked `AGENTS.md` or broken block markers, the script will not write: tell the person, and stop. It reads only the `ai-workflow@ai-workflow` entry. It refuses while that entry is missing or disabled, or while a second `ai-workflow@*` entry is enabled, since Codex would load two copies: show the line, whose fix it names, and stop.

## On Cursor

`<skill dir>` is `$HOME/.cursor/plugins/local/ai-workflow/skills/setup-machine`. `cursor_setup.py` does every read, write and install. It manages:

- One subagent file per dispatched stage, `$HOME/.cursor/agents/ai-workflow-<stage>.md`, with the model and effort the model setting's `cursor` section gives that stage. The orchestrator dispatches each stage to its file. A file of that name without the `<!-- ai-workflow:stage-agent -->` marker is someone else's and is never replaced.
- mattpocock-skills and diagram-design. Cursor plugins can't declare dependencies, so each missing one is cloned from its fixed upstream repo (`mattpocock/skills`, `cathrynlavery/diagram-design`) into `$HOME/.cursor/plugins/local/<name>`, where Cursor's editor loads local plugins.
- pstack, which is in Cursor's own marketplace. The person installs it in the editor: the plan shows it as `manual`, and `check` fails until pstack is found.

The core rules need no file: the plugin's own `sessionStart` hook adds them to every Cursor session.

```
C="<skill dir>/cursor_setup.py"
python3 -I "$C" plan
python3 -I "$C" apply --plan DIGEST
python3 -I "$C" check
```

1. Check the model setting: run `python3 -I "<skill dir>/../model-setting/model_setting.py" resolve cursor default`. If it exits non-zero, load the `model-setting` skill and follow it, then come back here. Never write a model or effort yourself, and never use the suggested one unless the person chose it.
2. Run `plan`. A non-zero exit with a `cursor_setup:` message is a blocker: show it and stop.
3. Show the full output verbatim, every stage-file diff, install command and source, and any `manual` or `note` line included. Ask for a yes. There is no partial apply.
4. On yes, run `apply --plan <digest>`. If it says the state changed, go back to step 2. An install that fails stops the run. Installs already done stay, since a clone can't be rolled back. Show the message, and re-run `plan` once the cause is fixed.
5. For a `manual` line, ask the person to do that step in the editor. Then run `check` and show its output. It exits 0 when everything is in place.
6. Tell the person to start a new Cursor chat (or `agent` session), so the rules, stage files and new plugins load. Re-running this skill after a plugin update or a model-setting change refreshes the stage files.

A `refuse` line names its reason and blocks the whole apply. It refuses while the copy in `$HOME/.cursor/plugins/local/ai-workflow` is missing or is another version than the `cursor_setup.py` you run. Run from that copy, it compares the copy with itself and can't see an old copy; after an update, run `plan` from the fresh checkout to catch one (README "Update"). It also refuses for that copy or a dependency's folder in `plugins/local` when it is a symlink pointing outside that folder (Cursor skips it), for a stage file without the marker or reached through a symlink, and for a dependency folder that exists but holds no skill of that plugin. A `note` line never blocks. It names ai-workflow or a dependency that Claude Code has enabled, which Cursor also loads while its "Include third-party Plugins, Skills, and other configs" setting is on. Show it, and let the person choose.

## On Antigravity

`<skill dir>` is `$HOME/.gemini/config/plugins/ai-workflow/skills/setup-machine`. `antigravity_setup.py` does every read, write and install, all under agy's global config folder `$HOME/.gemini/config`. It manages:

- The core rules, as `rules/ai-workflow-core.md`: the plugin's `rules/core.md` under `trigger: always_on` frontmatter and a marker line that carries the plugin version. agy loads an always-on rule into every session.
- One subagent file per dispatched stage, `agents/ai-workflow-<stage>.md`. Its `model:` is the stage's model when the model setting's `antigravity` section names `flash_lite`, `flash` or `pro`, and `inherit` otherwise. A subagent takes no effort. The orchestrator dispatches each stage to its file. A rule or stage file of that name without its ai-workflow marker is someone else's and is never replaced.
- mattpocock-skills, pstack and diagram-design. Antigravity plugins can't declare dependencies, and none of the three has the root `plugin.json` that `agy plugin install` needs. So each missing one is cloned from its fixed upstream repo (`mattpocock/skills`, `cursor/plugins`, `cathrynlavery/diagram-design`) into `ai-workflow-deps/<name>`. Its skill folders are then added as `entries` to `skills.json`, which agy reads to load skills from another folder. Existing `skills.json` keys and entries are kept; ours are only ever added.

```
A="<skill dir>/antigravity_setup.py"
python3 -I "$A" plan
python3 -I "$A" apply --plan DIGEST
python3 -I "$A" check
```

1. Check the model setting: run `python3 -I "<skill dir>/../model-setting/model_setting.py" resolve antigravity default`. If it exits non-zero, load the `model-setting` skill and follow it, then come back here. Never write a model or effort yourself, and never use the suggested one unless the person chose it.
2. Run `plan`. A non-zero exit with an `antigravity_setup:` message is a blocker: show it and stop.
3. Show the full output verbatim: the rule diff, every stage-file and `skills.json` diff, each install command with its source, and every `[note] no effect on antigravity` line. Tell the person those values are saved but do nothing on Antigravity. Ask for a yes. There is no partial apply.
4. On yes, run `apply --plan <digest>`. If it says the state changed, go back to step 2. An install that fails stops the run and leaves `skills.json` unchanged. Clones already done stay, since a clone can't be rolled back. Show the message, and re-run `plan` once the cause is fixed.
5. Run `check`. Show that it exits 0.
6. Tell the person to start a new agy session, on the default model and effort from the model setting, so the rule, stage files and skills load. Re-running this skill after a plugin update or a model-setting change refreshes the rule and the stage files.

A `refuse` line names its reason and blocks the whole apply. It refuses while `plugins/ai-workflow` is missing or is another version than the `antigravity_setup.py` you run; the line names the `agy plugin install` command. Run from the installed copy, it compares the copy with itself and can't see an old copy; after an update, run `plan` from the fresh checkout to catch one (README "Update"). It also refuses in these cases:
- `plugins/ai-workflow`, or a dependency's folder in `ai-workflow-deps`, is a symlink pointing outside its folder;
- `ai-workflow-deps` itself is a symlink;
- a rule or stage file has no marker, or is reached through a symlink;
- `skills.json` is a symlink, is larger than 1 MiB, is not valid JSON, starts with a byte-order mark, is nested more than 64 deep, or has `entries` that are not a list of objects, when a dependency needs an entry in it (when every dependency is found elsewhere, `skills.json` is left alone);
- a dependency folder exists but holds no skill of that plugin.

When `skills.json` is rewritten, it keeps its indent and line ends, but a `\uXXXX` escape is written as the character it stands for.


## On Pi

`<skill dir>` is the folder of the `location` Pi's skills list gives for this skill: `<package folder>/plugins/ai-workflow/skills/setup-machine`, where `<package folder>` is the folder `pi list` prints for ai-workflow. `pi_setup.py` does every read, write and install, all under Pi's agent folder, `$PI_CODING_AGENT_DIR` or else `~/.pi/agent`. It manages:

- The core rules, as a marked block in `AGENTS.md` there, which Pi loads into every session, a `pi -p` stage included. The block's begin line carries the plugin version. Text outside the block is never changed.
- mattpocock-skills, pstack and diagram-design. Pi packages can't declare other Pi packages as dependencies, and none of the three ships a Pi manifest. So each missing one is cloned from its fixed upstream repo (`mattpocock/skills`, `cursor/plugins`, `cathrynlavery/diagram-design`) into `ai-workflow-deps/<name>`. Its skill folders are then added to `skills` in `settings.json`, which Pi reads to load skills from another folder. Every other setting is kept; our paths are only ever added. A dependency whose skills are already in `<agent folder>/skills` or `~/.agents/skills` is left alone.

There are no stage files: the orchestrator starts each stage as its own `pi -p` with the stage's model and thinking level.

```
P="<skill dir>/pi_setup.py"
python3 -I "$P" plan
python3 -I "$P" apply --plan DIGEST
python3 -I "$P" check
```

1. Check the model setting: run `python3 -I "<skill dir>/../model-setting/model_setting.py" resolve pi default`. If it exits non-zero, load the `model-setting` skill and follow it, then come back here. Never write a model or effort yourself, and never use the suggested one unless the person chose it.
2. Run `plan`. A non-zero exit with a `pi_setup:` message is a blocker: show it and stop.
3. Show the full output verbatim: the `AGENTS.md` diff, the `settings.json` diff and each install command with its source. Ask for a yes. There is no partial apply.
4. On yes, run `apply --plan <digest>`. If it says the state changed, go back to step 2. An install that fails stops the run and leaves `settings.json` unchanged. Clones already done stay, since a clone can't be rolled back. Show the message, and re-run `plan` once the cause is fixed.
5. Run `check`. Show that it exits 0.
6. Tell the person to start a new `pi` session (or run `/reload`), so the rules and skills load. Re-running this skill after a package update refreshes the rules block.

A `refuse` line names its reason and blocks the whole apply. It refuses while `pi list` shows no user package whose folder holds ai-workflow's `package.json`, or shows two (Pi would load every skill twice), or shows one at another version than the `pi_setup.py` you run; the line names the `pi install`, `pi remove` or `pi update` command. Run from the installed copy, it compares the copy with itself and can't see an old copy; after an update, run `plan` from the fresh checkout to catch one (README "Update"). It also refuses in these cases:
- Pi's agent folder is absent, because Pi has never run;
- the model setting has no `pi` section (`needs-setting`);
- `AGENTS.md` is a symlink, or its block markers are broken;
- `ai-workflow-deps` itself, or a dependency's folder in it, is a symlink pointing outside it;
- `settings.json` is a symlink, is larger than 1 MiB, is not valid JSON, starts with a byte-order mark, is nested more than 64 deep, or has `skills` that is not a list of strings, when a dependency needs a path in it;
- a dependency folder exists but holds no skill of that plugin.

When `settings.json` is rewritten, it keeps its indent and line ends, but a `\uXXXX` escape is written as the character it stands for.
