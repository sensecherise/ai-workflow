# The implement stage writes each behaviour test first, with four named exemptions

Before it writes code, the implement stage turns each ticket box that changes behaviour into a test of that behaviour through the public surface (the command, endpoint, page or exported function), never internals. It runs the test on the start ref and shows it failing, then writes the code and shows the same test passing. That run is the box's evidence under Done means. Four cases are exempt, and the report must name the exemption it used: a docs-only or config-only change, which has no behaviour to test; a visual UI change, where `ui-check`'s screenshots at three widths are the proof; a throwaway prototype or spike; and a pure refactor, where the proof is the existing tests passing before and after. The steps are written into the brief in ai-workflow's own words, like Bug repro + fix. No stage loads a `tdd` skill (ADR 0010).

We chose this because only the bug stage was test-first. An implement stage could write the code, then write tests that pass against it, and a test that has never failed does not show that it checks the box. Making the stage show a failing run on the start ref proves the test would catch the box's absence. The exemptions cover work where a failing behaviour test is impossible (docs, config), where it would prove the wrong thing (a visual change), or where it is not worth the cost (a spike). A pure refactor already has its proof in the existing suite.

## Considered Options

- Load Matt's or pstack's `tdd` skill. Dropped: ADR 0010 keeps stages off third-party skills, and pstack's sets `disable-model-invocation`.
- Make test-first a new ai-workflow skill. Dropped: the steps fit in four lines, and Bug repro + fix already states its test-first steps in the brief.
- Require test-first with no exemptions. Dropped: docs, config and visual changes have no failing behaviour test to show, so stages would write hollow tests to satisfy the rule.
- Amend ADR 0010 instead. Dropped: 0010 is about not loading disabled skills, while test-first is a separate decision with its own trade-offs. 0010's **Implement** sentence now points here.

## Consequences

- `tests/harness/check.sh` check B15 fails when the Implement section or its worked example loses the test-first step, an exemption, or the failing-then-passing Done means line, or when either names `tdd`.
- Verify can mark a behaviour box with no failing run and no named exemption as missing evidence.

Source: the orchestrator's "light form" decision (chore/implement-test-first, plugin 0.12.8).
