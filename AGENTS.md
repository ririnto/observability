# Agent guide

- [Generate and check artifacts](README.md#generate-and-check).
- Keep Taskfile checks limited to Go-managed tools and resources.
- Run the full repository checks with `pnpm check`.
- For adapter changes, consult the [design notes](docs/design.md#adapters).
- Run the [replay](.claude/skills/formal-verification/SKILL.md) when changing the Node Exporter textfile alert condition, timing, or model.
- Define one custom lint rule per module and keep shared helpers separate.
- Document each scrape job selected by the mixins in [Target metrics](docs/targets.md).
- Link to the source of facts that can drift.
- Test observable behavior through actual consumers, commands, or rendered interfaces.
- Remove tests that merely compare fixed source or configuration strings or restate declared inputs.
- Document workflows and non-obvious contracts instead of duplicating values discoverable in code, configuration, or CLI help.
- Keep code self-explanatory and omit redundant comments.
- Preserve mandatory notices, non-obvious safety constraints, and actual security or output contracts.
