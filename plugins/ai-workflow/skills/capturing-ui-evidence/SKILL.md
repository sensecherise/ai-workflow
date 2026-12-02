---
name: capturing-ui-evidence
description: Use when producing screenshot evidence that a test case's expected result actually happened — annotated or red-framed captures, screenshots in more than one locale, evidence pasted into a QA workbook or spreadsheet, or any capture of transient UI (snackbar, toast, validation message, dialog) that disappears on reload.
---

# Capturing UI Evidence

## Overview

Evidence is not a screenshot of the app. It is a screenshot that **proves one specific claim** — the
Expected Result of one test case — to a reviewer who was not there.

**Core principle: a green test suite proves nothing about the image.** The test asserts; the
screenshot is a separate side effect. A suite can pass 200/200 while every image shows the wrong
element, the wrong locale, or a blank card. Only opening the file catches that.

## The Iron Rule: wait for the target script before you shoot

Translation keys are usually English strings. Shoot before the bundle resolves and i18next renders the
**key**, so a fully English page lands in `<TC>_th.png`. Nothing downstream catches this: the file
exists, the test passed, the reviewer sees a plausible screenshot of the wrong locale.

```ts
// gate the NON-English locale only — for English, keys == values, so the bug cannot appear
if (lang === 'th') {
  await page.waitForFunction(() => /[฀-๿]/.test(document.body.innerText),
                             null, { timeout: 15_000 });
}
```

Generalize the character class to the target script. This is the single most-missed step: in a
controlled baseline, **0 of 4 agents** included it unprompted; with this skill, 4 of 4 did.

Corollary: **never `clearCookies()` without re-setting the locale cookie.** Detection falls back to
`<html lang>` and you file the wrong language again.

## Transient state

Snackbars auto-hide, validation text clears, dialogs close. Drive the whole flow **once per locale**,
setting the locale cookie *before the first navigation* — never establish the state, then reload to
swap language, because the reload destroys the state you came to photograph.

Agents tend to get this right unprompted. The failure mode to actually guard is subtler: waiting on
"a snackbar" rather than *the* snackbar. Assert its **text** before shooting, or a lockout or
validation toast gets filed as the credentials error.

## Quick Reference

| Trap | Symptom in the image | Fix |
|---|---|---|
| Reload after state | Blank form; no snackbar | Drive once per locale (above) |
| i18n key fallback | `_th.png` shows an English page | Wait for target-script text before shooting |
| `clearCookies()` | Locale silently reverts | Re-set the locale cookie after clearing |
| Unclamped frame | Frame cut off at page edge | Clamp the box to the page rect |
| Region past viewport | Red box with no bottom edge | `fullPage: true` |
| Nested wrappers | Frame hugs a button, not the card | Anchor on the leaf, walk to the outermost wrapper |
| Framed the sibling | Frame on username when row is about password | Index the **input**, not the wrapper (see below) |

## Framing the right element

Component libraries nest their wrappers. In MUI, one `TextField` renders **several** nested
`.MuiFormControl-root`, so `.MuiFormControl-root >> nth(1)` is still *field zero*. Anchor on the
thing that is unique — the i-th `input` — then walk **up** to the outermost wrapper:

```ts
// the label + input + helper-text region around the i-th input on the page
const field = (p: Page, i: number) =>
  p.locator('input').nth(i)
   .locator('xpath=ancestor::*[contains(@class,"MuiFormControl-root")][last()]');
```

`[last()]` on a reverse axis is the *farthest* ancestor. Do not use `filter({ has: locator.nth(i) })`:
`has` re-roots the inner locator at each candidate, so it asks for "the i-th input inside this
wrapper" — always index 0 — and hangs.

To frame a card, require **two** things inside it, or you match the button's own wrapper:

```ts
const card = (p: Page) =>
  p.locator('div').filter({ has: submitButton(p) }).filter({ has: p.locator('input') }).last();
```

## Clamp the frame, or lose an edge

An element flush with a page edge (a navbar at `y=0`) gets a frame drawn at `-pad`, and that side is
cropped away by the screenshot. The result is a red box with a missing edge — indistinguishable from a
region that ran past the viewport. Clamp the box to the page rect; handle `position: fixed` ancestors
separately (they must not have scroll offsets added). Baseline: 1 of 3 agents clamped.

## Implementation

`frame.ts` in this directory is the drop-in overlay: clamps to the page box, handles
`position: fixed` ancestors, and removes itself after the shot. Adapt, don't rewrite.

## Make the run resumable

A 40-minute capture **will** be interrupted. If the run mutates accounts (password changes, lockouts),
a restart re-mutates them.

- Skip a case when both language files already exist.
- Restore mutated state in `finally` / `afterEach`, **not** at the end of the happy path — a spec that
  throws in `setup` leaks the flag it just set.
- Reuse one session across many cases; re-authenticating per case is what trips lockouts and bot
  challenges.

## Common Mistakes

- **Trusting the count.** `N files exist` and `N tests passed` are the same claim: the pipeline ran.
- **Auditing with yes/no.** When delegating a visual check, ask what the box *encloses* and what text
  is legible, then judge that against the Expected Result yourself. A verdict field invites agreement.
- **Never comparing images across cases.** Two rows sharing a byte-identical PNG means one of them is
  wrong. Nothing else in the pipeline detects this — hash them.
- **Recapturing a structural bug.** If the frame is on the wrong element, re-running redraws the same
  wrong frame and the gate goes green. Fix the locator first. Only *transient* failures (a race, a
  missed wait) are fixed by a plain re-run.
- **Recapturing an app defect.** If the image faithfully shows the app contradicting the spec, the
  evidence is correct. Report it; do not delete it.
