# Stage briefs

Every brief is the base template with one stage variant applied. First paste each `<harness: …>` block from "Brief text" in your harness file (the orchestrate skill names it) where it stands, in the base template and in the variants. Keep the base's sections in order. A variant adds lines to the sections it names. It replaces a base line only where it names that line. The base Rules always stay. Replace every `<placeholder>`. Delete a line that does not apply rather than leaving it empty. Fill `<model>` and `<effort>` from the model setting's `resolve`, as your harness file's Dispatch section says. Before you send a brief, check that the only `<…>` left are the ones the stage fills itself: `<installPath>`, `<tmp>`, `<dir>` and `<short sha>`. A harness file's blocks use no others.

## Base template

```text
[ai-workflow stage: <stage> · docs/work/<NNN-slug> · v<version>]
You are a stage session. Do this one stage only and never dispatch other sessions.

Load the playbook
<harness: load the playbook>
In your report, list the playbook steps you followed and any you skipped, with the reason.

Task
<ticket path, bug report, or one-paragraph task>

Start ref
Start at `refs/heads/<start branch>` (commit `<start sha>`). The base branch is `<base>`.
- Run `git log --oneline -1` before any work.
- If HEAD is already at `refs/heads/<start branch>`, go on.
- Otherwise check that this worktree is fresh. All four must hold:
  - It is a linked worktree: the two lines of
    `git rev-parse --path-format=absolute --git-dir --git-common-dir` differ.
  - Its branch is not the base: `git branch --show-current` is not `<base>`.
  - It has no commits of its own: `git merge-base --is-ancestor HEAD refs/heads/<base>` succeeds.
  - It is clean: `git status --porcelain --untracked-files=all` prints nothing.
- If it is fresh, run `git reset --keep refs/heads/<start branch>` and say in your report that you
  reset, from which commit to which. If the reset refuses, do not force it.
- If it is not fresh, or the reset refused, do not reset. Ask the orchestrator (see Asking) and
  wait.

Read first
- docs/work/INDEX.md
- <feature folder files: grill.md, spec.md, the ticket>
- <other files the stage needs>
- Depends on unmerged work: <full ref, such as refs/heads/<branch>, and what it adds>. It is not
  in your checkout until it merges. Do not merge it yourself.

Done means
- <checkable criterion, each with the real evidence that proves it>
- Anything that cannot be checked headless is marked "needs live check" with the exact steps.

Rules
- Work on this worktree's branch. Never commit on the repo's default branch or the base branch
  `<base>`.
- Plain commit messages: no Co-Authored-By, Claude-Session or "Generated with" lines.
- Git hooks run as configured. Fix what they report; never use --no-verify.
- Do not push or open a PR.
- Check the OWASP Top 10 on every change to code, config or infrastructure.
- Never let a secret value into output, code, logs or commits. Refer to it by name and length.
- Pin every subagent you start to model `<model>`, effort `<effort>`.
- Run headless tests only in temp folders, never against another real project.
<harness: headless rule>

Asking
<harness: asking>

Notes
If this session has a shared notes folder, leave hand-over notes there, named
`<stage>-ticket<NN>-<short sha>.md`.

Report
- Branch and commit hashes.
- Start ref: whether you reset to it, and from which commit.
- Files changed.
- Evidence for each "Done means" item.
- What still needs a live check, with the exact steps.
- Not verified: what you could not check, and why.
- Docs that disagree: each conflict you found between docs, code and tools, with file and line.
- The playbook steps you followed.
```

## Spec + tickets

- Load the playbook: no outside skill. Work in this order:
  1. Write `spec.md` from `grill.md`: the problem, each decision with its reason, scope and non-goals, and acceptance criteria a reviewer can check. Take every answer from `grill.md`. Ask the orchestrator about a gap; never fill it yourself.
  2. Split the spec into tickets, one per slice that can be built and verified on its own, smallest useful slice first.
  3. Write each ticket as `tickets/NN-slug.md` with a `**Status:** open` line near the top, its blockers (other tickets by number) and checkable boxes.
