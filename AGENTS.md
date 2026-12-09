# Agent guide

- Start with the [repository commands](README.md#generate-and-verify) and the [adapter decisions](docs/design.md#adapters).
- Keep Grafana and Prometheus alert behavior aligned when changing a shared rule.
- Check [the CI workflow](.github/workflows/check.yml) for the verification budget.
- Reference GitHub Actions by release tag, not commit SHA.
  Keep lockfile checksums, module revisions, and diagnostic provenance separate from workflow `uses:` references.
- Run [the formal verification skill](.claude/skills/formal-verification/SKILL.md) when changing the textfile alert condition, timing, or model.
- Define one rule per file in `rules/` and `plugins/` and put shared helpers in separate modules.
- Link to source files for facts that can drift, including upstream pins, artifact names, and tool versions.
