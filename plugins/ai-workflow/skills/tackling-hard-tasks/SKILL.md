---
name: tackling-hard-tasks
description: Use when a task is ambiguous or has no single obvious edit — at the start before diving in, when stuck after repeated failed attempts, or before claiming a hard task is complete.
---

# Tackling Hard Tasks

## Overview

Hard tasks fail from wrong decomposition and unverified confidence, not lack of effort. At any moment you are in one of three modes — **orienting** (understanding), **executing** (changing things), or **verifying** (checking against the ask). The classic failure is executing while you should still be orienting. Each section below is a procedure: follow the numbered steps literally, and produce the written artifact each step asks for. Writing it down is not optional — the written form is what catches the error.

## Part 1: Decomposing an Ambiguous Problem

Do this BEFORE the first edit, in order:

1. **Extract the requirements.** Read the request twice. Write one checklist line per explicit requirement. Quantifier words carry requirements — "all", "only", "also", "without", "except", "still" each become their own line. If the request says "fix X without breaking Y", that is two lines. Write the checklist to a file (e.g. `<scratchpad>/task-plan.md`), not only into your reply — long sessions get compacted, and Part 2's clause-diff needs the verbatim list, not a summary's memory of it.

2. **Write the done-sentence.** One sentence: *"Done means [observable behavior], verified by [specific command or action I will run]."* Append it to step 1's file.
   - If you cannot name the verifying command, you don't understand the task yet — stay in step 3 until you can.
   - If the sentence needs "and" more than twice, you have multiple tasks; decompose each separately.
   - **Collapse rule:** if the done-sentence names a single edit and a single check you can run right now, the task is not hard — skip steps 3–5, make the edit, then run Part 2 checks 1–2 only. If any check surprises you, the task was hard after all: return here and run the full procedure.

3. **List your assumptions, then attack the riskiest one.** Write every load-bearing thing you believe but haven't checked ("the bug is in the retry logic", "this endpoint is only called from the mobile app"). Tool access is load-bearing too: quota, permissions, and reachability of every external system the plan depends on are cheap to check at minute 0 and fatal at 80%. Mark the assumption that, if wrong, invalidates the most work, and split by kind:
   - **Fact** (how the code or a system behaves): verify it yourself — read the code, run the repro, grep the callers. Spend up to 15 minutes on the riskiest one before anything else.
   - **Intent** (what the user actually wants): unverifiable from code. State the default you will proceed on and confirm it with a non-blocking question; make the question blocking only when that assumption is the riskiest one.

   Do NOT start with the easiest step to "build momentum"; momentum toward a dead end is negative progress.

4. **Cut sub-tasks along verification seams.** Every sub-task must end with an observable check. Use this template:
   > Sub-task N: [change] — Check: run [command], expect [output].
   
   A cut is wrong if nothing can be checked until several sub-tasks all finish. "All backend, then all frontend" is a bad cut; "one thin end-to-end slice, then widen" is a good one.

5. **Order the sub-tasks:** dependencies first, then riskiest-first among independents. Plan only 2–3 sub-tasks deep — after each check, re-plan from what you learned. Detail past your knowledge horizon is fiction you will later defend out of sunk cost.

### Example: decomposing an ambiguous bug report

Request: *"Payment submissions intermittently record the wrong amount — fix it."*

- Requirements: (a) wrong amounts stop occurring, (b) "intermittently" ⇒ must explain why only sometimes, (c) implicit: correct submissions keep working.
- Done-sentence: "Done means I can name the code path that produced a wrong amount, the fix closes it, verified by re-running the failing input and seeing the correct amount logged."
- Assumptions: "the bug is in our service, not the gateway" (riskiest — check request logs FIRST); "amount is validated before submit" (grep for the validation).
- Sub-task 1: find one concrete wrong-amount request in logs — Check: I can show input vs. recorded amount side by side. *(Note: no fixing until this passes. A fix before a repro is a guess.)*
- Sub-task 2: trace that request's path; identify the field mix-up — Check: I can explain "intermittently" (e.g., only one caller passes fields in the wrong order).
- Sub-task 3: fix + regression test — Check: new test fails on old code, passes on new; existing tests still pass.

## Part 2: Checks Before Calling It Done

Run ALL of these, in order. Skipping one because you're "confident" is the exact failure this list exists to prevent. If superpowers:verification-before-completion is also active, this Part is its implementation for hard tasks: one pass through these checks satisfies both.

