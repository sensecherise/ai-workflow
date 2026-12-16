# 01 The grill commits on `<NNN>-grill`, and spec starts there

**Status:** open

**Blocked by:** none.

**Spec:** `../spec.md` decisions 2, 4, 5, 7, 9; AC-M1, AC-M3 (text), AC-D5, AC-S, AC-B.

## Files

- `plugins/ai-workflow/skills/orchestrate/SKILL.md`: "What you do yourself", Grill step 1, While stages run,
  Severity bar "Record the lows round".
- `plugins/ai-workflow/skills/orchestrate/briefs.md`: Spec + tickets start ref; the relayed-decision line.
- `plugins/ai-workflow/skills/orchestrate/harness/claude-code.md`: `source_branch` row; grill worktree path.
- `plugins/ai-workflow/skills/orchestrate/harness/codex.md`, `cursor.md`, `antigravity.md`: the worktree-add step's
  start branch per stage; grill worktree path.
- `tests/skills/check.sh`, `tests/harness/check.sh` (if a check lands there),
  `tests/harness/claude-code-dispatch-table.golden`.

## Boxes

- [x] Grill step 1 has the orchestrator run `git worktree add -b <NNN>-grill "<repo root>/.ai-workflow-worktrees/<NNN>-grill" "<base>"`
  (after adding `/.ai-workflow-worktrees/` to `.git/info/exclude` once), and write the feature folder, `grill.md`,
  the grill visuals and the INDEX line there, committing as each decision lands. The base checkout is never switched or
  dirtied. Each harness file names that same path.
- [x] "What you do yourself" says the grill records are committed on `<NNN>-grill` only until the spec stage starts,
  and the orchestrator never writes to `<NNN>-grill` after that.
- [x] "Record the lows round" puts the line in the route line on every route, feature included, never on
  `<NNN>-grill` or in `grill.md`.
- [x] While stages run: a decision the person answers mid-route is relayed to the stage that asked, quoting them, and
  a stage records it on its own branch: spec + tickets in `grill.md`; implement, fix round and PR in the ticket file
  under `## Decisions relayed`; verify's via the next fix-round or PR brief; one answered after the PR pushed via the
  tidy brief. The relevant variants say so, and tidy promotes the tickets' `## Decisions relayed` (see below).
- [x] The Spec + tickets variant's start ref is `refs/heads/<NNN>-grill`; the `source_branch` row gives spec + tickets
  `<NNN>-grill`; each of `codex.md`, `cursor.md`, `antigravity.md` names `<NNN>-grill` as spec + tickets' start branch.
- [x] Implement, Bug repro + fix and Tidy start refs stay exactly ``- Start ref: the base branch `<base>`.``, and every
  harness file names the base branch for implement (feature and chore), repro + fix and tidy.
- [x] `rules/core.md` and `setup-machine/core-rules.md` are unchanged.
- [x] New checks in `tests/skills/check.sh` for AC-M1, AC-M3 (text), AC-D5 and AC-S. Each one is shown failing on a
  fixture copy carrying the reverted 006 lines as literal strings (`5707656`'s Implement start ref; `7058e02`'s
  "commit it on `<NNN>-grill`" lows-round line; a bug or implement start ref naming `<NNN>-grill`) and passing on the
  new text. No check reads `git show <sha>`.
- [x] `tests/harness/claude-code-dispatch-table.golden` regenerated; `tests/harness/check.sh`,
  `tests/skills/check.sh`, `tests/codex/check.sh`, `tests/cursor/check.sh`, `tests/antigravity/check.sh` and
  `tests/tidy/check.sh` pass.

## Decisions relayed

Both were taken by the orchestrator under Cherise's standing rule ("from now when having questions, follows your
recommendation choice"), not answered by Cherise in their own words.

1. **Fix round 1 (lows round at `5785c14`).** A decision answered to a stage that does not record it (verify, PR, tidy)
   goes into the next code stage's brief, and that stage records it. Implement and fix-round stages append a relayed
   decision to their own ticket file under `## Decisions relayed`; only the spec + tickets stage appends to
   `grill.md`, so parallel tickets don't conflict on it. Tidy's promote step reads the tickets' `## Decisions relayed`
   sections too. The grill worktree command quotes `"<base>"`.
2. **Fix round 2 (re-verify at `65ffb25`).** The PR stage records a relayed decision like implement and fix round. A
   decision answered to verify goes into the next fix-round or PR brief; one answered to the PR stage after it has
   pushed, or later, goes into the tidy brief. "When no code stage is left" is dropped, since tidy is a code stage. A
   relayed fix round carries the relayed decision.
