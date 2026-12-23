# Observability configuration

This repository packages Prometheus rules, Grafana dashboards and alert rules, and Alertmanager configuration as [rendered artifacts](rendered/).

## Generate and verify

Install [Node.js and pnpm](package.json) and [Go](go.mod).

```sh
pnpm install --frozen-lockfile
go tool task generate
pnpm check
```

Edit [the Jsonnet sources](mixins/) and commit the regenerated artifacts with the source changes.
CI compares the checked-in artifacts with a fresh render.
Run `go tool task check` for Go-managed checks only.
Deployment, rule, and replay checks build `promtool` from the Go module tagged `v0.43.0`, which matches the deployed [Prometheus 2.43.0 release](https://github.com/prometheus/prometheus/releases/tag/v2.43.0).
The root Go module also pins [Pint 0.43.1](https://github.com/cloudflare/pint/releases/tag/v0.43.1) for offline linting of the rendered rules.
For the separate Lean proof, follow the [Node Exporter textfile check](.claude/skills/formal-verification/references/node-textfile/README.md#run-the-check).

Run `go tool task dependencies` when you need a local `vendor/` tree for Go and Jsonnet.
The root Jsonnet links use the pins in [the NGINX VTS input manifest](mixins/inputs/nginx-vts.mod).
For Grafana 10.0.x, including 10.0.2, the pinned Grafonnet module provides the `grafonnet-v10.0.0` library.
Rendering still resolves each mixin from its own pinned inputs.

## Investigate an Istio request path

Open **Istio request paths** from **Istio overview** after [configuring Istio](docs/deployment.md#monitor-istio).
Filter by cluster, destination namespace, and protocol.
The **Rank by** [custom variable](https://grafana.com/docs/grafana/latest/visualizations/dashboards/variables/advanced-variables/#multi-property-custom-variables) defaults to **Errors/s** for paths with classified failures.
Choose **Requests/s** to find busy paths even when no requests failed or status codes are missing.
The choice stays in the current tab.
The [table and graph](rendered/istio-dashboards/istio-request-paths.json) show up to 12 paths with the highest positive rates in the five minutes ending at the selected time.
Narrow the filters if **Outside top 12** is positive.
Each arrow points from caller to destination.
Each node sums the selected incoming rate on displayed paths only.
An empty map can mean that no paths qualify or that samples are missing.

Open a destination link in the sortable table or choose **Inspect path** on an arrow.
In Grafana 13.4, tap the triangle at the top left of a source or destination cell to [preview a clipped name](https://grafana.com/docs/grafana/v13.4/visualizations/panels-visualizations/visualizations/table/#tooltip-from-field).
The destination preview contains the same link.
With a keyboard, tab to the table and use the arrow keys to select a destination.
Press **Enter** to pin the preview, **Tab** to focus the link and **Enter** to open it.
The [detail view](rendered/istio-dashboards/istio-request-detail.json) opens separately, keeping the original view in place.
It uses the selected time range, data source and protocols, scoped to the reporting cluster and both namespace and service pairs.

- Only source reports count.
  Paths require a cluster, workload namespaces and canonical service names containing only letters, digits, dots, underscores or hyphens.
  Missing names and `unknown` stay out of the map.
- HTTP and HTTP/2 codes 400–599 and gRPC statuses 1–16 count as failures.
  Error share uses HTTP codes 100–599 and gRPC statuses 0–16 as its denominator.
  Compare classified requests with request rate to spot missing or unsupported codes.
- Mean duration uses matching [Istio duration](https://istio.io/latest/docs/reference/config/metrics/) sum and count rates.
  The detail charts use rolling five-minute windows.
  Missing samples and empty denominators leave gaps.

## Guides

- [Deployment](docs/deployment.md) maps each artifact to its consumer and lists the per-integration setup.
- [Target metrics](docs/targets.md) records the job names, scrape paths, and metrics.
- [Design](docs/design.md) explains adapter decisions, upstream inputs, and validation boundaries.
