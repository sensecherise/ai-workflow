# 03 README, GLOSSARY and the ADR draft describe the docs-PR flow

**Status:** open

**Blocked by:** 02 (its files don't overlap 01 or 02; it waits so its wording matches what landed).

**Spec:** `../spec.md` decisions 1–10; "What changes, by file" (README, GLOSSARY, ADR draft).

## Files

- `README.md`: the route lines (about lines 133 and 385) and the orchestrator paragraph (about line 389).
- `GLOSSARY.md`: **Orchestrator** (records on `<NNN>-grill` until spec starts), the pipeline line (about line 42),
  a new **Docs PR** term.
- `docs/work/007-feature-docs-flow/adr-draft-docs-pr.md` (new): the decision for tidy to promote. It amends ADR 0020,
  since a stage, not only the orchestrator, now records a relayed decision: spec + tickets in `grill.md`, a code
  stage in its ticket's `## Decisions relayed`.

## Boxes

- [ ] Every route line in `README.md` and `GLOSSARY.md` reads `grill → spec + tickets → docs PR → merge (auto) → prune
  → implement → …` for a feature; the chore and bug lines are unchanged.
- [ ] **Orchestrator** says the grill records go on `<NNN>-grill` in its own worktree until the spec stage starts, and
  the lows-round line goes in the route line.
- [ ] **Docs PR** defines the PR that lands a feature's folder and INDEX line on the base before implement, opened by
  the PR stage, merged on the orchestrator's recheck, with no verify and no tidy.
- [ ] The ADR draft states the decision, the rejected branch chain and docs outside git, the four 006 mediums as the
  reason, and that it amends ADR 0020; it ends with a source line naming `grill.md` decisions 1–10.
- [ ] `tests/harness/check.sh` D1 still passes (no denied skill named), and every suite passes.