1. **Fresh evidence.** Run the verifying command from your done-sentence *now*, in this session, and read the actual output. "It should work" and "it worked earlier" are not evidence. If the verifying evidence is a UI screenshot (transient state like a snackbar, or a non-English locale), capture it per `ai-workflow:capturing-ui-evidence`.
2. **Clause-by-clause diff against the original ask.** Re-read the user's request and the checklist file from Part 1 (not your plan — plans drift, and after a context compaction that file is the only verbatim copy left). For each requirement line from Part 1 step 1, point at the evidence that satisfies it. An unaddressed clause means you are not done, no matter how well the rest works.
3. **One falsification attempt.** Ask: "if my change were subtly wrong, what would I observe?" Then go observe that. Examples: fixed a null check → feed it the null; added caching → change the underlying data and confirm the cache invalidates; fixed one caller → grep for other callers with the same bug.
4. **Different-path check.** Verify through a route you didn't use to build. Wrote code from the spec → exercise it as a user would. Fixed a bug → re-trigger the *original* repro, not your reconstruction of it.
5. **The easy-success check.** If a hard thing passed on the first try, prove the check can fail. Default: break the code on purpose, watch the check go red, restore, watch it go green. If writing breakage to disk is unsafe right now (hot-reloading demo, shared environment), prove it instead with a negative-control assertion that must go red. A test that can't fail verifies nothing.
6. **Blast-radius scan.** List what else touches what you changed (grep callers, check who imports the module). Either confirm each is unaffected or run its tests.

Report honestly: if a check failed or was skipped, say so in your summary. "Done except X" is a fine answer; silent gaps are not.

## Part 3: Dig Deeper vs. Move On

When you hit something surprising or get stuck, apply these rules in order:

1. **The two-attempt rule.** If the same approach has failed twice, the third attempt is forbidden — and "approach" means the hypothesis being acted on, not the edit's surface mechanism: a new wrapper around the same guess is still the third attempt. Your *diagnosis* is wrong, not your execution. You are now in a debugging session: re-read the error verbatim, then hand off to debug-mantra if it is installed, otherwise to `mattpocock-skills:diagnosing-bugs`.
2. **The one-sentence explanation test.** If you observe something surprising and cannot explain it in one sentence, it is a landmine in your causal path — dig until you can explain it. "It passes now and I don't know why" is the most dangerous state in software; the bug is still there and now it's hidden.
3. **The next-action test.** Ask: "would the answer change what I do next?" If no, stop digging — note the finding and move on. Understanding everything is not the task.
4. **The causal-path test.** Is the anomaly upstream of, or entangled with, your change? Dig. Is it pre-existing and orthogonal (a deprecation warning, an unrelated flaky test, ugly code you didn't touch)? Note it in your final report and move on. Fixing it uninvited expands the blast radius of your change.
5. **The scope test.** Are you polishing beyond what the ask requires (extra config options, speculative generality, refactoring neighbors)? That is gold-plating — move on. The ask is the contract.

### Example: three surprises during one bugfix

While fixing a timeout bug you notice:
- *Your new test passes even before you apply the fix.* → **Dig** (rule 2: you can't explain it; rule 4: it's your causal path). The test isn't testing what you think — fix the test first.
- *An unrelated module logs a deprecation warning.* → **Move on** (rule 4: pre-existing, orthogonal). Add one line to your final report: "unrelated: module X logs a deprecation warning."
- *The timeout value seems oddly low and you're tempted to redesign the retry policy.* → **Move on** (rule 5: beyond the ask). Fix the bug; mention the redesign idea as an optional follow-up.

## Quick Reference

| Mode | You're doing it right when | Exit when |
|------|---------------------------|-----------|
| Orient | Reading, reproducing, writing the done-sentence | You can state done + the riskiest assumption |
| Execute | One checkable sub-task at a time | Its check passes, or evidence contradicts the plan |
| Verify | Running Part 2's six checks | Fresh output covers every clause of the ask |

## Rationalizations

| Thought | Reality |
|---------|---------|
| "I'll clarify the goal as I go" | You'll optimize the wrong thing. Done-sentence first. |
| "Easy parts first, for momentum" | Momentum toward a dead end. Riskiest assumption first. |
| "It compiles / tests pass, so done" | Passing your plan ≠ meeting the ask. Run the clause diff. |
| "One more tweak will fix it" (3rd try) | Two-attempt rule. The diagnosis is wrong, not the tweak. |
| "It works now, moving on" (unexplained) | Unexplained fixes are hidden bugs. One-sentence test. |
| "While I'm here, I'll also clean up…" | Scope test. Note it, report it, don't do it uninvited. |
| "I basically know this codebase" | Hard tasks live in the gap between "basically" and "actually." Go read. |
| "The full procedure is overkill here" | Write steps 1–2 anyway. The collapse rule decides from the done-sentence's shape, not from your mood. |

## Red Flags — STOP and Re-Orient

- You cannot state "done" in one sentence
- Third attempt with the same approach
- Claiming completion without fresh command output from this session
- Editing code you haven't read
- A sub-task's success can't be checked until several later sub-tasks also finish
- Something surprising happened and you kept going without explaining it

**All of these mean: return to Orient mode before doing anything else.**
