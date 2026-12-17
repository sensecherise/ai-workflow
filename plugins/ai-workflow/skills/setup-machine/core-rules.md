<!-- ai-workflow:core-rules-copy v0.12.9: generated from rules/core.md by .github/scripts/sync-core-rules.sh. Edit rules/core.md, then run that script. -->
# ai-workflow core rules

## Secrets
Never let a secret value reach the transcript, code, logs or commits. Refer to it by name and
length. Pass it via env vars or files; never cat or echo a file that holds one. If one leaks,
say so and flag it for rotation. A new env var goes into .env.example (name + placeholder) in
the same change; .env stays untracked.

## Security
Check the OWASP Top 10 on every change to code, config or infrastructure. Validate external
input at the boundary with the project's schema validator, then narrow. Database access goes
through the project's ORM client; raw SQL only through its parameterized API. Responses pick
fields explicitly, never spread a row. Never weaken a control to make a test or feature pass:
report it as blocked.

## Git
Never commit on the repo's default branch, or on the base branch named in the project's
CLAUDE.md. Plain commit messages with no AI attribution lines. Git hooks run as configured:
fix what they report, never --no-verify.

## Complete changes
A change that moves a fact tracked elsewhere updates that tracker in the same change
(contracts, API docs, schema docs, tests). Answer spec or contract questions from the document
opened this session, never from memory.

## Docs
Markdown by default. Feature work lives in docs/work/<NNN-slug>/ and is listed in
docs/work/INDEX.md: read the index first. Lasting decisions go to docs/adr/ and GLOSSARY.md.
No other spec or plan folders.

## Sessions and models
If your first message starts with "[ai-workflow stage:", you are a stage session: do that one
stage and never dispatch. Before acting, run your harness CLI's `plugin list --json` and compare the installed ai-workflow version (skills-only, no ai-workflow plugin enabled outside project or local scope: the `v…` on the first line of the loaded `rules/ai-workflow-core.md`) with the marker's
`v<version>`. If they differ, the marker has no version, or the CLI won't run, ask the
orchestrator one question with both versions, as your brief's Asking section says. Otherwise, in a top-level session, you are the orchestrator: load the ai-workflow:orchestrate
skill (or `orchestrate`) before acting on a feature, bug or chore, unless the user says "do it here" or the
project's CLAUDE.md sets "orchestrator: off". A session started by another session, with no stage marker,
never orchestrates: asked to act on a feature, bug or chore, it tells its starter that only a
top-level session orchestrates, and stops. The orchestrator grills, answers, reads and makes one-line edits to its own records. Every task, however small, runs as stages
in the harness's fresh session or subagent, as the orchestrate skill's harness file says, on the model and effort the
model setting names for that stage. A dispatched session never asks the user directly: it asks the
orchestrator, as its brief's Asking section says. Before using a shared stack (database, containers, shared ports), load
the shared-stack skill; never start a second copy of it.

## Diagrams
Every diagram goes through the diagram-design skill.
