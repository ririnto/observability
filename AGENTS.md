# Agent guide

- [Generate and verify artifacts](README.md#generate-and-verify).
- Keep Taskfile checks limited to Go-managed tools and resources.
- Run the full repository checks with `pnpm check`.
- For adapter changes, consult the [design notes](docs/design.md#adapters).
- Run the [replay](.claude/skills/formal-verification/SKILL.md) when changing the Node Exporter textfile alert condition, timing, or model.
- Link to the source of facts that can drift.
