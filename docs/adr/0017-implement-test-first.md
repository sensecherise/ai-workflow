# The implement stage writes each behaviour test first, with four named exemptions

After naming the data shape and before it changes code, the implement stage turns each ticket box that changes behaviour into a test of that behaviour through the public surface (the command, endpoint, page or exported function), never internals. Before it changes code for that box, it runs the test and shows it failing on the behaviour it asserts, not on a missing import or route. It then makes the change and shows the same test passing, and commits each test with its code. That run, failing before the change and passing after, is the box's evidence under Done means. Four cases are exempt, and for each box it skips the report names its exemption: a docs-only or config-only change that changes no behaviour; a change only to how a screen looks (layout, styling, copy), where `ui-check`'s screenshots at every check width are the proof, though any behaviour the same box adds still needs its test; a throwaway prototype or spike, only when the ticket or task calls it that; and a pure refactor, where the proof is the existing tests passing before and after, provided they cover the moved code (if none do, the stage adds one and shows it passing before and after). Verify reads the implement report, which the orchestrator names under the Verify brief's Read first, and grades a behaviour box with neither a failing-then-passing run nor a named exemption that fits it as a medium finding. The steps are written into the brief in ai-workflow's own words, like Bug repro + fix. No stage loads a `tdd` skill (ADR 0010).

We chose this because only the bug stage was test-first. An implement stage could write the code, then write tests that pass against it, and a test that has never failed does not show that it checks the box. Making the stage show the test failing, for the reason it asserts, before the change proves the test would catch the box's absence. Verify checks it, so the rule does not rest on the implement stage's word alone. The exemptions cover work where a failing behaviour test is impossible (docs, config), where it would prove the wrong thing (a change only to how a screen looks), or where it is not worth the cost (a spike). A pure refactor already has its proof in the existing suite, when that suite covers the moved code.

## Considered Options

- Load Matt's or pstack's `tdd` skill. Dropped: ADR 0010 keeps stages off third-party skills, and pstack's sets `disable-model-invocation`.
- Make test-first a new ai-workflow skill. Dropped: the steps fit in a few lines of the brief, and Bug repro + fix already states its test-first steps in the brief.
- Require test-first with no exemptions. Dropped: docs, config and look-only changes have no failing behaviour test to show, so stages would write hollow tests to satisfy the rule.
- Amend ADR 0010 instead. Dropped: 0010 is about not loading disabled skills, while test-first is a separate decision with its own trade-offs. 0010's **Implement** sentence now points here.

## Consequences

- `tests/harness/check.sh` check B15 fails when the Implement section or its worked example loses the test-first step (or it moves after the change step), an exemption or its condition, or the failing-then-passing Done means line, or when any line of `briefs.md` names `tdd`. B16 fails when the Verify brief loses the implement report under Read first or the medium grade for a box with no evidence.
- A box with neither a failing-then-passing run nor a fitting, named exemption does not pass the merge gate (ADR 0009).

Source: the orchestrator's "light form" decision (chore/implement-test-first, plugin 0.12.8).
