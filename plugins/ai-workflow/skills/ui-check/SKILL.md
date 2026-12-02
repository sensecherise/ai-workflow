---
name: ui-check
description: Visual check of a UI change at three widths before it counts as done. Use in a verify or implement stage when a stage brief names ui-check, or whenever a change alters what a screen looks like.
---

# ui-check

A UI change is done only after you have looked at it at every check width. Passing unit tests do not count.

## Widths

Read the project's `CLAUDE.md`. If it has a line labelled `UI widths` or `UI check widths` followed by a list of pixel widths, use those widths. Ignore bold, list markers, case, spacing and a trailing `px`: `UI widths: 1280, 1440` and `- **UI check widths:** 375, 768, 1024 px.` both count. Otherwise use **1280, 1440 and 1920**. Say which you used and where they came from.

## Steps

1. List every screen the change touches: each route, dialog, panel or state that renders differently after the change.
2. Run the app. Screenshot each changed screen at each width, at the viewport size itself, not a scaled-down page.
3. In each shot, check every row of controls:
   - Controls in one row share a top edge, a bottom edge and a height.
   - Labels line up with each other and with their controls.
   - The row wraps cleanly when it runs out of room, with no overlap, clipping or orphaned control.
4. Fix what is off, then shoot that screen again at every width. Repeat until every shot passes.
5. Keep the final shots. They go in the PR body's **Evidence** section (see the `pr-flow` skill), labelled with screen and width.

Done means: every changed screen has a passing shot at every width, and the final set is saved for the PR.
