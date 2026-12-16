# 007 spec: feature docs reach every stage

Source: `grill.md` in this folder (decisions 1–6). Every answer here comes from it, or from the orchestrator's
relayed answers to the open questions in "Answers to gaps".

## Problem

Every stage starts in a fresh worktree. The orchestrator may never commit on the base branch, yet the spec +
tickets brief and the implement brief both start from the base (`briefs.md` lines 81 and 98, the `source_branch` row
of `harness/claude-code.md` line 69). So `grill.md` has no documented path to the spec stage, and `spec.md` and the
tickets have none to implement.

006 tried a branch chain: grill → spec → t01 → … → t05, then one PR. Its wording is in commits `7058e02` (the Grill
commits on `<NNN>-grill`, and spec starts there), `5707656` (implement chains from the spec branch, and the PR branch
merges in parallel tickets and `<NNN>-grill`) and `739a65f` (tidy fixtures for the chain). Those commits were reverted
in `7c54054`, `9fa35f3` and `4c12af4` after the re-verify found four mediums. They are this feature's acceptance test:

- **M1.** The chore route lost its implement start ref. A chore has no spec branch, and `5707656` changed the
  Implement variant's start ref to "the spec branch's tip … the previous ticket's branch", which a chore can't use.
- **M2.** The PR stage merging parallel ticket branches and `<NNN>-grill` into its branch (the `5707656` PR start ref)
  clashes with pr-flow's "one ticket or one chore per PR" and with partial tidy.
- **M3.** A partial-tidy prune deletes `<NNN>-grill` while the orchestrator still writes to it (`7058e02` put the
  lows-round line on `<NNN>-grill`, and the prune list named it).
- **M4.** On squash-merge repos, the next ticket's merge hits an add/add conflict in the feature folder: each chained
  ticket branch still carries the folder's original add commits, and squash merges drop that ancestry.

## Decisions

Numbered as in `grill.md`.

1. **Feature docs land on the base branch before implement.** A docs PR, opened by the PR stage from the spec
   branch (decision 3 and gap G4; `grill.md` decision 1's "the spec + tickets stage opens a docs PR" is overridden), carries the feature folder (`grill.md`,
   `spec.md`, `tickets/`, visuals) and the INDEX line. The orchestrator merges it before it dispatches any implement
   stage. Implement, bug and chore stages keep starting from the base, which then holds the docs.
   *Why:* it is the only option that keeps all four constraints (visual `visuals/q1.html`). The branch chain broke all
   four. Docs outside git are never versioned, can't be reviewed, and tidy can't promote them.
2. **The orchestrator commits the grill on its own `<NNN>-grill` branch, in its own worktree.** It runs
   `git worktree add -b <NNN>-grill <path> <base>` and writes the feature folder, `grill.md`, the grill visuals and
   the INDEX line there, committing as decisions land. The base checkout is never switched or dirtied. The spec +
   tickets stage starts from `refs/heads/<NNN>-grill`, and the docs PR carries the grill commits. Once the spec stage
   starts, the orchestrator never writes to `<NNN>-grill` again, so the prune after the docs PR merges may delete it.
   *Why:* the only way that commits nothing on the base, survives a resumed orchestrator and leaves the base checkout
   clean (visual `visuals/q2.html`). An uncommitted `grill.md` in the base checkout never reaches spec and blocks the
   base's fast-forward. Notes outside the repo are lost when a resumed orchestrator runs in a new session.
