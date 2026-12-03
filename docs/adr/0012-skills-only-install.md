# Skills-only install: every skill carries what it reads, and setup-machine writes the core rules

ai-workflow installs two ways. On Claude Code, the plugin installs with one command, `claude plugin install ai-workflow --marketplace sensecherise/ai-workflow`, after the three dependency marketplaces are added. On any agent, `npx skills add sensecherise/ai-workflow` (skills CLI 1.10.0) installs the skills only. That CLI finds the skills through `.claude-plugin/marketplace.json`, then copies each skill's own folder to `<skills dir>/<sanitized frontmatter name>`. It copies nothing else: no hooks, no `rules/`, `templates/` or `scripts/`, no manifest, and no symlink that points outside the skill.

So a skill may read only files in its own folder, or in a sibling ai-workflow skill through `<skill dir>/../<skill>/`. A sibling path resolves the same way in both layouts, because every folder is named after its skill and the README says to install all 14. Concretely:

- `templates/` moved into `skills/setup-project/templates/`, its only reader.
- `scripts/stack-lock.sh` moved into `skills/shared-stack/`. tidy finds it as its sibling.
- `rules/core.md` stays the one source. `skills/setup-machine/core-rules.md` is a generated copy, with the plugin version on its first line. `.github/scripts/sync-core-rules.sh` writes it, and `release-version.sh`, and with it CI's release suite, fails when the copy is missing, stale or edited.
- Nothing loads the core rules without the plugin's SessionStart hook. On Claude Code, `setup-machine` writes them to `<config dir>/rules/ai-workflow-core.md` under a versioned marker, through its usual plan/apply, digest and backup path. When `claude plugin list` shows an `ai-workflow@*` enabled outside project or local scope, it writes nothing, and it removes a file of ours left from a skills-only setup, so the rules never load twice. `--core-rules-only` plans that file alone. pstack is read from `<config dir>/skills/setup-pstack/` when no pstack plugin is installed.
- Skills-only, everywhere it is decided, means `claude plugin list` has no `ai-workflow@*` enabled outside project or local scope (user and synced scope load in every session): a disabled entry, or one enabled only at project or local scope, loads no core rules in other sessions. Then the Claude Code harness file takes the skills folder as `<installPath>/skills`, the version from `core-rules.md`, and skill names without a plugin prefix. The core rules point stage sessions at the version on the first line of `rules/ai-workflow-core.md`.
- Codex, Cursor and Antigravity keep needing their plugin install for the core rules, the stage files and the version check. Their setups read a manifest two folders up. They now refuse unless it is ai-workflow's, instead of reading an unrelated `plugin.json` in a skills-only tree.
- No skill sets `metadata.internal`. The CLI skips internal skills unless `INSTALL_INTERNAL_SKILLS=1`, and every ai-workflow skill is either typed by the person or named in a stage brief. Hiding one would break dispatch.

## Considered Options

- Copy each shared file into every skill that reads it. Dropped: copies drift. The one copy kept (the core rules) has a check that fails on drift.
- Symlink the shared files into the skills. Dropped: the CLI skips a symlink that leaves the skill folder.
- Move `rules/core.md` into setup-machine and point the hooks there. Dropped: it changes the plugin's hook paths, two hook scripts and their tests for no gain over a checked copy.
- Make the npx route the only one. Dropped: Claude Code's plugin gives the hook, dependencies and auto-update, which skills alone can't.
- Drop the hard dependencies so the one command stands alone (ADR 0001). Not taken here. Claude Code adds no marketplace for a dependency, so the one command alone leaves ai-workflow `✘ failed to load` until the three marketplaces are added.

## Consequences

- `tests/skills/refs.py` resolves the `../` paths a skill names (from the skill folder, `$SELF_DIR` or `$HERE`), plugin-root paths (`${CLAUDE_PLUGIN_ROOT}/`, `$CLAUDE_PLUGIN_ROOT/`, `$PLUGIN_ROOT/`, `<installPath>/`), and Python `os.path.join` calls whose parts are all string literals on a base of `HERE`, `PLUGIN_ROOT` or a `dirname` of `__file__`. It fails on one outside the skill folders unless an `ALLOWED` entry (file, literal, reason) names it, and it fails when a folder isn't the name the CLI installs it under. A path built another way (a join with a variable part, `pathlib`) is not found. `tests/skills/check.sh` proves that eleven mutations fail it. It then runs setup-machine, model-setting and the Codex, Cursor and Antigravity setups from a copy laid out as the CLI lays it out. CI runs it.
- After `npx skills update`, the skills carry the new version at once, but `rules/ai-workflow-core.md` keeps the old rules until the person re-runs `setup-machine`. So on a skills-only install the Claude Code harness file has a pre-dispatch check: `setup_machine.py plan --core-rules-only` must show `[unchanged]`, or the orchestrator dispatches nothing and asks for `setup-machine`.
- A plugin enabled only at project or local scope next to a skills-only setup loads the core rules twice in that one project, from its hook and from `rules/ai-workflow-core.md`. Accepted: everywhere else the file is the only source.
- In a skills-only install, setup-machine skips the auto-update offer (there is no marketplace) and reads pstack only from the global skills folder, so the README asks for a global `npx skills` install.
- `npx skills add sensecherise/ai-workflow` needs the repository to be public.
- Not yet shown live: that a Claude Code session loads `rules/ai-workflow-core.md` from the config dir, and that an orchestrator on a skills-only install dispatches end to end.

Source: chore/install-routes, plugin 0.12.6, decisions Q1 and Q2.
