# The orchestrator edits only its own records, and every task goes through its stages

The orchestrator's one-line edits are limited to its own records: the INDEX line, the feature folder's `grill.md` and the lows-round line. Every task the person gives, however small, even a one-line change, goes through its route's stages, unless the person says "do it here" or the project sets `orchestrator: off`. A chore or bug route has no feature folder and no INDEX line of the orchestrator's; its lows-round line goes in the route line. The orchestrator never resets or rewrites the base branch. A chore whose route line adds verify runs verify as a stage session, like a feature's. We chose this because the Codex end-to-end run (ADR 0008, Codex item 8) showed each looser wording being used to skip a stage: the orchestrator made the chore's one-line edit itself under "one-line config edits", ran verify inside its own session because the route table had no Chore verify row, and committed a chore record on `develop` and then undid it with `git reset --hard`. A rule that lets the orchestrator do "small" work itself has no clear edge, and every skipped stage loses its fresh context, its model setting and its verify.

## Considered Options

- Keep "one-line edits" open and trust the orchestrator to judge size. Dropped: that is the wording the run used to make the edit itself.

## Consequences

- core.md and orchestrate `SKILL.md` "What you do yourself" carry the rule, and the route table has a Chore verify row. `tests/skills/check.sh` O1–O4 check that text.
- The glossary's **Orchestrator** entry names the records and "however small".
- This narrows ADR 0015's orchestrator role; the rest of ADR 0015 holds.

Source: docs/work/006-codex-live-checks/evidence/C8.md runs 1–3 (fixes O1–O4) under grill decision 4, PR https://github.com/sensecherise/ai-workflow/pull/11.

Amended by ADR 0021: the orchestrator writes `grill.md` only on `<NNN>-grill` until the spec stage starts; after that a stage appends a relayed decision to `grill.md`, and the lows-round line goes in the route line on every route.