3. **The docs PR is merged like tidy's PR.** It has no verify stage. The orchestrator's own recheck of the spec
   stage's report, at the PR's head, stands in for the merge gate. It is `merge (auto)` when the route line shows
   `merge (auto)` for the route's own merge; otherwise the person merges it. The route line names it:
   `grill → spec + tickets → docs PR → merge (auto) → prune → implement → …` (the prune: gap G2). The PR stage opens it, as for any PR (pr-flow:
   one feature's docs per docs PR).
   *Why:* the docs PR holds no code, so there is nothing for verify to grade; tidy's PR already sets the pattern of a
   recheck standing in for the gate.
4. **The orchestrator's records after the docs PR merges.** The lows-round line goes in the route line shown to the
   person, as on a chore or bug route. A decision the person answers mid-route is relayed to the stage that asked,
   quoting them, and a stage records it on its own branch, so it lands with that stage's PR: the spec + tickets stage
   in `grill.md`; an implement, fix-round or PR stage in its ticket file under `## Decisions relayed`. A decision
   answered to verify goes into the next fix-round or PR brief; one answered to the PR stage after it pushed, or later,
   goes into the tidy brief. Tidy promotes the tickets' `## Decisions relayed` too. (Changed by ticket 01's fix rounds:
   see `tickets/01-grill-branch.md`, `## Decisions relayed`.)
   *Why:* after the docs PR merges, `grill.md` lives on the base, where the orchestrator may not commit, and
   `<NNN>-grill` is pruned (decision 2).
5. **Chore and bug routes do not change.** No feature folder, no docs PR; their stages start from the base as today.
   Any edit this feature makes to a shared brief or harness line must leave the chore and bug start refs reading
   "the base branch `<base>`".
   *Why:* M1. Chore and bug have no grill, so nothing needs to travel.
6. **Tickets and their PRs.** One ticket per PR stays (pr-flow unchanged on this). Every implement stage starts from
   the base. A ticket blocked by another ticket starts only after its blocker's PR has merged; unblocked tickets that
   touch disjoint files may run in parallel. Each merged ticket gets its partial tidy; the last one gets the full tidy.
   *Why:* M2 and M4. With the folder already on the base when every ticket branch starts, a squash merge leaves no
   add/add conflict, and no PR has to merge another ticket's branch.

## What changes, by file

- `skills/orchestrate/SKILL.md`
  - "What you do yourself": the grill records are committed on `<NNN>-grill` in the orchestrator's own worktree, and
    only until the spec stage starts. After that, the lows-round line goes in the route line (decision 4).
  - Routes: the feature route line and route table gain the docs PR and its merge (decision 3). Implement order:
    a blocked ticket waits for its blocker's PR to merge; unblocked tickets with disjoint files may run in parallel
    (decision 6).
  - Grill step 1: `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"`;
    commit each decision as it lands (decision 2).
  - While stages run: a mid-route decision is relayed to the asking stage and recorded as decision 4 says: spec in
    `grill.md`, implement, fix round and PR in their ticket's `## Decisions relayed`, verify's via the next fix-round
    or PR brief, later ones via the tidy brief.
  - Auto-advance: the chain names `spec + tickets → docs PR → merge → prune → implement …`.
  - Merge the PR / Tidy: the docs PR's gate is the orchestrator's recheck of the spec report at the PR's head, like
    tidy's PR (decision 3). No tidy runs for the docs PR itself.
  - Severity bar, "Record the lows round": on a feature route the line goes in the route line (decision 4).
  - Prune: a new "Prune after the docs PR merges" runs the `tidy.sh branch` steps of "Prune after the tidy PR
    merges" on `<NNN>-grill`, the spec branch and the docs-PR stage's branch (G2).
- `skills/orchestrate/briefs.md`
  - Spec + tickets: start ref `refs/heads/<NNN>-grill`.
  - PR: a docs-PR case (task names the feature folder and INDEX line instead of a ticket; start ref the spec branch;
    no known-lows line). No line merges other ticket branches or `<NNN>-grill` into the PR branch.
  - Implement, Bug repro + fix and Tidy start refs stay `the base branch \`<base>\``.
  - Spec + tickets appends a relayed decision to `grill.md`; Implement, Fix round and PR append one to their ticket
    file under `## Decisions relayed`, never to `grill.md`; Tidy carries one answered after the PR pushed (decision 4).
- `skills/orchestrate/harness/claude-code.md`: the `source_branch` row (spec + tickets: `<NNN>-grill`; docs PR: the
  spec branch; implement, repro + fix, tidy: the base branch) and the grill worktree's path,
  `<repo root>/.ai-workflow-worktrees/<NNN>-grill`, with the `.git/info/exclude` step (G1).
