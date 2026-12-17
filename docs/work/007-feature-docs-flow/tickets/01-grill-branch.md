# 01 The grill commits on `<NNN>-grill`, and spec starts there

**Status:** merged ([PR #16](https://github.com/sensecherise/ai-workflow/pull/16), bc14b17). Decisions promoted: none
yet. Its decisions (2, 4, 5, 7, 9) stay in `../grill.md` and `../spec.md`, because open ticket 03 rewrites
**Orchestrator** in `GLOSSARY.md` and drafts the ADR on decisions 1–10 (amending ADR 0020). The full tidy promotes them.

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
- [x] While stages run: a decision the person answers mid-route is relayed to the stage that asked, quoting them; that
  stage appends it to `grill.md` on its own branch. The base brief or the relevant variants say so.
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