- Task: turn `grill.md` into `spec.md` and `tickets/NN-slug.md`.
- Start ref: `refs/heads/<NNN>-grill`, the branch the Grill committed `grill.md`, its visuals and the INDEX line on.
- Rules, added: the local tracker writes into the feature folder, never `.scratch/`. Before you split the work into tickets, send the proposed split to the orchestrator and wait. Also append a decision the orchestrator relays from the person to the feature folder's `grill.md`, quoting their words, and commit it on this branch.
- Done means: `spec.md` and every ticket exist in the feature folder, and each ticket lists its blockers and checkable boxes.

## Implement

- Load the playbook: no outside skill. Work in this order, for a feature or a refactor alike:
  1. Name the data shape first: the types, records, files or messages the ticket changes, and where each is read and written.
  2. Test first. Turn each ticket box that changes behaviour into a test of that behaviour through the public surface (the command, endpoint, page or exported function), not implementation details. Before you change code for that box, run it and show it failing on the behaviour it asserts (not on a missing import or route). Skip this only under one of these exemptions, and for each box you skip, name its exemption in your report:
     - a docs-only or config-only change that changes no behaviour.
     - a change only to how a screen looks (layout, styling, copy): `ai-workflow:ui-check`'s screenshots at every check width are the proof. Any behaviour the same box adds still needs its test.
     - a throwaway prototype or spike, only when the ticket or task calls it a throwaway prototype or spike.
     - a pure refactor: the proof is the existing tests passing before and after, and those tests cover the code you moved. If none do, add one and show it passing before and after.
  3. Make the smallest change that meets every box in the ticket. No refactor or cleanup the ticket did not ask for; a refactor keeps behaviour the same. Then run each step-2 test again and show the same test passing.
  4. Prove it on the real artifact: run the real command, request, page or build, not only the unit tests, and keep the output as evidence.
  5. One commit per logical step, each one building and passing the checks. Commit each test with its code.
- Task: the ticket path.
- Start ref: the base branch `<base>`.
- Rules, added:
  - Search the project's shared component library before you add a UI element or helper.
  - Load `ai-workflow:ui-check` when the change touches UI, `ai-workflow:contracts` when a contract moves, and `ai-workflow:diagrams` before drawing anything.
  - Only when the project's `CLAUDE.md` has a `- **Shared stack:**` line, load `ai-workflow:shared-stack` before any run against the shared stack, with the tag `t-<NN>`. Otherwise delete this line.
  - Only on a route with a feature folder: append a decision the orchestrator relays from the person, or one this brief carries, to your ticket file under a `## Decisions relayed` heading, quoting their words, and commit it on this branch. Never append it to `grill.md`. Otherwise delete this line.
- Done means: every box in the ticket, each with its evidence. A box that changes behaviour carries its test run failing before the change and passing after, or the exemption it falls under.

## Bug repro + fix

- Load the playbook: no outside skill. Work in this order:
  1. Reproduce the bug on the surface where it was reported, and record the steps and output.
  2. Write a test that fails on the bug, and show it failing.
  3. Find the root cause and fix it there, not where the symptom shows.
  4. Run the same test and show it passing, then the rest of the suite.
- Task: the bug report, verbatim.
- Start ref: the base branch `<base>`.
- Rules, added: reproduce the bug on the surface where it was reported before you change code. Write a test that fails on the bug before the fix.
- Done means: the reproduction, the failing test, the fix, and the same test passing.

## Verify