- `skills/orchestrate/harness/codex.md`, `cursor.md`, `antigravity.md`: the `git worktree add … <start branch>` step
  names spec + tickets' start branch `<NNN>-grill` and states chore, bug, implement and tidy start from the base; the
  grill worktree's path, `<repo root>/.ai-workflow-worktrees/<NNN>-grill` (G1); Auto-advance's "After you merge a PR, start tidy" excludes the docs PR.
- `skills/pr-flow/SKILL.md`: Size reads one ticket, one chore, or one feature's docs per PR.
- `tests/skills/check.sh`, `tests/harness/check.sh`, `tests/tidy/check.sh` and goldens: the checks below;
  `tests/harness/claude-code-dispatch-table.golden` regenerated for the changed `source_branch` row, and
  `claude-code-pr-variant.golden` if the PR variant's text changes.
- `README.md` (route lines at about lines 133 and 385, the orchestrator paragraph at 389), `GLOSSARY.md`
  (**Orchestrator**, the pipeline line at 42, a **Docs PR** term), and an ADR draft in this folder for tidy to
  promote: it amends ADR 0020 (a stage, not only the orchestrator, now appends to `grill.md`).
- `rules/core.md` and `setup-machine/core-rules.md` do not change (G3).

## Scope

In: the files listed above.

## Non-goals

- `tidy.sh` behaviour. Tests may drive it; none change it.
- Verify's severity bar.
- The 006 lows listed in PR #11.
- Live harness runs (Claude Code, Codex, Cursor, Antigravity).
- A plugin version bump. Versions change in release PRs (`9bae93c`), not feature PRs.
- Chore and bug routes, beyond keeping their start refs as they are.

## Acceptance criteria

Each is a headless check in a repo test suite. "Fails on the 006 wording" means the check is run against a fixture
that carries the reverted lines from `5707656` / `7058e02`, written into the test as literal strings (the
`deny_probe` / ADV mutation style already in `tests/harness/check.sh`). It must not depend on `git show <sha>`, which a
shallow CI clone lacks.

- [ ] **AC-M1 (chore start ref).** In `briefs.md`, the Implement variant's start ref is exactly
  ``- Start ref: the base branch `<base>`.``. In `harness/claude-code.md`'s `source_branch` row, implement is given the
  base branch. Each of `codex.md`, `cursor.md` and `antigravity.md` says implement starts from the base branch. Fails
  on a fixture with `5707656`'s Implement start ref ("the spec branch's tip … the previous ticket's branch").
