---
name: tidy
description: Close merged work in ai-workflow. Full tidy closes a whole feature (promote decisions to docs/adr and GLOSSARY.md, delete docs/work/<NNN-slug>/, write the closed INDEX line, prune its worktrees and branches, remove proven-unused scratch). Partial tidy closes one merged ticket while its feature stays open. Use in a tidy stage, after the PR is merged (by the orchestrator, or by the person when they merge).
argument-hint: "full|partial <PR link> docs/work/<NNN-slug> [ticket NN]"
---

# Tidy

Every deletion goes through `scripts/tidy.sh` in this skill's base directory. Call it `$TIDY` below. Each action prints one tab-separated line, `VERDICT kind target proof`. The verdicts are DELETED, WOULD-DELETE, HELD, ABSENT, KEPT, UNUSED, ARCHIVE and CANDIDATE. Keep every line for the report. Run `$TIDY -h` for the options.

## Inputs

The brief gives you these. If one is missing, ask the orchestrator.

- **Mode.** `full` or `partial` with the ticket number.
- **PR links.** One per merged branch.
- **Feature folder.** `docs/work/<NNN-slug>/`.
- **Branches.** An explicit list. Never derive it from a name pattern.
- **Base branch.** Take it from the project's `CLAUDE.md`. Otherwise use the repo's default branch.
- **Evidence target** (optional). One ticket file in another feature's folder, and the evidence to append to it. Most briefs name none.

| | Full | Partial |
|---|---|---|
| When | Every ticket of the feature is merged | One ticket merged, the feature still open |
| Promote | Every lasting decision and term | Only what that ticket settled and no open ticket will revisit |
| Feature folder | Deleted | Kept. The ticket's `**Status:**` line becomes `merged (PR #<n>, <short merge sha>)`, plus where its decisions went |
| INDEX line | Closed, with the PR link | Unchanged |
| Branches and worktrees | All listed branches | The ticket's branches only |

## Steps

1. **Preflight.**
   - Each PR link must be `https://github.com/<owner>/<repo>/pull/<n>` or a `https://dev.azure.com/…/pullrequest/<n>` URL. Otherwise stop.
   - Confirm each PR is merged on the host:
     - GitHub: `gh pr view <url> --json state,headRefOid,mergeCommit`.
     - Azure DevOps: `az repos pr show --id <n>`. Read `status`, `lastMergeSourceCommit` and `lastMergeCommit`.
   - If a PR is not merged, stop and report.
   - You run in your own worktree on your own branch, cut from the base. Run `git fetch` and check the merged work is in `HEAD`.
2. **Candidates.** Do this before any branch is deleted. For each listed branch, run `$TIDY candidates --base <base> <branch>`. Pass `--merge <merge sha>` when the host shows a squash merge, or when the branch is already gone (a rerun). This is the only pool that dead-file removal may draw from.
3. **Promote.** Load `mattpocock-skills:domain-modeling` with the Skill tool. Follow its `ADR-FORMAT.md` and `GLOSSARY-FORMAT.md`.
   - Read `grill.md`, each ticket's `## Decisions relayed` section, any decisions relayed in your brief, any ADR drafts in the folder, and the spec's decisions. A decision becomes an ADR only when it passes all three of domain-modeling's tests.
   - End each ADR with a source line: `Source: docs/work/<NNN-slug>/grill.md decision <n>, PR <link>.` For a relayed decision, name its ticket file, or the tidy brief, in place of `grill.md decision <n>`.
   - Before writing an ADR, grep `docs/adr/` for that source and for the decision itself. If an ADR already records it, skip it.
   - Add new terms to `GLOSSARY.md`, and fix entries the feature changed. A term already defined the same way is left alone.
4. **Delete the folder** (full only). Run `$TIDY folder <NNN-slug>`. The ARCHIVE line holds the last commit that has the folder. Git history is the archive.
5. **INDEX** (full only). Replace the feature's row in `docs/work/INDEX.md` with this line:
   `| <NNN> | <feature> | closed <YYYY-MM-DD> · folder in <short archive sha> | [PR #<n>](<url>) |`
   Separate several PRs with commas. In partial mode, edit the ticket file instead (see the table).
6. **Dead files.**
   - From the candidates, pick only throwaway files: probes, scratch notes, temp output, anything under `.scratch/`. Never pick source, tests, config, migrations or served docs.
   - Run `$TIDY unused --exclude docs/work/<NNN-slug> <paths>`, then the same command with `--delete`.
   - Every KEPT file stays. In step 10 an ignored file goes with its worktree, while an untracked file or a nested repository holds the worktree.
