# 02 The docs PR lands the feature folder on the base before implement

**Status:** merged ([PR #19](https://github.com/sensecherise/ai-workflow/pull/19), 6ab5197).

**Blocked by:** 01, merged in PR #16 (same files: `SKILL.md`, `briefs.md`, the harness files, `tests/skills/check.sh`, the dispatch-table
golden).

**Spec:** `../spec.md` decisions 1, 3, 6, 8, 10; AC-M2, AC-M3 (behaviour), AC-M4, AC-G, AC-R.

## Files

- `plugins/ai-workflow/skills/orchestrate/SKILL.md`: "What you do yourself" (the prune after the docs PR merges, beside
  the one after tidy's PR), Routes (route line, route table, implement order), Auto-advance, Merge the PR (its last
  step dispatches tidy; for the docs PR it runs the prune instead), Tidy, a new "Prune after the docs PR merges".
- `plugins/ai-workflow/skills/orchestrate/briefs.md`: PR variant's docs-PR case.
- `plugins/ai-workflow/skills/orchestrate/harness/claude-code.md`: `source_branch` row (docs PR: the spec branch); the
  line under the table, "The PR stage opens its PR from its own branch, which starts at the last code stage's tip"
  (the docs-PR stage starts at the spec branch); the Relaying and follow-ups "PR stage" bullet and the Refused start
  paragraph, which say tidy is dispatched after the merge and the prune after tidy (after the docs PR: the prune, then
  the first implement stage).
- `plugins/ai-workflow/skills/orchestrate/harness/codex.md`, `cursor.md`, `antigravity.md`: Auto-advance's "After you
  merge a PR, start tidy" excludes the docs PR, which gets the prune instead; the docs-PR stage's start branch.
- `plugins/ai-workflow/skills/pr-flow/SKILL.md`: Size.
- `tests/skills/check.sh`, `tests/tidy/check.sh` (or a new `tests/flow/check.sh`, which then needs its own gating step
  in `.github/workflows/ci.yml`: `tests/release/check.sh` fails on a suite with none),
  `tests/harness/claude-code-dispatch-table.golden`, `tests/harness/claude-code-pr-variant.golden` (the PR variant
  gains the docs-PR case, so it changes), and `tests/harness/check.sh`: its `ADV_ITEMS` pin Routes' "names every step,
  merge, tidy, tidy's PR, its merge and the prune included" (A1), Merge the PR's "**Merge gate.** Verify passed …"
  (A2) and "stop at each open PR, tidy's included" (A3). Keep each pinned phrase, or update the item and its mutation
  in the same commit.

## Constraints from ticket 01's checks

`tests/skills/check.sh` F1, F2 and F3 split the `source_branch` row and each harness file's step 2 into sentences.
Every sentence that names "implement", "chore", "repro + fix" or "tidy" must name the base branch and no grill or spec
branch, and every sentence that names "spec + tickets" must name `<NNN>-grill`. So the docs-PR clause gets its own
sentence that says "the spec branch" and names none of those stages (for example "Docs PR: the spec branch."). In
`briefs.md`, the Implement, Bug repro + fix and Tidy sections may not mention the spec branch at all: the docs-PR case
lives only in the PR section.

## Boxes

- [x] The feature route line and route table read `grill → spec + tickets → docs PR → merge (auto) → prune →
  implement → …`, with `merge` in place of `merge (auto)` under the same rules as the route's own merge. Auto-advance's
  chain names the same steps.
- [x] Merge the PR / Tidy: the docs PR has no verify; the orchestrator's recheck of the spec stage's report at the PR's
  head stands in for the merge gate, as for tidy's PR. The rest of Merge the PR applies. No tidy stage runs for it.
- [x] "Prune after the docs PR merges" runs the steps of "Prune after the tidy PR merges" on `<NNN>-grill`, the spec
  branch and the docs-PR stage's branch, then the first implement stage is dispatched.
- [x] The PR variant has a docs-PR case: task names the feature folder and the INDEX line instead of a ticket, start
  ref the spec branch, no known-lows line. No line merges other ticket branches or `refs/heads/<NNN>-grill` into the PR
  branch. The PR stage opens the docs PR; the spec stage does not. `harness/claude-code.md`'s `source_branch` row and
  step 2 of `codex.md`, `cursor.md` and `antigravity.md` give the docs-PR stage the spec branch.
- [x] `pr-flow` Size reads one ticket, one chore or one feature's docs per PR.
- [x] Implement order: a ticket blocked by another starts only after its blocker's PR has merged; unblocked tickets
  with disjoint files may run in parallel; each merged ticket gets its partial tidy, the last the full tidy.
- [x] AC-M2 check in `tests/skills/check.sh`, shown failing on a fixture with `5707656`'s PR start ref and passing on
  the new text.
- [x] AC-M3 behaviour: a temp-repo test squash-merges `<NNN>-grill` + spec as the docs PR; `tidy.sh branch --base
  <base> --pr-head <docs PR head> <NNN>-grill` prints `DELETED`, and a later ticket's partial tidy, whose list does
  not name `<NNN>-grill`, leaves no branch the orchestrator writes to. `tidy.sh` itself is unchanged.
- [x] AC-M4: a temp-repo test squash-merges the docs PR, then tickets 01 and 02, each cut from the base after it and
  each editing its own ticket file and code file, with no conflict; the chained contrast (ticket 02 cut from ticket 01,
  folder added on ticket branches) conflicts. The text check (docs PR → merge before implement, in the route line and
  in Auto-advance's chain) fails on a fixture of the 006 route line.
- [x] AC-R table in the implement report: each route × stage, its start ref, and the docs it reads.
- [x] Merge the PR and the harness Auto-advance lines: after the docs PR merges, the orchestrator runs the prune and
  dispatches the first implement stage, never tidy. `harness/claude-code.md`'s PR-stage bullet and Refused start
  paragraph say the same.
- [x] Goldens regenerated, `ADV_ITEMS` still match (or are updated with their mutations); every suite under `tests/`
  passes, including `tests/release/check.sh` if a new suite was added.
