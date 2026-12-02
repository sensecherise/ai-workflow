# The stage marker carries the plugin version, and a mismatch stops the stage

Every stage brief starts with `[ai-workflow stage: <stage> · docs/work/<NNN-slug> · v<version>]`, where the version is the orchestrator's installed ai-workflow plugin (from `claude plugin list --json`, not the repo's `plugin.json`). Before acting, a stage session compares it with its own installed copy; a different or missing version sends one question to the orchestrator and the stage waits. We chose this over relying on skill rules alone because the tidy stage of feature 002 pushed and opened PR #16 from a brief written before the no-push rule existed: a stale brief carries no new instruction, so only a check the stage runs itself catches it. The `[ai-workflow stage:` prefix is unchanged so every existing marker check still matches.

## Consequences

- The check lives in the core rules, which reach a session only through the SessionStart hook. An `Agent` subagent in the terminal fallback never gets them, so there the orchestrator compares the versions before each dispatch instead.
- Blind spot: a brief stamped by an orchestrator running the same stale installed copy passes. The check targets a brief older than the installed plugin.
- Changing the marker format needs a plugin version bump (0.7.1 → 0.8.0 here), because the plugin cache is keyed by version.

Source: docs/work/003-dogfood-limits/grill.md decision 6, PR https://github.com/sensecherise/ai-workflow/pull/18.