- Load the playbook: no outside skill. Review like this:
  1. Start 2 or 3 independent reviewers as subagents, each on model `<model>` at effort `<effort>`, the verify stage's resolved values. Give each its own `git archive` temp copy of the branch and a different focus: correctness against the ticket; security (the OWASP Top 10, secrets, input checked at the boundary); fit to the spec and the cases it names.
  2. A reviewer's finding is a candidate. It survives only when you rerun it yourself (a command, a test, a probe) and the run proves it.
  3. Grade each survivor by the levels under Done means. Report; never fix.
  4. If you cannot start subagents, review all three focuses yourself and say so in the report.
  5. Check test-first from the implement report: a ticket box that changes behaviour with neither a test run failing before the change and passing after nor a named exemption that fits it is a medium finding.
  Also run the project's verify skill named in its `CLAUDE.md`, and load `ai-workflow:ui-check` when the change touches UI. Only when the project's `CLAUDE.md` has a `- **Shared stack:**` line, load `ai-workflow:shared-stack` before any run against the shared stack, with the tag `t-<NN> verify`.
- Task: review `<base>...<branch>` against the ticket and the spec. Commits under review: `<sha> <subject>`, one per line. Judge proportionately: report real defects, not stylistic nits.
  - Only when verify runs strict: "Strict verify (<reason>): every finding blocks merge, lows included." Otherwise delete this line.
  - Only for the re-verify after the lows round, never under strict: "Re-verify after the lows round. Check only that these fixes landed and nothing regressed: `<sha> <subject>`, one per line. Do not review the rest of the change again. A new low does not block." Otherwise delete this line.
- Read first, added: the implement report, `<implement report>`: the path of the implement stage's hand-over note, or of its report saved to a file.
- Start ref: this paragraph replaces the base Start ref section. You share the orchestrator's checkout, so never reset, check out or switch its branch. Your review branch is `refs/heads/<branch>` (commit `<start sha>`). Run `git rev-parse refs/heads/<branch>`, and if it differs from that commit, ask the orchestrator as Asking says.
- Rules, added. This paragraph replaces the first base Rules line: read-only. You share the orchestrator's checkout. Never edit it, switch its branch, commit, or add a git worktree. Read the change with `git diff <base>...<branch>`. To run the branch's code, export it to a temp folder (`git archive <branch> | tar -x -C <tmp>`) and run there. Give each reviewer its own `git archive` temp copy, not a git worktree. The only file you write in a durable place is your findings note in the shared notes folder.
- Asking: this block replaces the base Asking section, because verify never commits:

<harness: verify asking>

- Done means: a verdict line, `Clean` (no findings), `Clean with lows` (only lows) or `Not clean` (at least one high or medium finding). Then the findings, highest level first, each with its level and a one-line reason for that level:
  - high: a security hole, data loss, a secret leak, or the change does not do what the ticket asks.
  - medium: a real defect a user is likely to hit, or a safeguard the change promises that is missing or untested.
  - low: an edge case unlikely in practice, a misleading message, a missing test for harmless behaviour, docs wording.
  Rerun each finding yourself before you list it, and give the command and its output.

## Fix round

- Load the playbook: delete this block. A fix round follows the findings, not a playbook. Drop "The playbook steps you followed" from the Report.
- Task: the findings list with each finding's level, pasted in or given by path, and the branch to fix.
- Start ref: the implement branch.
- Rules, added: act only on the listed findings. Fix every high and medium finding. Only when the project's `CLAUDE.md` has a `- **Shared stack:**` line, load `ai-workflow:shared-stack` before any run against the shared stack, with the tag `t-<NN>`. Make one commit per finding, or one small ordered set when findings share a change.
  - Only in the change's one lows round, never under strict: "This is the lows round. Fix the listed lows too. Lows left after it go to the PR body, not to another fix round." Otherwise delete this line, and list no lows unless verify runs strict.
  - Only when verify runs strict: "Strict verify: fix every finding, lows included." Otherwise delete this line.
  - Only on a route with a feature folder: append a decision the orchestrator relays from the person, or one this brief carries, to your ticket file under a `## Decisions relayed` heading, quoting their words, and commit it on this branch. Never append it to `grill.md`. Otherwise delete this line.
- Done means: each finding marked fixed (with its commit and the rerun that shows it gone) or skipped (with the reason), and the checks the findings named rerun with their output.

## PR

