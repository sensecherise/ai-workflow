# Only high and medium verify findings block merge; lows get one fix round

Verify grades every finding high, medium or low, and its verdict is `Clean`, `Clean with lows` or `Not clean`. **High** is a security hole, data loss, a secret leak, or a change that does not do what the ticket asks. **Medium** is a real defect a user is likely to hit, or a safeguard the change promises that is missing or untested. **Low** is an edge case unlikely in practice, a misleading message, a missing test for harmless behaviour, or docs wording. A change goes to the PR stage when verify reports `Clean`, or `Clean with lows` once the change's lows round has run or the person declined it. High and medium findings always get a fix round and a re-verify. Lows get at most one fix round in the whole change, the first round after a verify that reports them, bundled into a high or medium round or run alone. The orchestrator records that round in the feature's `grill.md` (or the route line), so a resumed orchestrator never runs a second one. The re-verify after it checks only that the fixes landed and nothing regressed. Lows no fix round will take do not block: the PR body lists them under Merge Danger as known follow-ups, and the orchestrator offers them to the person. In **strict verify**, every finding blocks, as before, with no lows round and no scoped re-verify. Strict applies when the person asks for it or the change is security-sensitive (auth, secrets, credentials, permissions, crypto). The orchestrator names it in the route line, so the person can override it.

We chose a severity bar over letting any finding block. The auto-update change (pre-public PR 30) took five verify rounds. After round 1 every finding was low, and each round re-ran slow mutation tests. We chose to cap lows at one round rather than grade without a cap, because a fresh verifier always finds another low. The cost: some lows reach main as known follow-ups instead of being fixed before merge.

## Considered Options

- Any finding blocks merge (the rule until 0.12.2). Dropped: it loops on lows, as pre-public PR 30 showed.
- Severity levels with no cap on low rounds. Dropped: each re-verify can surface new lows, so the loop stays.
- Lows never get a fix round. Dropped: most lows are cheap to fix while the context is fresh.

## Consequences

- The verify brief asks for a level and a one-line reason per finding, and tells the verifier to judge proportionately: real defects, not stylistic nits.
- The fix-round brief names the one lows round, and strict verify, when they apply. A fix round relayed to the live implement stage carries the same lines. The PR brief carries the lows that remain, and `pr-flow` puts them under Merge Danger.
- The orchestrator decides that a change is security-sensitive. The person sees that decision in the route line and can override it.

Source: the orchestrator's severity-bar decisions 1–5 (chore/verify-severity-bar, plugin 0.12.3), after the five-round verify loop on pre-public PR 30.

Amended by ADR 0021: the lows round is recorded in the route line only, on every route, never in `grill.md` or on `<NNN>-grill`.
