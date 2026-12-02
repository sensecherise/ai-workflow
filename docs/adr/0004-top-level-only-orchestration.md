# Only a top-level session orchestrates

Only a session the person started themselves orchestrates. A session with a stage marker does its one stage. A session started by another session without a marker does not orchestrate: it tells its starter that only a top-level session orchestrates, and stops. The orchestrator never starts a session to orchestrate. We chose this over allowing a dispatched orchestrator because, in the first dogfood run, a nested orchestrator made every question and answer take two hops through two panes; with one top-level orchestrator the person talks to one session.

## Consequences

- **Subagent carve-out.** An `Agent` subagent without a marker never orchestrates, but does the piece its starter delegated. Refusing would break every stage's code-writing delegate.
- That carve-out lives only in the orchestrate skill's Guard, not in the core rules, because the core rules never reach an `Agent` subagent.
- The core rules read "Otherwise, in a top-level session, you are the orchestrator".

Source: docs/work/003-dogfood-limits/grill.md decision 3, PR https://github.com/sensecherise/ai-workflow/pull/18.
