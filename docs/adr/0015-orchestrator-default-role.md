# Orchestrating is the default role, and the stage marker turns it off

The core rules make every top-level session the orchestrator: before acting on a feature, bug or chore it loads `ai-workflow:orchestrate`. A session whose first message starts with `[ai-workflow stage:` is a stage session and never dispatches. "Do it here" skips the orchestrator for one task, and `orchestrator: off` in a project's `CLAUDE.md` turns it off there. We chose this over a skill-description trigger, which loads unreliably, and over a main-thread `agent` setting, which also applies to dispatched sessions. The marker is needed because dispatched sessions run the same SessionStart hook and would otherwise dispatch again. ADR 0004 later narrowed the default to top-level sessions only.

Source: docs/work/001-ai-workflow/grill.md decision 21, pre-public PRs 1 and 2.

Amended by ADR 0020: the orchestrator's own edits are limited to its records, and every task goes through its stages however small.
