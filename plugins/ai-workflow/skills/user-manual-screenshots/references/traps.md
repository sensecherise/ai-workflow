# Traps — each of these cost a full re-run on the first project (4 books, Oct 2026)

## Pictures

- **Inner-scrolling layouts.** Admin-style apps scroll a content panel, not the window, so `fullPage: true` still cuts
  the bottom off. `shot()` grows the viewport to the panel's scroll height instead. Use `maxH` on long tables, `clipH`
  to crop rows that must not appear (e.g. a test server entry).
- **Shooting too early.** Spinners, half-loaded dashboard numbers, skeleton rows. Always `expect` the heading (or a known
  row) first; for dashboards wait for `networkidle` or for a number to appear.
- **PDF/iframe previews come out blank.** Headless Chromium does not paint an embedded PDF viewer. Don't ship the empty
  frame — delete that shot and describe the preview button from the surrounding screen instead.
- **Transient UI** (toast/snackbar): assert *its text* before shooting, or a different toast gets filed under that name.
  Never reload after creating the state — the reload destroys it.
- A green run says nothing about the images. Open every PNG.

## Clean data on screen (images go to the client)

- **Leak check must fail the shot.** Masking is best-effort; the regex check in `mask-identity.ts` is what guarantees
  nothing slips. Once the PNG exists, no text search can find a name inside it.
- **False positives in the leak regex:** UUIDs contain `e2e`; real UI copy can contain "test"/"ทดสอบ" ("send test to myself",
  "last test result"). Put those exact strings in `ALLOW` — don't weaken `LEAK`.
- **Guard full names only.** A single first name or surname matches ordinary words in the UI.
- **Status filters hide ugly rows.** A local stack with no mail relay shows every email as "failed" — filter the screen to
  the successful rows before shooting, or stage clean data.

## When the database holds real people

Masking the DOM is enough for test-account names. When the *data* is real (employee registry, customers):

1. **Back up** the databases.
2. **Clean:** rename people to fictitious names, empty transactional tables if the story needs a clean start.
3. **Shoot.**
4. **Restore** from the backup.

- Never run the backup step again after the clean — it overwrites the good backup with cleaned data. Make the backup
  script refuse when a backup already exists.
- A text-pattern purge can delete the stack's own login accounts (their names contain "test"). Exempt them, and after
  the clean **assert every account the capture logs in with still exists** — a residue scan won't notice they're gone.
- **The project's e2e helpers may type real names** into search pickers. After the rename the picker waits forever
  (test timeout). Copy the helper for the manual and use story names; don't edit the original.
- Background-job dashboards often count only the newest job per document. Stage example jobs with `submitted_at = now`,
  or the real job created seconds earlier hides them.

## Running

- Order roles so later screens have data: creator → reviewer → reporting/audit → admin.
- One `test()` per area, each with its own login, `--workers=1`. Then `--grep "<area>"` re-shoots one area after a UI change.
- Never press Delete / Send / Submit-for-real / Run job / Save settings. Show the confirm dialog, shoot it, Cancel.
  Data a test creates is removed by that same test.
- Shoot only from a local or test environment, never production.