- Load the playbook: load `ai-workflow:pr-flow` and follow it. It owns commit shape and the title, the body (Matt `pr`: Summary · Evidence · Merge Danger), the no-attribution rule, the host commands for GitHub and Azure DevOps, and the PR linking. Load `ai-workflow:ui-check` when the change touches UI, so its screenshots go into the Evidence section. Only when the project's `CLAUDE.md` has a `- **Shared stack:**` line, load `ai-workflow:shared-stack` before any run against the shared stack, with the tag `t-<NN>`; its `ship` lock covers any merge or deploy step.
- Task: open the PR for `<branch>` (ticket `<ticket path>`) against `<base>`. Commits it carries: `<sha> <subject>`, one per line.
  - Only when verify left lows that no fix round will take: "Known lows from verify: `<finding> · <reason for low>`, one per line. List each under Merge Danger as a known follow-up." Otherwise delete this line.
- Start ref: the last code stage's branch (the fix-round branch when a fresh fix-round session ran).
- Rules, added. These lines replace the base line "Do not push or open a PR.":
  - Push this branch and open one PR per repo, as `pr-flow` says.
  - <harness: PR follow-up>
  - Never merge. Ask the orchestrator before any merge step.
  - Only on a route with a feature folder: append a decision the orchestrator relays from the person, or one this brief carries, to your ticket file under a `## Decisions relayed` heading, quoting their words, and commit it on this branch before you push. Never append it to `grill.md`. Otherwise delete this line.
- Done means: the PR is open on the right base with a body per `pr-flow`, any known lows under Merge Danger, and <harness: PR CI>. Report the PR link.

## Tidy

- Load the playbook: load `ai-workflow:tidy` and follow it.
- Task: `<full | partial, ticket NN>` tidy for PR `<PR link>` (one per merged branch) and `docs/work/<NNN-slug>/`. Branches to prune: `<branch>`, one per line. Base branch: `<base>`.
- Evidence target, only when this feature produced evidence another feature's ticket waits on: `docs/work/<MMM-slug>/tickets/<NN-slug>.md`, and the evidence to append (inline, or a notes-folder file path). Append it at the end of that file only, changing no existing line.
- Decisions relayed, only when the person answered one after the PR stage pushed: the person's quoted words, one per line, to promote with the feature's other decisions. Otherwise delete this line.
- Start ref: the base branch `<base>`.
- Rules, added. This line replaces the base line "Do not push or open a PR.": push nothing and open no PR, except that `tidy.sh branch` deletes the listed, merge-proven branches on the remote.
- Done means: every `tidy.sh` line in the report, with every deletion and every HELD target; lasting decisions in `docs/adr/` and `GLOSSARY.md`; in full mode the closed INDEX line with the PR link and no feature folder, in partial mode the ticket marked merged; with an evidence target, the `git diff --numstat` of that target's whole feature folder listing only the target file with 0 deleted lines (1 only when `git show HEAD:<target file> | tail -c1` shows HEAD's copy lacked a final newline), and `git status --porcelain --untracked-files=all` on that folder listing only the target file; one tidy commit on this branch.

## Example: implement brief (Claude Code)

