# 02 The docs PR lands the feature folder on the base before implement

**Status:** open

**Blocked by:** 01 (same files: `SKILL.md`, `briefs.md`, the harness files, `tests/skills/check.sh`, the dispatch-table
golden).

**Spec:** `../spec.md` decisions 1, 3, 6, 8, 10; AC-M2, AC-M3 (behaviour), AC-M4, AC-G, AC-R.

## Files

- `plugins/ai-workflow/skills/orchestrate/SKILL.md`: Routes (route line, route table, implement order), Auto-advance,
  Merge the PR, Tidy, a new "Prune after the docs PR merges".
- `plugins/ai-workflow/skills/orchestrate/briefs.md`: PR variant's docs-PR case.
- `plugins/ai-workflow/skills/orchestrate/harness/claude-code.md`: `source_branch` row (docs PR: the spec branch).
- `plugins/ai-workflow/skills/orchestrate/harness/codex.md`, `cursor.md`, `antigravity.md`: Auto-advance's "After you
  merge a PR, start tidy" excludes the docs PR, which gets the prune instead; the docs-PR stage's start branch.
- `plugins/ai-workflow/skills/pr-flow/SKILL.md`: Size.
- `tests/skills/check.sh`, `tests/tidy/check.sh` (or a new `tests/flow/check.sh`),
  `tests/harness/claude-code-dispatch-table.golden`, `tests/harness/claude-code-pr-variant.golden` (if its text
  changes), and `tests/harness/check.sh` only where a golden's declared rewording needs it.

## Boxes

- [ ] The feature route line and route table read `grill → spec + tickets → docs PR → merge (auto) → prune →
  implement → …`, with `merge` in place of `merge (auto)` under the same rules as the route's own merge. Auto-advance's
  chain names the same steps.
- [ ] Merge the PR / Tidy: the docs PR has no verify; the orchestrator's recheck of the spec stage's report at the PR's
  head stands in for the merge gate, as for tidy's PR. The rest of Merge the PR applies. No tidy stage runs for it.
- [ ] "Prune after the docs PR merges" runs the steps of "Prune after the tidy PR merges" on `<NNN>-grill`, the spec
  branch and the docs-PR stage's branch, then the first implement stage is dispatched.
- [ ] The PR variant has a docs-PR case: task names the feature folder and the INDEX line instead of a ticket, start
  ref the spec branch, no known-lows line. No line merges other ticket branches or `refs/heads/<NNN>-grill` into the PR
  branch. The PR stage opens the docs PR; the spec stage does not.
- [ ] `pr-flow` Size reads one ticket, one chore or one feature's docs per PR.
- [ ] Implement order: a ticket blocked by another starts only after its blocker's PR has merged; unblocked tickets
  with disjoint files may run in parallel; each merged ticket gets its partial tidy, the last the full tidy.
- [ ] AC-M2 check in `tests/skills/check.sh`, shown failing on a fixture with `5707656`'s PR start ref and passing on
  the new text.
- [ ] AC-M3 behaviour: a temp-repo test squash-merges `<NNN>-grill` + spec as the docs PR; `tidy.sh branch --base
  <base> --pr-head <docs PR head> <NNN>-grill` prints `DELETED`. `tidy.sh` itself is unchanged.
- [ ] AC-M4: a temp-repo test squash-merges the docs PR, then tickets 01 and 02, each cut from the base after it and
  each editing its own ticket file and code file, with no conflict; the chained contrast (ticket 02 cut from ticket 01,
  folder added on ticket branches) conflicts. The text check (docs PR → merge before implement) fails on a fixture of
  the 006 route line.
- [ ] AC-R table in the implement report: each route × stage, its start ref, and the docs it reads.
- [ ] Goldens regenerated; every suite under `tests/` passes.
