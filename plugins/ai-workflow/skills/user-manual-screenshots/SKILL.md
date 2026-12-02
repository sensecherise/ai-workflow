---
name: user-manual-screenshots
description: Write end-user manuals (one book per role) with real screenshots captured automatically by Playwright from the running app, then build a print-ready PDF. Use whenever the user wants a user manual, user guide, คู่มือการใช้งาน, training handbook, admin guide or "how-to" document for a web app — especially when they want screenshots in it, want to refresh the screenshots after the UI changed, or ask how to make the AI "capture the screens itself". Also use when re-shooting an existing manual's images. Not for QA test-evidence screenshots (use ai-workflow:capturing-ui-evidence for those).
---

# User manuals with real screenshots

The approach: **Playwright drives the real app screen by screen like a user and calls `page.screenshot()`**;
the manual is Markdown that embeds those PNGs; `build_pdf.py` turns it into an A4 PDF via headless Chrome.
Images come from the real UI, so they can be re-shot in one command whenever the screens change.

This skill ships the parts that are the same in every project — copy them, don't rewrite them:

| File | What it does |
|---|---|
| `scripts/shot.ts` | `shot(page, name, opts)` — settle, mask, grow the viewport to fit inner-scrolling content, capture |
| `scripts/mask-identity.ts` | Rewrites test names/emails on screen before every shot, then **throws** if a forbidden word is still visible |
| `scripts/build_pdf.py` | `manual-<lang>.md` → HTML (images inlined) → PDF with Thai-capable fonts |
| `scripts/check_manual.py` | Every image the manual references exists; lists unused images |
| `assets/masks.template.ts` | The project's own mask rules + leak regex (the only mask file you edit) |
| `assets/manual-shots.template.spec.ts` | Spec skeleton: one `test()` per task area |
| `assets/run.template.sh` | Copies the capture folder into the app's e2e dir and runs it |
| `assets/manual.template.md` | Book skeleton: title, TOC, intro table, numbered sections, FAQ, use-case appendix |
| `references/traps.md` | Failures that each cost a full re-run on the first project — **read before Step 2** |

## Layout to create in the project

```
manuals/
  <role>/
    manual-th.md            # the book (or manual-en.md)
    screenshots/*.png
    capture/
      manual-shots.spec.ts  # from assets/manual-shots.template.spec.ts
      shots-<area>.ts       # one file per task area when the spec grows
      run.sh                # from assets/run.template.sh
  shared/
    shot.ts  mask-identity.ts  masks.ts     # shot + mask copied from scripts/, masks from assets/
  build_pdf.py  check_manual.py
```

Keep capture code out of the app's own test suite: `run.sh` copies it into the e2e folder only for the run,
and the spec skips itself unless `MANUAL_SHOTS=1`, so CI never runs it. It is **not a system test** — say so in the file header.

## Step 1 — Explore, then get the outline approved

1. Find each role's routes and menus in the code (router config, sidebar/nav, permission guards). Write the list of
   **tasks this role can do**, in the order a user meets them: log in → dashboard → each main task → my account → log out.
2. If a spec/SRS/use-case document exists, map each section to its use-case ID (it becomes the appendix).
3. Find how existing e2e tests log in each role and where test accounts live (fixtures, seed, `.env.test`).
   Never print passwords into chat or the manual.
4. **Show the user the outline + the planned screenshot file names, and wait for approval.** Re-shooting is cheap;
   writing 40 pages around the wrong outline is not.

## Step 2 — Capture

Read `references/traps.md` first. Then copy the shared files and write the spec from the template.

Check the app's `playwright.config` before the first run: `testDir` (set `TEST_DIR` for `run.sh` if it isn't `e2e`),
`testMatch` (a custom pattern like `*.e2e.ts` won't pick up `manual-shots.spec.ts` — rename to match), and `projects`
(set `PROJECT=chromium` or similar, or every project re-shoots and overwrites the same PNGs). On Windows run `run.sh` from Git Bash or WSL.

- Navigate by clicking, the way the manual will tell the reader to (`getByRole`/`getByLabel` with on-screen text),
  so the script doubles as a check that the steps you write are real. Use `page.goto` only for a task's starting page.
- `expect` the screen's heading before every `shot()` — a shot of a loading spinner is the most common bad image.
- Name images `<role letter><2-digit order>-<slug>.png` (`a01-login.png`, `a02-dashboard.png`); the order follows the book.
  Stable names let the manual survive a re-shoot untouched.
- Dialog / drawer / dropdown: open → shot → close with Cancel/Esc.
- **Never press anything destructive or outward-facing** — delete, send, submit for real, run a job, save settings.
  Show its confirm dialog, shoot it, press Cancel. Data the script creates for a shot is deleted in the same test.
- Each `test()` stands alone (its own login) so `--grep` can re-shoot one area. Run with `--workers=1`.
- Order roles so later screens have data: the role that creates records → the role that reviews them → reporting/audit roles → admin.

Run it, then **open every PNG and look at it**. A passing run proves nothing about the pictures.

## Step 3 — Write the book

Start from `assets/manual.template.md`. Rules that matter to end readers:

- Numbered sections; each task is numbered steps with its image directly under the step it shows:
  `![แดชบอร์ด](screenshots/a02-dashboard.png)`.
- Button and menu names **exactly as on screen**, in bold. Copy them from the spec's locators — they are already verified.
- Cautions in a blockquote (`>`). Errors the user can fix: say what they see and what to do.
- No code file names, endpoints, table names, ticket numbers or the words mock/test/e2e — the reader is an end user.
- Write in the language of the UI (Thai UI → `manual-th.md`).

## Step 4 — Build and check

```bash
python3 manuals/check_manual.py manuals/<role>
PYTHONUTF8=1 python3 manuals/build_pdf.py manuals/<role> "<Book title>" [--small] [--out path.pdf]
```

`--small` re-encodes images as JPEG q82 (several times smaller, still readable). Then render a few pages to images
and look: boxes instead of Thai letters = font missing; an image split across pages = `max-height` too large.

## Step 5 — Report

Images per book, any screen that could not be shot and why, the PDF path(s), and the command to re-shoot
(`./run.sh <app-dir> --grep "<area>"`).