```text
[ai-workflow stage: implement · docs/work/014-csv-export · v0.9.0]
You are a stage session. Do this one stage only and never dispatch other sessions.

Load the playbook
Load `ai-workflow:ui-check` with the Skill tool, since this ticket adds a button. Never load a
skill whose frontmatter sets `disable-model-invocation`, and never read its files by path: this
brief gives the steps.
No outside skill. Work in this order, for a feature or a refactor alike:
1. Name the data shape first: the types, records, files or messages the ticket changes, and
   where each is read and written.
2. Test first. Turn each ticket box that changes behaviour into a test of that behaviour
   through the public surface (the command, endpoint, page or exported function), not
   implementation details. Before you change code for that box, run it and show it failing on
   the behaviour it asserts (not on a missing import or route). Skip this only under one of
   these exemptions, and for each box you skip, name its exemption in your report:
   - a docs-only or config-only change that changes no behaviour.
   - a change only to how a screen looks (layout, styling, copy): `ai-workflow:ui-check`'s
     screenshots at every check width are the proof. Any behaviour the same box adds still
     needs its test.
   - a throwaway prototype or spike, only when the ticket or task calls it a throwaway
     prototype or spike.
   - a pure refactor: the proof is the existing tests passing before and after, and those
     tests cover the code you moved. If none do, add one and show it passing before and after.
3. Make the smallest change that meets every box in the ticket. No refactor or cleanup the
   ticket did not ask for; a refactor keeps behaviour the same. Then run each step-2 test
   again and show the same test passing.
4. Prove it on the real artifact: run the real command, request, page or build, not only the
   unit tests, and keep the output as evidence.
5. One commit per logical step, each one building and passing the checks. Commit each test
   with its code.
In your report, list the playbook steps you followed and any you skipped, with the reason.

Task
docs/work/014-csv-export/tickets/02-export-endpoint.md

Start ref
Start at `refs/heads/develop` (commit `3f9c2ab`). The base branch is `develop`.
- Run `git log --oneline -1` before any work.
- If HEAD is already at `refs/heads/develop`, go on.
- Otherwise check that this worktree is fresh. All four must hold:
  - It is a linked worktree: the two lines of
    `git rev-parse --path-format=absolute --git-dir --git-common-dir` differ.
  - Its branch is not the base: `git branch --show-current` is not `develop`.
  - It has no commits of its own: `git merge-base --is-ancestor HEAD refs/heads/develop` succeeds.
  - It is clean: `git status --porcelain --untracked-files=all` prints nothing.
- If it is fresh, run `git reset --keep refs/heads/develop` and say in your report that you
  reset, from which commit to which. If the reset refuses, do not force it.
- If it is not fresh, or the reset refused, do not reset. Ask the orchestrator (see Asking) and
  wait.

Read first
- docs/work/INDEX.md
- docs/work/014-csv-export/grill.md, spec.md, tickets/02-export-endpoint.md

Done means
- Every box in ticket 02, each with the test or command output that proves it. A box that
  changes behaviour carries its test run failing before the change and passing after, or the
  exemption it falls under. The Export CSV button's look is a change only to how a screen
  looks, proven by ui-check's screenshots; the download it starts still needs its test.
- The download from the report page needs a live check: open the monthly report, click
  Export CSV, open the file and compare its rows with the table.

Rules
- Work on this worktree's branch. Never commit on the repo's default branch or the base branch
  `develop`.
- Plain commit messages: no Co-Authored-By, Claude-Session or "Generated with" lines.
- Git hooks run as configured. Fix what they report; never use --no-verify.
- Do not push or open a PR.
- Check the OWASP Top 10 on every change to code, config or infrastructure.
- Never let a secret value into output, code, logs or commits. Refer to it by name and length.
- Pin every subagent you start to model `sonnet`, effort `high`.
- Run headless tests only in temp folders, never against another real project.
- Never read a working directory outside this repo, even one the user settings attach. In a
  headless `claude -p` run, block each attached directory with a deny rule
  (`--settings '{"permissions":{"deny":["Read(//<dir>/**)"]}}'`) and check the log for reads there.
- Search the shared component library before you add a UI element or helper.

Asking
Never ask the person directly: no AskUserQuestion, approval prompts or wrap-up questions. Send
each question to the orchestrator with SendMessage (to: the `local_…` id of the session that
started you, or "main" if you are a subagent), with the options, your recommendation first, and
the paths of any files that show the choice. Then end your turn idle and wait for the relayed
answer.

Notes
If this session has a shared notes folder, leave hand-over notes there, named
`implement-ticket02-<short sha>.md`.

Report
- Branch and commit hashes.
- Start ref: whether you reset to it, and from which commit.
- Files changed.
- Evidence for each "Done means" item.
- What still needs a live check, with the exact steps.
- Not verified: what you could not check, and why.
- Docs that disagree: each conflict you found between docs, code and tools, with file and line.
- The playbook steps you followed.
```