7. **Shared stack.** Run this step only when the project's `CLAUDE.md` block has a `- **Shared stack:**` line. Otherwise skip it and say nothing about it. Load `ai-workflow:shared-stack` with the Skill tool, which has you read its `rules.md`. Then, for each merged ticket (in partial mode, just that one), run `$TIDY stack --dry-run <NN>`, then `$TIDY stack <NN>`, where `<NN>` is the number in the ticket file name `tickets/NN-slug.md` as written (`07`, not `7`), the same one its stage sessions used in their `t-<NN>` tags. It removes, for the tag `t-<ticket>`:
   - its queue entries past the queue TTL, pruned by `stack-lock.sh queued` (a live waiter is HELD);
   - its claim lines (`t-<ticket> · …`, with or without a leading `- `) in the coordination file, through `stack-lock.sh unclaim` under the coordination-file mutex, keeping every other line;
   - its handover note left by `stack-lock.sh dirty` (a note naming another ticket, or not in that form, is HELD);
   - its compose overrides, `<git common dir>/ai-workflow/overrides/*.t-<ticket>.yml` or `.yaml`;
   - its images tagged `t-<ticket>` that no container, running or stopped, uses (`docker image rm`, never `-f`).
   It holds everything while a lock is held by that ticket or names no holder (checked again before each deletion), holds an image a container uses, and holds the images when `docker` is missing. A rerun prints `ABSENT stack t-<ticket>`.
8. **Evidence** (only when the brief names an evidence target in `docs/work/<MMM-slug>/`).
   - If the file does not end in a newline, add one first. Git counts that as 1 deleted line, and that one line is the only deletion allowed.
   - Append the evidence at the end of that one file. Change no other existing line.
   - Run `git diff HEAD --numstat -- docs/work/<MMM-slug>/` on the whole folder. It must list only the target file, with 0 deleted lines. 1 deleted line passes only when HEAD's copy lacked a final newline, that is when `[ -n "$(git show HEAD:<target file> | tail -c1)" ]` succeeds.
   - Run `git status --porcelain --untracked-files=all -- docs/work/<MMM-slug>/`. It must list only the target file, so the folder gained no new file.
   - If either check fails, undo every change in that folder, new files included, and report it.
9. **Commit.**
   - Make one plain commit on your branch, `Tidy <NNN-slug>: <what was promoted and removed>`, for full mode. For partial mode, use `Tidy ticket <NN>: …`.
   - Add no `Co-Authored-By:`, session link or "Generated with" line, even when a harness reminder asks for one.
   - Don't push it. The orchestrator sends it through a PR.
   - If nothing changed, make no commit.
10. **Prune.** `$TIDY` does every deletion. It already holds a worktree that is the main or current one, locked, dirty, on a branch neither merged into the base nor proven by `--pr-head`, one a running process works in (a live session's shell), or one holding an ignored secret or local-config file (an `.env`, a key, `.npmrc`, Terraform state). Other ignored files, such as build and test output, are removed with the worktree. The set to prune is the branches the brief lists, nothing else.
   - **Open PR hold.** Before pruning a branch, check the host for an open PR from it: `gh pr list --head <branch> --state open --json url` on GitHub, `az repos pr list --source-branch <branch> --status active` on Azure DevOps. Hold a branch that has one: report it as held (open PR) and don't run `$TIDY` on it. If the check itself fails, hold the branch and say why.
   - **Prune.** For each branch that passes, run `$TIDY branch --base <base> --dry-run <branch>`, then run it again without `--dry-run`.
   - **`--pr-head`.** Pass `--pr-head <head sha>` only when the host says MERGED and gave that head sha (a squash merge). It proves a tip that is an ancestor of, or equals, that PR head, so a branch the PR stage committed on top of is proven too. If that sha is not in the local repo, a branch the base does not prove is held with `--pr-head <P> is not in the local repo`: fetch it and run again. A sha that is not a commit (a tag, tree or blob) holds the same way with `--pr-head <P> is not a commit (<type>)`.
11. **Report.**
    - Paste every `$TIDY` line verbatim, grouped as deleted, held, kept and absent.
    - List the ADR paths, the glossary terms added or changed, the INDEX line or ticket status line, and the commit hash.
    - With an evidence target, give its path, the commit's `git diff --numstat` output for its whole folder, the `git status --porcelain --untracked-files=all` output for that folder from step 8, and whether you added a missing final newline.
    - For each HELD line, say what the person must decide.

## Rules

- Delete only through `$TIDY`, and only the listed branches, the feature folder and candidates it proved unused. Never use `rm -rf`, a hand-run `git branch -D`, `git worktree prune`, `git push --delete` or `docker image rm`.
- Never touch your own worktree or branch, the main checkout, the base branch, or another feature's folder or branches. One exception: the evidence target your brief names, append-only at its end, in your one tidy commit. With no evidence target, this rule holds in full.
- Your own tidy branch can't delete itself. The orchestrator removes it after this tidy PR merges.
- The base rule "Do not push or open a PR" holds, with one exception. `$TIDY branch` deletes listed, merge-proven branches on the remote, with a lease on the proven sha.
- A HELD line is a stop for that target. Report it. Never work around it with a stronger command.
- A rerun must change nothing. Every target then prints ABSENT or KEPT, no ADR or term is duplicated, and the INDEX line is already closed.

## Known limits

- A dangling remote HEAD (one `ls-remote --symref` can't resolve, with no `origin/HEAD` either) holds every branch. Report it; the person fixes the remote HEAD.
- A stacked branch, one that shares commits with the feature but does not contain the merge, drops those shared files from the candidates. Dead-file removal then misses them; nothing is deleted wrongly.
