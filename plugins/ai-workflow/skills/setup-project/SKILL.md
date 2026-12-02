---
name: setup-project
description: Per-repo setup for ai-workflow. Writes the project CLAUDE.md block (stack, verify commands, base branch, UI widths, and the shared stack's facts when there is one), docs/work/INDEX.md and, for a monorepo or multi-repo workspace, the matching layout. Use once per repo, or to re-check one.
---

# setup-project

The script does every read and write. You gather the answers, show the plan and get the user's yes.

`<skill dir>` is the folder of this `SKILL.md`: `${CLAUDE_PLUGIN_ROOT}/skills/setup-project` in the plugin, or the base directory Claude Code shows when this skill loads (the only form in a skills-only install).

```
S="<skill dir>/setup_project.py"
python3 -I "$S" detect
python3 -I "$S" plan --answers <answers.json>
python3 -I "$S" apply --answers <answers.json> --plan DIGEST
```

All three act on the current directory (`--root DIR` for another). `plan` writes nothing. `apply` writes only if the state still matches the digest, and backs up every file it replaces under `$(git rev-parse --git-common-dir)/ai-workflow/backups/`.

## Steps

1. Run `detect`. A `refuse` entry is a blocker: show it and stop. Show every `layout_notes` entry to the user.
2. Build the answers file in a temp folder outside the repo. If `previous_answers` is set, start from it and ask nothing again unless the user wants a change.
   - `layout`: `layout_detected`. For `workspace`, offer the workspace-repo layout: this folder becomes its own small git repo that tracks only `CLAUDE.md`, `AGENTS.md`, `.claude/`, `GLOSSARY-MAP.md`, `README.md`, `contracts/` and `docs/`, and ignores every sub-repo and `.env*`. `detect` only offers this when the folder is not a repo with its own files. Yes sets `git_init: true`. On no, stop and tell the user to run this skill inside each sub-repo instead.
   - `contexts`: `contexts_detected`, each with a one-line `scope` you infer from its README or manifest. Empty for `single`. For a `monorepo` with no `contexts_detected`, ask the user which packages there are. If they name none, keep it empty: the plan says the map is seeded with no lines. If it is not really a monorepo, use `single`.
   - `stack`: languages, frameworks and datastores, inferred from manifests. One line.
   - `verify`: the commands that prove a change works (test, typecheck, lint, build), taken from package scripts, Makefile or CI config.
   - `base_branch` and `create_develop`: ask once, "Does this repo work off a `develop` branch?" Recommend yes when `git.develop_local` or `git.develop_remote` is true, else no. Yes gives `develop` and `create_develop: true`. No gives `git.default_branch` and `false`.
   - `ui_widths`: `[1280, 1440, 1920]` unless the user names others (for example a mobile-first app).
   - `verify_skill`: the first of `verify_skills`, else `null`.
   - `shared_stack`: ask once, only when `shared_stack_asked` is false: "Do parallel sessions share one running stack here (database, containers, gateways)?" Recommend yes when you see a compose file or a database in the manifests. No gives `null`, and the block then says nothing about it. Yes gives an object with exactly these keys, each one line with no backticks:
     - `start`, `stop`: the commands that bring the stack up and down.
     - `gate`: the command for a real-stack run, the one sessions run under the stack lock.
     - `images`: how branch images are named, for example `<service>:t-<ticket>; :latest only from develop`, else `null`.
     - `exclusive`: which specs rewrite shared rows and must run alone, for example `specs tagged @exclusive`, else `null`.
     - `limits`: machine limits, for example `8 GB VM: one stack, no parallel image builds`, else `null`.
     Infer what you can from compose files, package scripts and the Makefile, and confirm it with the rest. An existing answer, `null` included, is never asked again.
   Confirm the inferred values with the user in one message, the develop question included.
3. Run `plan`. Show the user the full output verbatim, every diff included. Ask for a yes. There is no partial apply.
4. On yes, run `apply` with the digest from step 3. If it says the state changed, go back to step 3.
5. Run `plan` again. Show that it reports `nothing to change`.
6. Agent docs. `plan` and `apply` in steps 3 to 5 already cover them, with the same backup and symlink refusal as every other file, so never write them by hand:
   - `docs/agents/issue-tracker.md` is seeded from `<skill dir>/templates/issue-tracker-docs-work.md` when absent, so tickets go to `docs/work/`, never `.scratch/`. An existing tracker is never rewritten. If `plan` notes that it does not point at `docs/work/`, tell the user, who decides whether to replace it by hand.
   - The `## Agent skills` section from `<skill dir>/templates/agent-skills-section.md` is appended to `CLAUDE.md` after the ai-workflow block, never inside it, when the file has no such heading outside the block.
   Nothing else is written under `docs/agents/`.
7. Verify skill. If `verify_skill` is `null`, offer to create one. The user may decline. On yes, write `.claude/skills/verify-<app>/SKILL.md` yourself, `<app>` being the repo's short name. The verify stage runs it to prove a change works in this app, so it says:
   - Frontmatter: `name: verify-<app>`, and a description saying it proves a change works in this app and is used in verify and implement stages.
   - Start: how to bring the app up for a check, from `stack` and, when there is a shared stack, its `start` command under the stack lock.
   - Checks: the `verify` commands in order, each with what passing looks like.
   - Real surface: how to exercise a change where a user meets it (the URL, CLI command, endpoint or job), and what to keep as evidence (the output, a screenshot through `ai-workflow:ui-check` for UI).
   - Stop: how to stop what it started.
   Take every command from the repo (package scripts, Makefile, CI config). Ask the user for any you could not find; never guess one. Name an env var a command needs, never its value. Show the file to the user and write it only on their yes. Then go back to step 2 with that path as `verify_skill`, and run steps 3 to 5 again to record it.
8. Tell the user to review and commit the new files on a feature branch, and to push `develop` themselves if `apply` created it. In a workspace repo with no commit yet and the answer `develop`, `apply` itself makes the initial commit of the files it wrote, on the default branch (usually `main`), and branches `develop` from it. This is the one commit setup-project makes, it is shown in the plan, and it is deliberate: `develop` needs a commit to branch from, and an empty new repo has nothing else on `main`. If that commit fails (no git identity, signing, a hook), `apply` stops with a `setup-project:` error, and the next run plans the commit and `develop` again.

A `refuse` line names its reason. A symlinked target or a `CLAUDE.md` with broken markers is edited by hand. Text outside the `<!-- ai-workflow:project begin -->` and `end` markers is never changed.

In a dispatched stage session, send every question to the orchestrator instead of the user, per the core rules.
