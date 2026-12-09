# Agent guide

## Setup

Install pnpm, Go, and a JDK, then run `pnpm install --frozen-lockfile`.
`package.json` and `go.mod` pin the Node.js version and every tool.

## Layout

- `mixins/` holds the Jsonnet sources.
  `rendered/` is generated from them, so edit `mixins/` and run `pnpm generate`.
- `cmd/` holds the Go checkers: `alertparity`, `dashboardcheck`, `formatyaml`, and `workflowcheck`.
- `tests/` holds the promtool unit tests under `prometheus/`, the shell checks, the repository contracts under `repository/`, the lint rule tests under `lint/` and `markdown/`, and `check-tool.sh`, which runs a Go tool pinned in `go.mod` or its CI build.
- `rules/` holds the custom Markdownlint rules, and `.markdownlint-cli2.jsonc` enables them.
- `plugins/` holds the oxlint JS plugins, and `oxlint.config.ts` loads them and sets their options.
- Each file under `rules/` and `plugins/` defines exactly one rule, and shared helpers live in modules of their own.
- `.claude/skills/formal-verification/` holds the TLA+ model and replay for `NodeTextFileCollectorScrapeError`, and `.agents/skills` links to it.
- `licenses/` holds the retained upstream licenses, and [docs/design.md](docs/design.md#upstream-inputs) records which input needs each one.

## Verify

- `pnpm check` runs every check without changing the repository.
  CI stops it at 60 seconds, so keep new checks fast or give them a separate CI step.
- `pnpm generate` rewrites `rendered/`, and `pnpm check:rendered` compares `rendered/` with a fresh generation.
- `pnpm fix` applies the available fixes.
- `go tool task --list` describes each Taskfile task.

## Conventions the checks cannot see

- Read the adapter's section in [docs/design.md](docs/design.md#adapters) before changing a mixin, because each adapter deviates from its upstream source for a stated reason.
- When a fact lives in `rendered/`, `Taskfile.yaml`, or `package.json`, link it instead of restating it in prose.
