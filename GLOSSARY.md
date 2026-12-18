# Glossary

Terms used across ai-workflow. Use these words in specs, tickets, rules and PRs.

**Orchestrator**
The default role of every top-level session (unless its first message is a stage brief, or the project sets `orchestrator: off`). Only a top-level session orchestrates. It grills, answers, reads and makes one-line edits to its own records itself (the INDEX line, `grill.md`, the lows-round line), routes each task by type, dispatches every pipeline stage to a stage session however small the task, and relays stage sessions' questions. It commits the grill records on `<NNN>-grill`, in its own worktree, only until the spec stage starts; after that it never writes to that branch, and the lows-round line goes in the route line on every route. It never writes feature code.
_Avoid_: main session, coordinator.

**Top-level session**
A session the person started themselves, not one started by another session and not an `Agent` subagent.
_Avoid_: root session, parent session.

**Harness**
The program that runs agent sessions: Claude Code, Codex, Cursor, Antigravity CLI or Pi. Not the model, and not the vendor.
_Avoid_: tool, client, platform, vendor.

**Adapter**
The files that let the workflow load and dispatch on one harness.
_Avoid_: port, integration, connector.

**Harness limit**
A live check that fails only because of the harness itself, not our adapter. It is named in the README, ADR 0008 and the harness file, with a guard that tells the person; an adapter failure is fixed instead.
_Avoid_: harness bug, known issue.

**Model setting**
A person's per-machine choice of default model and effort for each harness, with optional overrides for named stages. Never part of a project.
_Avoid_: model config, model profile.

**Harness file**
The one file per harness, beside the orchestrate skill, that gives the harness-specific steps the shared skills name: how to dispatch, read the installed version, ask a question and make worktrees.
_Avoid_: harness guide, platform file.

**Reduced form**
How the workflow runs on a harness that can't give a stage subagent its own model or effort: the session's own model and effort carry the default, and the values with no effect are named to the person.
_Avoid_: degraded mode, fallback mode.

**Stage session**
A fresh session (desktop `start_session`, an `Agent` subagent in a plain terminal or when the desktop refuses a start on a turn a stage's message or an automated event began, or the harness's own subagent on Codex, Cursor and Antigravity CLI) that runs one pipeline stage on the model and effort the person's model setting names for that stage. It never asks the person directly; questions go to the orchestrator.
_Avoid_: worker, child session.

**Pipeline**
The ordered stages a task runs through. A feature runs grill → spec + tickets → docs PR → merge (auto) → prune → implement → verify → PR → merge (auto) → tidy → tidy PR → merge (auto) → prune, with one implement-to-prune run per ticket. Bugs and chores run shorter routes; a chore with no verify shows plain `merge`, which the person does.

**Docs PR**
The PR that lands a feature's folder (`grill.md`, `spec.md`, `tickets/`, visuals) and its INDEX line on the base before any implement stage starts. The PR stage opens it from the spec branch. It has no verify: the orchestrator's recheck of the spec stage's report at the PR's head is its merge gate, and it merges like the route's own merge. No tidy follows it; the orchestrator prunes `<NNN>-grill`, the spec branch and its own branch, then starts the first implement. Chore and bug routes have none.
_Avoid_: spec PR, docs-only PR.

**Route**
Which stages a task runs, picked by its type: feature, bug or chore.

**Auto-advance**
The orchestrator starting the next stage on the route as soon as a stage reports and its evidence checks out, without asking: the person's go-ahead on the route line covers every stage in it, `merge (auto)` included (ADR 0011). It stops for a stage's question, a decision the route didn't settle, a HELD line, a guard mismatch or anything outside the route.
_Avoid_: autopilot.

**Core rules**
The short rule file (`rules/core.md`, about 2 KB) that loads into every session: secrets, security, git, complete changes, docs, sessions and models, diagrams.
_Avoid_: global rules.

**Skills-only install**
ai-workflow's skills installed without the plugin, by `npx skills add`, which copies only each skill's own folder. On Claude Code it means `claude plugin list --json` has no `ai-workflow@*` entry enabled outside project or local scope (an entry at user or synced scope loads in every session). Every skill reads only its own folder or a sibling ai-workflow skill; on Claude Code, `setup-machine` writes the core rules that the plugin's hook would load (ADR 0012).
_Avoid_: npx install, lite install.

**Stage skill**
A skill holding the rules for one stage (`ui-check`, `pr-flow`, `contracts`, `diagrams`, `tidy`, `shared-stack`). It loads only when a stage brief names it.

**Stage brief**
The prompt the orchestrator writes when it dispatches a stage session. Its first line is the stage marker `[ai-workflow stage: <stage> · <feature folder> · v<version>]`, which tells the new session it is a stage session and must not dispatch. The version is the installed plugin's. A stage session checks it against its own before acting; where a stage runs as a subagent (the terminal fallback, and the subagents of other harnesses), the orchestrator also checks it before dispatch. Then the goal, the feature folder, the stage skills to use, and what done looks like. A brief never names a skill whose frontmatter sets `disable-model-invocation` (most of pstack's, and some of Matt's), and never sends a stage to read one's files by path, because the Skill tool refuses those skills and asks that their workflow not be copied. The brief states that stage's work itself instead (ADR 0010).

**Start ref**
The branch (`refs/heads/<branch>`) and commit a stage brief says its stage must start at. A fresh stage worktree that is elsewhere resets to it before any work.

**Evidence target**
One ticket file in another feature's folder that a tidy brief names, with evidence for tidy to append at its end. The only file outside its own feature that tidy may change.

**Feature folder**
`docs/work/<NNN-slug>/` holding one piece of work's `grill.md`, `spec.md` and `tickets/`. It exists only while the work is live.
_Avoid_: spec folder, plan folder.

**Work index**
`docs/work/INDEX.md`: one line per live feature folder, plus closed lines with their PR link. Agents read it first.

**Tidy**
The stage after merge. Full tidy closes a whole feature: it promotes lasting decisions to ADRs and the glossary, deletes the feature folder, closes its work-index line, prunes its worktrees and branches, and removes dead files. Partial tidy closes one merged ticket while its feature stays open, and keeps the folder. The orchestrator removes the stage branches and worktrees tidy cannot, after tidy's own PR merges.
_Avoid_: cleanup, archive.

**Workspace repo**
A folder holding several git repos (for example a backend, a frontend and a mobile app, each its own repo) turned into its own small git repo, which tracks only the map, `contracts/` and `docs/work/` and ignores every sub-repo.

**Shared stack**
The one running copy of a project's services on a machine (database, containers, gateways) that every worktree's sessions use. Never duplicated.
_Avoid_: environment, local env.

**Stack lock**
The first-come-first-served lock a session holds while it runs anything against the shared stack. Taken with `stack-lock.sh wait stack "t-<NN>"` (`<NN>` from the ticket file name, optionally followed by a space and the stage), released with the same tag.

**Ship lock**
The lock a session holds while it merges or deploys to a shared environment.

**Hold**
One period of holding the stack lock. Kept short by running everything that doesn't need the stack beforehand.

**Branch image**
A container image built from a worktree, tagged with its ticket (`<service>:t-<ticket>`). Only the base branch builds `:latest`.

**Coordination file**
The file under the repo's git common directory that lists each session's ticket, worktree, claimed files and held locks.

**Personal layer**
`~/.claude/CLAUDE.md` on one person's machine, about 15 lines: things true only for that person (greeting, accounts, seat windows).
