# The model setting is per machine, never per project, with no built-in model lists

Which model and effort each stage runs on comes from one file per person and machine: `${XDG_CONFIG_HOME:-$HOME/.config}/ai-workflow/model-setting.json`, outside every harness's own config folder and never committed. It holds one default model and effort per harness, plus optional overrides for named dispatched stages. An override that sets only one field takes the other from the default. Nothing in the plugin names a model. The orchestrator resolves the stage's values before every dispatch, and it refuses to dispatch while the setting is missing. `setup-machine` asks for the setting once and shows one suggestion per harness (opus medium on Claude Code). The suggestion is never a fallback. We chose the machine over the project because the models a person can run depend on their plan, and a project setting would force one person's models on the team. We chose not to keep built-in model lists because four lists go stale, and not to inherit the session's model because a weak orchestrator would then run every stage with no warning. So "Never fable" left the core rules and became one person's own setting.

## Considered Options

- One default for everything. Rejected: verify would always run on the model that wrote the code.
- One line per stage. Rejected: six answers before a new user can start.
- Machine setting plus a project override. Rejected: two places to look.

## Consequences

- A model value is checked by character set only (letters, digits and `._:/-[]=`, 1–80 characters), because it is written into briefs and pstack's role file. Effort must be in that harness's level set, which is a harness fact kept in each adapter.
- `grill` cannot be overridden, because it runs in the orchestrator.
- Stage overrides reach a stage's own subagents (interrogate's reviewers included) through the brief's pin lines, not pstack's role file. pstack's roles follow the Claude Code default only, and there is no role-to-stage map.
- Upgrading from 0.8.x means running the model-setting skill once before the next dispatch.
- The live checks that confirm the guard and dispatch on the desktop and in the terminal are listed in [ADR 0008](0008-subagent-per-stage-reduced-form.md#open-live-checks).

Source: docs/work/004-multi-harness/grill.md decisions 3, 4 and 5, PR https://github.com/sensecherise/ai-workflow/pull/21.
