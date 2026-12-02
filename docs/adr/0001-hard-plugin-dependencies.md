# Workflow plugins are hard dependencies, unpinned for now

`ai-workflow` declares mattpocock-skills, pstack and diagram-design in `plugin.json`, and its marketplace allows dependencies from `claude-plugins-official`, `cursor-plugins` and `diagram-design` through `allowCrossMarketplaceDependenciesOn`. We picked this over the fallback (README lines plus a `setup-machine` check for pstack) because one install then brings everything the stage sessions use, and Claude Code itself refuses to load a half-installed workflow. The cost is that the dependencies are hard: if any of the three marketplaces is missing, `ai-workflow` does not load, and the core rules go with it. That is why every install guide must add the three marketplaces first.

## Consequences

- pstack and diagram-design are unpinned and follow their marketplaces' default branches; only mattpocock-skills is pinned (to a commit, by `claude-plugins-official`). This supply-chain risk is accepted until Claude Code 2.1.324, which lets a marketplace source pin a full commit SHA with `ref`. Dependency `version` ranges don't help: the upstream repos have no `<name>--v<version>` tags.
- Trusting a listed marketplace trusts its whole dependency chain.
- This holds on Claude Code only. Codex, Cursor and Antigravity CLI have no dependency field the workflow can use, so there `setup-machine` checks for mattpocock-skills, pstack and diagram-design and installs each missing one from upstream by that harness's route. It shows the exact command and source first and runs it only on the person's yes. The orchestrator refuses to dispatch while one is missing. This repeats the supply-chain risk above. (docs/work/004-multi-harness/grill.md decision 9, PRs https://github.com/sensecherise/ai-workflow/pull/22, https://github.com/sensecherise/ai-workflow/pull/23 and https://github.com/sensecherise/ai-workflow/pull/24.)
- Uninstalling leaves the dependencies; `claude plugin prune` removes only the ones nothing else needs and never one the person installed themselves.

Evidence: ticket 02 of feature 001 (folder in 7746c86) and PR #3 (https://github.com/sensecherise/ai-workflow/pull/3).
