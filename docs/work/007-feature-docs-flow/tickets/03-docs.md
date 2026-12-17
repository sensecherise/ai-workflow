# 03 README, GLOSSARY and the ADR draft describe the docs-PR flow

**Status:** merged ([PR #20](https://github.com/sensecherise/ai-workflow/pull/20), d12153c).

**Blocked by:** 02, merged in PR #19 (its files don't overlap 01 or 02; it waits so its wording matches what landed).

**Spec:** `../spec.md` decisions 1–10; "What changes, by file" (README, GLOSSARY, ADR draft).

## Files

- `README.md`: the route lines (about lines 133 and 385), step 5 "The orchestrator merges" (about line 137), the
  orchestrator paragraph (its records, about line 389) and the "Stage sessions" paragraph (merge, tidy and the prune,
  about line 391).
- `GLOSSARY.md`: **Orchestrator** (records on `<NNN>-grill` until spec starts), the pipeline line (about line 42),
  a new **Docs PR** term.
- `docs/work/007-feature-docs-flow/adr-draft-docs-pr.md` (new): the decision for tidy to promote. It amends ADR 0020,
  since a stage now appends a relayed decision to `grill.md` and the lows-round line goes in the route line on every
  route. It also supersedes ADR 0009's "records that round in the feature's `grill.md` (or the route line)", which
  ticket 01 made stale.

## Boxes

- [x] Every route line in `README.md` and `GLOSSARY.md` reads `grill → spec + tickets → docs PR → merge (auto) → prune
  → implement → …` for a feature; the chore and bug lines are unchanged.
- [x] **Orchestrator** says the grill records go on `<NNN>-grill` in its own worktree until the spec stage starts, and
  the lows-round line goes in the route line. `README.md`'s orchestrator paragraph says the same.
- [x] `README.md` step 5 and the "Stage sessions" paragraph say the docs PR merges before implement and is followed by
  the prune, not tidy; tidy still follows each ticket's PR.
- [x] **Docs PR** defines the PR that lands a feature's folder and INDEX line on the base before implement, opened by
  the PR stage, merged on the orchestrator's recheck, with no verify and no tidy.
- [x] The ADR draft states the decision, the rejected branch chain and docs outside git, the four 006 mediums as the
  reason, that it amends ADR 0020 and supersedes ADR 0009's lows-round record; it ends with a source line naming
  `grill.md` decisions 1–10.
- [x] `tests/harness/check.sh` D1 still passes (no denied skill named), and every suite passes.