- [ ] **AC-M2 (one ticket per PR).** The PR variant in `briefs.md` has no line that merges other ticket branches or
  `refs/heads/<NNN>-grill` into the PR branch; it has a docs-PR case. `pr-flow/SKILL.md` Size still says one ticket or
  one chore per PR, and names one feature's docs per docs PR. Fails on a fixture with `5707656`'s PR start ref ("merge
  into it, in ticket order, … `refs/heads/<NNN>-grill`").
- [ ] **AC-M3 (no prune of a live grill branch).**
  - Text: SKILL.md says the orchestrator never writes to `<NNN>-grill` once the spec stage starts, and "Record the
    lows round" puts the line in the route line on a feature route, never on `<NNN>-grill`. Fails on a fixture with
    `7058e02`'s "commit it on `<NNN>-grill`".
  - Behaviour (`tests/tidy/check.sh`, temp repo with a local bare remote): `<NNN>-grill` and the spec branch are
    squash-merged as the docs PR; `tidy.sh branch --base <base> --pr-head <docs PR head> <NNN>-grill` prints
    `DELETED`, and a later ticket's partial tidy, whose list does not name `<NNN>-grill`, leaves no branch the
    orchestrator writes to.
- [ ] **AC-M4 (no add/add on squash).** A temp-repo test: the docs PR (grill + spec commits) is squash-merged into
  the base; tickets 01 and 02 are each cut from the base after that, each edits its own ticket file's status line and
  its own code file; both are squash-merged one after the other with no conflict. As the contrast, the same steps with
  ticket 02 cut from ticket 01's branch (the chain) and the folder added on the ticket branches conflict, so the test
  proves it checks the flow, not git's defaults. Text side: SKILL.md's route line and Auto-advance put
  `docs PR → merge` before `implement`. Fails on a fixture of the 006 route line (no docs PR).
- [ ] **AC-D5 (chore and bug start refs).** On every harness, the chore and bug start refs read "the base branch
  `<base>`": the Bug repro + fix variant's start ref is exactly ``- Start ref: the base branch `<base>`.``, the
  Implement variant's (which a chore uses) likewise (AC-M1), the `source_branch` row names the base for implement
  and repro + fix, and each of the other three harness files names the base for implement and repro + fix. Fails on a
  fixture where any of them names `<NNN>-grill` or the spec branch.
- [ ] **AC-S (spec starts from the grill branch).** The Spec + tickets start ref and the `source_branch` row name
  `<NNN>-grill`; each of the other three harness files names `<NNN>-grill` as spec + tickets' start branch.
- [ ] **AC-G (goldens and suites).** `tests/harness/claude-code-dispatch-table.golden` (and the PR-variant golden if
  its text changed) regenerated from the new files, and every suite passes: `tests/harness/check.sh`,
  `tests/skills/check.sh`, `tests/tidy/check.sh`, `tests/codex/check.sh`, `tests/cursor/check.sh`,
  `tests/antigravity/check.sh` and the rest under `tests/`.
- [ ] **AC-B (core rules untouched).** `git diff <base>... -- plugins/ai-workflow/rules/core.md
  plugins/ai-workflow/skills/setup-machine/core-rules.md` is empty (G3), so C2's 3072-byte limit (3068 today) and L3
  hold.
- [ ] **AC-R (every stage's docs are on its start ref).** A table in the implement report, one row per route × stage,
  names the start ref from `briefs.md` and each harness file and the docs that stage reads; each start ref holds them
  (spec: `<NNN>-grill` holds `grill.md`; docs PR: the spec branch holds all; implement, verify, PR, tidy: the base,
  after the docs PR merged).

## Needs live check

- A full feature route on Claude Code desktop: the orchestrator makes `<NNN>-grill` in its own worktree, the spec
  stage starts there, the PR stage opens the docs PR, the orchestrator merges it, and the first implement stage's
  worktree holds `docs/work/<NNN-slug>/spec.md`. Steps: start a top-level session in a test repo with a `develop`
  base, give it a one-ticket feature, go ahead on the route, and after the docs PR merges run
  `git -C <implement worktree> ls-files docs/work/` in the implement worktree. Out of this feature's scope (non-goal);
  record it as a follow-up.

## Answers to gaps

The orchestrator answered each gap with the recommended option, under Cherise's standing rule (not in Cherise's own
words). They are `grill.md` decisions 7–10.

- **G1 (decision 7).** The orchestrator's grill worktree is `<repo root>/.ai-workflow-worktrees/<NNN>-grill` on every
  harness, with the `.git/info/exclude` step the stage worktrees already use. *Why:* Codex needs the folder under its
  workspace root, and one path on every harness keeps the harness files alike.
- **G2 (decision 8).** Right after the docs PR merges, the orchestrator prunes `<NNN>-grill`, the spec branch and the
  docs-PR stage's branch with `tidy.sh branch`, the same steps as "Prune after the tidy PR merges". The route line
  names it: `docs PR → merge (auto) → prune → implement`. No tidy stage runs for the docs PR. *Why:* decision 2's
  "the prune after the docs PR merges", and no stale worktrees during implement.
- **G3 (decision 9).** `rules/core.md` and `setup-machine/core-rules.md` do not change; only SKILL.md "What you do
  yourself" and GLOSSARY do. *Why:* core.md is 3068 of C2's 3072 bytes, its "own records" sentence still holds, and any
  edit must be mirrored into `core-rules.md` (L3).
- **G4 (decision 10).** The PR stage opens the docs PR, started from the spec branch; the spec stage only writes.
  *Why:* decision 3 and the spec-stage brief; decision 1's wording is overridden.
