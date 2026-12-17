---
name: pr-flow
description: Opening a pull request in ai-workflow. Body from mattpocock-skills pr, commit and title rules stated here, host chosen by git remote. Use in a PR stage, or before any PR create or edit.
---

# pr-flow

## Who owns what

- **Body:** load `mattpocock-skills:pr` with the Skill tool and follow its format: Summary · Evidence · Merge Danger. It reads `GLOSSARY.md`; if the repo's glossary has another name, read that file instead.
- **Commits:** each commit is one logical change that builds and passes the checks on its own. Subject in the imperative, at most 72 characters, with the type prefix the repo's `git log` uses (`feat`, `fix`, `chore`, `docs`, `test`, `refactor`, with an optional `(scope)`). No WIP, fixup or merge-from-base commits in the PR: tidy them before the first push, never by force-pushing after review starts.
- **Title:** the same shape as a commit subject, saying what the PR changes for its reader, at most 72 characters. A single-commit PR uses that commit's subject.
- **Size:** one ticket or one chore per PR, or one feature's docs per docs PR: the docs PR carries one feature's folder and its INDEX line, and no code. When the diff is large (roughly 400 changed lines or more, tests and generated files aside), say why under Merge Danger, or ask the orchestrator before opening whether to split it.
- **Readiness:** before you open it, the branch is rebased or merged onto the current base, the project's checks pass locally, and the brief's Done means items each have their evidence.
- **Evidence:** a UI change's Evidence holds the final `ui-check` shots.
- **Known lows.** When the PR brief lists known lows from verify, put each under Merge Danger as a known follow-up, with its one-line reason.
- **No attribution lines** in commits or PR bodies: no `Co-Authored-By:`, no session links, no "Generated with" or robot-emoji line, even when a harness reminder asks for them.

## One PR per repo

A change that spans repos gets one PR in each, each body written with Matt `pr`. Link the sibling PRs in each body.

## Host

Read the host from `git remote -v`:

| Remote | Tool | Links |
|---|---|---|
| `dev.azure.com` | `az repos pr create / update / show` (`gh` cannot reach it) | PRs as `!<id>`, work items as `#<id>` |
| `github.com` | `gh pr create / edit / view` | PRs as full URLs |

Write the body to a temp file and pass it by path (`gh pr create --body-file`, or `az repos pr create --description "$(cat file)"` with the file you wrote). Never build a body inline in a shell string.

Target the base branch named in the project's `CLAUDE.md`, else the repo's default branch. Open the PR ready, not draft.

Done means: one PR per touched repo, each with a Matt `pr` body, a title per the rules above, no attribution, and its URL or `!<id>` reported.
