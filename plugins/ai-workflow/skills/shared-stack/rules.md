# shared-stack rules

Read this file only after the shared-stack skill's check found the `- **Shared stack:**` line in the project's `CLAUDE.md`. The facts under that line (start, stop and gate commands, image naming, exclusive specs, machine limits) are this project's; the rules below say how to use them.

## The lock script

`<skill dir>` is the folder this file is in (the shared-stack skill's base directory). The script is `<skill dir>/stack-lock.sh`, in both the plugin install and a skills-only install. Call it `$LOCK` below. Run it from inside the repo, in any of its worktrees.

| Command | What it does |
|---|---|
| `$LOCK wait stack "t-<ticket>"` | Joins the queue and returns only when you hold the lock. Chain your run with `&&`. |
| `$LOCK take stack "t-<ticket>"` | One try. Exit 0 means you hold it. Exit 1 prints the holder, the hold time and your place in the queue. |
| `$LOCK release stack "t-<ticket>"` | Releases. Refused when the tag is not the holder's. |
| `$LOCK leave stack "t-<ticket>"` | Drops your queue entry at once. Run it when you stop waiting. |
| `$LOCK status` | Holders, hold times, queues, handover notes and the coordination file's path. |
| `$LOCK queued stack` | How many sessions are waiting. |
| `$LOCK dirty stack "t-<ticket>"` / `$LOCK clean stack "<tag in the note>"` | Leave a handover note, or clear it. `clean` removes the note only when the tag matches the one it names. |
| `$LOCK claim "t-<ticket>" "<worktree> · claims: <files> · holds: <locks or none>"` | Writes or replaces your claim line in the coordination file. |
| `$LOCK unclaim "t-<ticket>"` | Removes your claim lines and prints them; exits nonzero, removing nothing, if the file can't be rewritten. |
| `$LOCK release stack --force-unattributed` | Clears a lock dir that names no holder (status shows `unattributed`). Only when no session holds it. |

Your tag is `t-<ticket>`, where `<ticket>` is the `NN` of the ticket file `tickets/NN-slug.md` exactly as written, for example `t-10` or `t-07`. You may add a stage after a space (`t-10 verify`). Keep exactly the same tag for a whole wait, because the queue matches the exact tag. A tag may not hold a backslash or control characters. If you already hold the lock, `take` and `wait` answer `already held` at once. Tidy finds your leftovers by this tag.

Everything lives in `$(git rev-parse --git-common-dir)/ai-workflow/`: the lock dirs, the queues, the handover notes, `coord.md` (the coordination file) and `overrides/`. Every worktree of the repo sees the same files, and git never tracks them.

## Rules

1. **One stack per project per machine.** Never start a second database or a second copy of the stack, not even on other ports. Prove migrations on the shared database under the stack lock, or in unit tests.
2. **Work outside the lock first.** Run unit tests, typecheck, lint and mocked end-to-end runs in your worktree, without the stack. Take the stack lock only for real-stack runs, and batch them into one short hold.
3. **Stack lock, first come first served.** `$LOCK wait stack "t-<ticket>" && <gate command>` joins the queue and runs once you hold the lock. Keep the same tag for the whole wait. Release only your own lock, with your tag. Never chain a hold across tickets while someone waits (`$LOCK queued stack` is above 0). Run `leave` when you stop waiting. A hold past 45 minutes is written to the coordination file.
4. **Ship lock.** A separate `ship` lock covers merging and deploying to a shared environment, one session at a time: `$LOCK wait ship "t-<ticket>"`, then release it with the same tag.
5. **Branch images.** Anything you build from a worktree is tagged with your ticket, `<service>:t-<ticket>`, or as the project's image naming line says. `:latest` is built only from the base branch. After you take the lock, run `docker ps` (or the project's equivalent) and put anything not on `:latest` back first. Keep any compose override in `<git common dir>/ai-workflow/overrides/`, named `<name>.t-<ticket>.yml`, never in the repo. After you ship, delete your own tags and overrides.
6. **Hand over clean.** Before release, bring the stack back to `:latest`. If you keep your images because someone is waiting, run `$LOCK dirty stack "t-<ticket>"` first. The next taker sees the note, restores `:latest`, then runs `$LOCK clean stack "<tag in the note>"`.
7. **Shared test data.** A spec that rewrites rows other sessions use is exclusive (the project's exclusive specs line says which) and runs alone, in a second phase after the others. Never pick "the newest" row from a shared table. Seed per-ticket data with `t-<ticket>` in its name.
8. **Ports.** The shared stack keeps its fixed ports. Anything each worktree runs on its own (dev server, preview) takes a port offset from its ticket number, for example `3000 + <ticket>`, so worktrees never collide.
9. **Claims.** The coordination file has one claim line per session, starting with your tag: `- t-<ticket> · <worktree path> · claims: <files or areas> · holds: <locks or none>`. Read it before you touch anything shared, and update your line right after, always with `$LOCK claim` (never by editing the file), so no other session's line is lost. Never touch another session's worktree, scratchpad or claim line.
10. **Where locks live.** Lock dirs, queues and the coordination file live in the repo's git common directory, so every worktree sees them and nothing gets committed. In a multi-repo workspace, run `$LOCK` from the workspace repo, so every sub-repo's session shares one set of locks.

Respect the project's machine limits line (for example one stack on an 8 GB VM, no parallel image builds). When a limit and a rule above disagree, the limit wins: report it to the orchestrator.

## In tidy

The tidy skill runs `tidy.sh stack <ticket>` for each merged ticket. It removes that ticket's queue entries, claim lines, overrides in `overrides/*.t-<ticket>.y(a)ml` and the images tagged `t-<ticket>` that no container uses. It also removes the handover note left by `dirty` when the note names that ticket's tag, and holds a note that names another ticket. It holds everything while a lock is held by that ticket or names no holder, holds a queue entry polled within the TTL (a live waiter), and holds an image a container still uses. Report each HELD line. Never remove a held target by hand.

## Report

In your stage report, list each hold: the tag, when you took the lock and when you released it, and what ran under it. Name any handover note you left or cleared.
