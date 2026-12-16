# 007 grill: feature docs reach every stage

Every decision below was taken by the orchestrator under Cherise's standing rule ("from now when
having questions, follows your recommendation choice"), not answered by Cherise in their own words.

## Problem

Every stage starts in a fresh worktree. The orchestrator may never commit on the base branch, yet
the spec + tickets brief and the implement brief both start from the base. So `grill.md` has no
documented path to the spec stage, and `spec.md` and the tickets have none to implement. In 006 the
orchestrator bridged it by hand with a branch chain (006-grill → spec → t01 → … → t05, one PR).
Fix round 2 of 006 wrote that chain into the plugin, and its re-verify found four mediums, so it
was scoped back. They are this feature's acceptance test:

1. The chore route lost its implement start ref (a chore has no spec branch).
2. The PR stage merging parallel ticket branches clashes with pr-flow's "one ticket or one chore
   per PR" and with partial tidy.
3. A partial-tidy prune deletes `<NNN>-grill` while the orchestrator still writes to it.
4. On squash-merge repos, the next ticket's merge hits an add/add conflict in the feature folder.

## Decisions

1. **Feature docs land on the base branch before implement** (visual: `visuals/q1.html`). The spec
   + tickets stage opens a docs PR carrying the feature folder (`grill.md`, `spec.md`, `tickets/`,
   visuals) and the INDEX line. The orchestrator merges it before dispatching any implement stage.
   Implement, bug and chore stages keep starting from the base, which then holds the docs.
   Rejected: the branch chain (breaks all four constraints), docs outside git (never versioned,
   can't be reviewed or promoted by tidy).

2. **The orchestrator commits the grill on its own `<NNN>-grill` branch, in its own worktree**
   (visual: `visuals/q2.html`). It runs `git worktree add -b <NNN>-grill <path> <base>` and writes
   the feature folder, `grill.md`, the grill visuals and the INDEX line there, committing as
   decisions land. The base checkout is never switched or dirtied. The spec + tickets stage starts
   from `refs/heads/<NNN>-grill`, and its docs PR carries the grill commits. Once the spec stage
   starts, the orchestrator never writes to `<NNN>-grill` again, so the prune after the docs PR
   merges may delete it. Rejected: `grill.md` uncommitted in the base checkout (never reaches the
   spec stage, and blocks the base's fast-forward once the docs PR lands it); orchestrator notes
   outside the repo (lost when a resumed orchestrator runs in a new session).

3. **The docs PR is merged like tidy's PR.** It has no verify stage; the orchestrator's own recheck
   of the spec stage's report, at the PR's head, stands in for the merge gate. It is `merge (auto)`
   when the route line shows `merge (auto)` for the route's own merge, else the person merges it.
   The route line names it: `grill → spec + tickets → docs PR → merge (auto) → implement → …`.
   The PR stage opens it, as for any PR (pr-flow: one feature's docs per docs PR).

4. **The orchestrator's records after the docs PR merges.** The lows-round line goes in the route
   line shown to the person, as on a chore or bug route. A decision the person answers mid-route is
   relayed to the stage that asked, quoting them, and that stage appends it to `grill.md` on its own
   branch, so it lands with that stage's PR.

5. **Chore and bug routes do not change.** No feature folder, no docs PR; their stages start from
   the base as today. Any edit this feature makes to a shared brief or harness line must leave the
   chore and bug start refs reading "the base branch `<base>`".

6. **Tickets and their PRs.** One ticket per PR stays (pr-flow unchanged). Every implement stage
   starts from the base. A ticket blocked by another ticket starts only after its blocker's PR has
   merged; unblocked tickets that touch disjoint files may run in parallel. Each merged ticket gets
   its partial tidy; the last one gets the full tidy. Since the folder is already on the base when
   every ticket branch starts, a squash merge leaves no add/add conflict.

## Scope

In: `skills/orchestrate/SKILL.md`, `briefs.md`, all four `harness/*.md` files (start refs,
dispatch, prune list), `pr-flow` (the docs PR), `rules/core.md` and `setup-machine/core-rules.md`
if the orchestrator-records sentence changes, their tests and goldens, README, GLOSSARY and ADR
drafts for tidy.

Out: `tidy.sh` behaviour, verify's severity bar, the 006 lows listed in PR #11, live harness runs.

## Done means

- The four mediums above are each covered by a test that fails on the 006 branch-chain wording and
  passes on the new one.
- On every route, every stage's start ref in `briefs.md` and the four harness files is one that
  holds the docs that stage reads.
- The Claude Code harness goldens are regenerated and every suite passes.

## Decisions from the spec stage's gaps

Decisions 7–10 were taken by the orchestrator under Cherise's standing rule ("from now when having questions, follows
your recommendation choice"), each the spec stage's recommended option, not answered by Cherise in their own words.

7. **The grill worktree's path.** `<repo root>/.ai-workflow-worktrees/<NNN>-grill` on every harness, with the
   `.git/info/exclude` step the stage worktrees already use.
8. **The prune after the docs PR.** Right after the docs PR merges, the orchestrator prunes `<NNN>-grill`, the spec
   branch and the docs-PR stage's branch with `tidy.sh branch`, the same steps as "Prune after the tidy PR merges".
   The route line names it: `docs PR → merge (auto) → prune → implement`. No tidy stage runs for the docs PR.
9. **Core rules unchanged.** `rules/core.md` and `setup-machine/core-rules.md` do not change; only orchestrate
   `SKILL.md` "What you do yourself" and `GLOSSARY.md` do.
10. **Who opens the docs PR.** The PR stage, started from the spec branch; the spec stage only writes. This follows
    decision 3 and overrides decision 1's "the spec + tickets stage opens a docs PR".
