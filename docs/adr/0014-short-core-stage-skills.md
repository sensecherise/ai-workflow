# A short core loads every session; everything else is a stage skill

The plugin's SessionStart hook loads one short file, `rules/core.md` (under 3 KB), into every session: secrets, security, git, complete changes, docs, sessions and models, diagrams. Every other rule lives in a skill (`ui-check`, `pr-flow`, `contracts`, `diagrams`, `tidy`, `shared-stack`) that a stage brief names, so it costs context only where it is used. We chose this over one large always-loaded rule file, which every session pays for and which mixed team rules with one person's settings and one client's specifics, and over making everything a skill, because security and git rules must not be skippable. Anything only true for one person goes to that person's own `~/.claude/CLAUDE.md`, and anything true for one project to that project's `CLAUDE.md`, never to the core.

## Consequences

- A new rule needs a home decision: core only if every session in every project must follow it.
- The core never reaches an `Agent` subagent, so a rule a subagent must follow goes into its brief or a skill it loads.

Source: docs/work/001-ai-workflow/grill.md decisions 1, 8 and 12 and the rule review, PRs https://github.com/sensecherise/ai-workflow/pull/2 and https://github.com/sensecherise/ai-workflow/pull/6.
