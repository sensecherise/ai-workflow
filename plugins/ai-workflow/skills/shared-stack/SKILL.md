---
name: shared-stack
description: Check whether this project shares one running stack across worktrees, and load its rules only if it does. Use when a stage brief names shared-stack, before any run against a shared database or containers, or in tidy.
---

# shared-stack

Open the project's `CLAUDE.md` and look for a line that starts with `- **Shared stack:**` inside the `ai-workflow:project` block.

**Line absent:** No shared stack: stop here, apply nothing from this skill. Do not read any other file of this skill, and do not mention this skill or a shared stack in your output or report.

**Line present:** read `rules.md` in this skill's base directory (the directory Claude Code shows when this skill loads) in full, and follow it.
