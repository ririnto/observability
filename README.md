# Observability configuration

This repository packages Prometheus rules, Grafana dashboards and alert rules, and Alertmanager configuration as [rendered artifacts](rendered/).

## Generate and verify

Install [Node.js and pnpm](package.json), [Go](go.mod), and a JDK.

```sh
pnpm install --frozen-lockfile
go tool task generate
go tool task check
```

Edit [the Jsonnet sources](mixins/) and commit the regenerated artifacts with the source changes.
CI compares the checked-in artifacts with a fresh render.

## Guides

- [Deployment](docs/deployment.md) maps each artifact to its consumer and lists the per-integration setup.
- [Target metrics](docs/targets.md) records the job names, scrape paths, and metrics.
- [Design](docs/design.md) explains adapter decisions, upstream inputs, and validation boundaries.
