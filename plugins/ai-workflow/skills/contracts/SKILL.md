---
name: contracts
description: Cross-repo contract log for an API or shared database schema one repo produces and another consumes. Use when changing such an endpoint or table (producer), or before touching code that depends on one (consumer).
---

# contracts

Each contract has a log at `<workspace>/contracts/<name>.md`, where `<workspace>` is the root of the workspace repo that holds the sub-repos. The project's `CLAUDE.md` names which contracts it produces and which it consumes.

The log has a `## Recent changes` section, newest entry on top.

## Producer

In the same change as the code, add an entry at the top of `## Recent changes`:

```markdown
### <YYYY-MM-DD> · <METHOD /path or table name>
<request and response shape, or the DDL>
Breaking change: yes/no — <reason>
```

The log lives in the workspace repo, so its commit and PR go there, next to the code PR in the sub-repo (one PR per repo, see `pr-flow`). Link the two PRs to each other.

## Consumer

1. Before editing code that depends on a contract, open its log and read `## Recent changes`.
2. Before editing, call out every breaking entry that hits the code in hand.
3. After adapting, name each entry you adapted to by its date and endpoint or table.

Answer contract questions from the log you opened this session.
