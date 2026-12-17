# A feature's docs land on the base in a docs PR before any implement

On a feature route, the feature folder (`grill.md`, `spec.md`, `tickets/`, visuals) and its INDEX line reach the base
branch in a docs PR before the orchestrator dispatches any implement stage. The route line reads
`grill → spec + tickets → docs PR → merge (auto) → prune → implement → …`. The orchestrator commits the grill records on
its own `<NNN>-grill` branch, in its own worktree at `<repo root>/.ai-workflow-worktrees/<NNN>-grill`, and only until the
spec stage starts; the spec + tickets stage starts from `refs/heads/<NNN>-grill`. The PR stage opens the docs PR from the
spec branch. The docs PR has no verify: the orchestrator's recheck of the spec stage's report at the PR's head stands in
for the merge gate, as for tidy's PR, and it merges like the route's own merge. No tidy follows it; the orchestrator
prunes `<NNN>-grill`, the spec branch and the docs-PR branch with `tidy.sh branch`, then dispatches the first implement
stage from the base, which now holds the docs. Every implement stage starts from the base; one ticket per PR stays, and
a blocked ticket starts only after its blocker's PR has merged. Chore and bug routes do not change.

Once the spec stage starts the orchestrator never writes to `<NNN>-grill` again. A decision the person answers later is
relayed, quoting them, to the stage that asked, and that stage appends it to `grill.md` on its own branch, so it lands
with that stage's PR. The lows-round line goes in the route line shown to the person, on every route, feature included.

We chose this because every stage starts in a fresh worktree and the orchestrator may never commit on the base, so
`grill.md` had no documented path to the spec stage, nor `spec.md` and the tickets to implement. Feature 006 bridged it
with a branch chain (grill → spec → t01 → … → t05, then one PR), written into the plugin in its fix round 2. Its
re-verify found four mediums, and they are why this is the decision:

- **M1.** The chore route lost its implement start ref: a chore has no spec branch to chain from.
- **M2.** The PR stage merging parallel ticket branches and `<NNN>-grill` into its branch clashes with pr-flow's one
  ticket or one chore per PR, and with partial tidy.
- **M3.** A partial-tidy prune deleted `<NNN>-grill` while the orchestrator still wrote the lows-round line to it.
- **M4.** On squash-merge repos the next ticket's merge hits an add/add conflict in the feature folder, since each
  chained branch still carries the folder's add commits and a squash merge drops that ancestry.

With the docs on the base before any ticket branch is cut, no ticket branch carries the folder's add commits, no PR
merges another ticket's branch, and the grill branch is pruned only after its last writer stopped.

## Considered Options

- The branch chain (006): each stage starts from the previous stage's branch, and one PR carries them all. Dropped: it
  breaks all four constraints above.
- Docs outside git (orchestrator notes outside the repo, or `grill.md` left uncommitted in the base checkout). Dropped:
  never versioned, can't be reviewed, tidy can't promote them, a resumed orchestrator in a new session loses them, and an
  uncommitted `grill.md` never reaches the spec stage and blocks the base's fast-forward.
- The spec + tickets stage opens the docs PR itself. Dropped: the PR stage opens every PR, and the spec stage only writes.

## Consequences

- This amends ADR 0020. The orchestrator's records are still the INDEX line, `grill.md` and the lows-round line, but
  it writes `grill.md` only on `<NNN>-grill` until the spec stage starts. After that a stage, not only the orchestrator,
  appends a relayed decision to `grill.md`, and the lows-round line goes in the route line on every route, not only on
  a chore or bug route.
- This supersedes ADR 0009's "The orchestrator records that round in the feature's `grill.md` (or the route line)":
  the lows round is recorded in the route line only, never in `grill.md` or on `<NNN>-grill`. The rest of ADR 0009
  holds.
- pr-flow's Size reads one ticket, one chore, or one feature's docs per PR.
- The orchestrator runs a new prune, after the docs PR merges, on `<NNN>-grill`, the spec branch and the docs-PR branch.
  A later ticket's tidy never lists them.
- `rules/core.md` and `setup-machine/core-rules.md` do not change: their "own records" sentence still holds.
- Not yet live-checked: a full feature route on Claude Code desktop where the first implement worktree holds
  `spec.md` after the docs PR merges.

Source: docs/work/007-feature-docs-flow/grill.md decisions 1–10, PRs https://github.com/sensecherise/ai-workflow/pull/16, https://github.com/sensecherise/ai-workflow/pull/19 and https://github.com/sensecherise/ai-workflow/pull/20, after the four mediums of the 006 re-verify (PR https://github.com/sensecherise/ai-workflow/pull/11).
