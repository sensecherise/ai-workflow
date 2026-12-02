# Feature folders are temporary: tidy promotes their decisions and deletes them

Every piece of work gets one folder, `docs/work/<NNN-slug>/` (`grill.md`, `spec.md`, `tickets/`), listed in `docs/work/INDEX.md`, and nothing else in the repo holds specs or plans. When the work is merged, tidy promotes each lasting decision to `docs/adr/` and each term to `GLOSSARY.md`, deletes the folder, and leaves one closed INDEX line with the PR link and the last commit that had the folder. Git history is the archive. We chose this over keeping closed specs in the tree, or in tool-specific folders such as `docs/superpowers/specs` or `.cursor/plans`, because agents search the tree: an old spec left there comes back as stale truth, and folders that never close pile up into hundreds of files nobody trusts. One folder per piece of work also works the same on GitHub and Azure DevOps, offline and in worktrees, with no issue tracker.

## Consequences

- A decision that tidy did not promote is gone from the tree. Tidy must read `grill.md` and the spec's decisions before deleting.
- An INDEX line is the only pointer to a closed feature. Its "folder in <sha>" lets anyone read the folder from history.

Source: docs/work/001-ai-workflow/grill.md decisions 6 and 7, PR https://github.com/sensecherise/ai-workflow/pull/1 and PR https://github.com/sensecherise/ai-workflow/pull/12.
