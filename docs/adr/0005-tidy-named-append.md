# Tidy may append evidence to one named ticket in another feature

Tidy never touches another feature's folder, with one exception: when its brief names an evidence target (one ticket file in another feature's folder, plus the evidence), tidy appends that evidence at the end of that file, changing no existing line, in its one tidy commit. With no named file the rule holds in full. We chose this over a separate evidence stage, which feature 002 needed to write its evidence into 001's ticket 09, because the scope stays one named file and the diff proves it: `git diff --numstat` on the other feature's whole folder lists only the named file, with 0 deleted lines (1 only when HEAD's copy lacked a final newline, checked with `git show HEAD:<file> | tail -c1`), and `git status --porcelain --untracked-files=all` on that folder lists only the named file, so no new file slips in.

## Consequences

- Two gaps from 003's re-verify were closed in plugin 0.8.1: the check now runs `git status --porcelain --untracked-files=all` to catch an untracked new file in the other folder, and allows the 1 deleted line only when HEAD's copy lacked a final newline, so a rewritten last line fails.

Source: docs/work/003-dogfood-limits/grill.md decision 4, PR https://github.com/sensecherise/ai-workflow/pull/18.
