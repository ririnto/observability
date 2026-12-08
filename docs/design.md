# Design and validation

## Mixins

The Jsonnet mixin keeps metric queries, dashboard layout, and rule ownership in source files.
It emits plain configuration for Prometheus, Grafana, and Alertmanager.

- [Monitoring Mixins](https://monitoring.mixins.dev/) defines the Jsonnet bundle pattern for dashboards and rules.
- [kube-prometheus](https://github.com/prometheus-operator/kube-prometheus) demonstrates composing monitoring modules and rendering deployable configuration.
  This repository renders standalone files for the target binaries.
- [Awesome Prometheus Alerts](https://github.com/samber/awesome-prometheus-alerts) demonstrates covering exporter reachability and application health independently.
  The expressions and annotations here are written for the target contracts in this repository.
  The reference collection documents its [dual license](https://github.com/samber/awesome-prometheus-alerts/blob/master/LICENSE).
- The [upstream Node Exporter mixin](https://github.com/prometheus/node_exporter/blob/v1.13.1/docs/node-mixin/alerts/alerts.libsonnet) supplies the textfile error signal.
  This repository scopes it to the `node-exporter` job, checks that Prometheus reached the exporter, and waits five minutes before firing.

## Prepared inputs

Generation and checks use prepared files rather than downloading build inputs.
The Taskfile supplies local defaults under `node_modules/.cache/observability/`.

- `JSONNET_UPSTREAM_CACHE_DIR` points to the `upstream/` directory.
  Store each pinned mixin archive under its source path from the Taskfile.
  Name each archive with its SHA-256 checksum followed by `.tar.gz`.
- `JSONNET_PATH` defaults to `grafonnet/vendor/` and must include the prepared Grafonnet import.
- The local `jsonnet/` directory holds vendor archives named for their dependency manifests and lockfiles.
  Set `JSONNET_VENDOR_CACHE`, `ISTIO_JSONNET_VENDOR_CACHE`, or `NGINX_VTS_JSONNET_VENDOR_CACHE` to use prepared vendor directories instead.
- `GRAFANA_SCHEMA_DIR` points to `grafana/v13.3.1/`.
  Preserve the upstream paths for `apps/dashboard/kinds/v2/dashboard_spec.cue` and `kinds/dashboard/dashboard_kind.cue`.

GitHub Actions restores the prepared `upstream/` and `grafana/` directories from `OBSERVABILITY_INPUTS_CACHE_KEY`.
The default key is `observability-inputs-Linux-v1`.
Provision that cache before running CI.
The workflow also restores the existing vendor caches and rejects missing inputs.
Go tool preparation precedes the timed checks.

## Kubernetes inputs

Generation uses the prepared archive for [kubernetes-mixin `version-1.5.6`](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/version-1.5.6).
The prepared vendor packages match the release lockfile.
Go-managed Jsonnet renders the dashboards and rules.
The repository retains the [mixin license](../licenses/kubernetes-mixin-LICENSE), [mixin notices](../licenses/kubernetes-mixin-NOTICE), [Grafonnet license](../licenses/grafonnet-LICENSE), and [xtd license](../licenses/xtd-LICENSE).

The dashboard adapter sets the default Prometheus data source and drops the legacy `index` field from threshold steps.
The recording-rule adapter joins the four hourly API server request expressions with `or`.
Each expression covers a disjoint HTTP status class and retains `cluster`, `code`, and `verb`.
One rule writes the output metric, which passes Prometheus duplicate-rule linting.

The Kubernetes dashboards and alert definitions come from the mixin.
The existing static-target dashboard and bespoke alerts describe scrape jobs, exporter states, and Vector pipeline metrics specific to the static targets.
The Kubernetes mixin has no definitions for those signals.

## Node Exporter inputs

Generation uses the prepared archive for the [Node Exporter v1.13.1 mixin](https://github.com/prometheus/node_exporter/tree/v1.13.1/docs/node-mixin).
The Node Exporter release has no Jsonnet lockfile.
Generation requires its dependency manifest to match the Kubernetes manifest and uses the Kubernetes lockfile for both.
CI restores the prepared vendor packages.
The generator does not install missing packages.
The repository retains the [Node Exporter license](../licenses/node-exporter-LICENSE) and [notice](../licenses/node-exporter-NOTICE).

The adapter uses the repository's `node-exporter` job name and evaluates alerts once per minute.
The existing `NodeTextFileCollectorScrapeError` pair covers the upstream textfile signal with a five-minute pending period and a scrape-reachability check.
The network error annotations report percentages because the upstream queries return ratios.
Promtool tests exercise both severity variants where present, pending and recovery behavior, and a recording rule used by the USE Method dashboards.

## Istio inputs

Generation pins the [Grafana Istio mixin](https://github.com/grafana/jsonnet-libs/tree/59b6c850610f7fa8816851c981bc76b92a55cde9/istio-2-mixin) by commit.
The same archive supplies its Common and Logs Jsonnet libraries.
The prepared Istio vendor packages follow the [Istio dependency lockfile](../mixins/istio-dependencies/jsonnetfile.lock.json) for the Grafonnet versions required by those libraries and the mixin.
CI restores that vendor directory separately.
The repository retains the [Grafana Jsonnet libraries license](../licenses/grafana-jsonnet-libs-LICENSE), [Grafonnet license](../licenses/grafonnet-LICENSE), and [xtd license](../licenses/xtd-LICENSE).

The Classic dashboard schema requires a nonzero width.
The adapter sets zero-width Grafonnet row headers to 24 columns so they span the dashboard.
The adapter applies the upstream `integrations/istio` job selector and evaluates the seven upstream alerts once per minute.
The HTTP error expression counts 4xx and 5xx responses.
The gRPC expression counts nonzero numeric status codes.
`IstioListenerConfigConflictsCritical` sums the current values of the available inbound and outbound listener conflict gauges by `job`, `cluster`, and `pod`.
Either gauge can contribute on its own, and the sum includes both when both are present.
The alert fires when the sum stays above zero for one minute.
Promtool tests cover firing, pending, and recovery for each alert.

## NGINX VTS inputs

Generation uses the prepared archive for the [dNation Kubernetes Monitoring v3.0.0 source](https://github.com/dNationCloud/kubernetes-monitoring/tree/v3.0.0/jsonnet).
It renders the two dashboards for `nginx_vts_*` metrics using their own [Jsonnet dependency lockfile](../mixins/nginx-vts-dependencies/jsonnetfile.lock.json) and CI vendor cache.
The separate render keeps each mixin on its locked Jsonnet dependency versions.
The enhanced dashboard renders the upstream metrics panels with Loki disabled.
The repository retains the [dNation license](../licenses/dnation-kubernetes-monitoring-LICENSE), [dNation notice](../licenses/dnation-kubernetes-monitoring-NOTICE), [Grafonnet license](../licenses/grafonnet-LICENSE), [Docsonnet license](../licenses/docsonnet-LICENSE), and [xtd license](../licenses/xtd-LICENSE).

The adapter uses the upstream warning and critical thresholds, five-minute pending period, and grouping by job and cluster.
It calculates the five-minute success percentage from response classes `1xx` through `3xx` divided by all five response classes.
It excludes the duplicate `host="*"` aggregate and requires a positive request rate.
The upstream fallback for zero success can mask all-error traffic.
The adapter substitutes zero for a missing success series when traffic exists, so both evaluators can fire at 0% success.
When one job or cluster disappears while others still return results, Prometheus resolves its alert at the next successful evaluation.
Grafana can retain that alert until it evicts the missing series, as described below.

## Apache HTTP Server inputs

Generation uses the [Grafana Apache HTTP mixin](https://github.com/grafana/jsonnet-libs/tree/59b6c850610f7fa8816851c981bc76b92a55cde9/apache-http-mixin) from the same pinned archive as Istio.
The Apache HTTP and CoreDNS dashboards import `github.com/grafana/grafonnet-lib/grafonnet/grafana.libsonnet` from the [archived Grafonnet library](https://github.com/grafana-cold-storage/grafonnet-lib).
The current `grafana/grafonnet` library does not provide that import path.
Both dashboards use the prepared Grafonnet vendor files at [commit `a1d61cc`](https://github.com/grafana-cold-storage/grafonnet-lib/tree/a1d61cce1da59c71409b99b5c7568511fec661ea/grafonnet).
The `generate` task looks for `github.com/` in `node_modules/.cache/observability/grafonnet/vendor/` unless you set `JSONNET_PATH`.
CI restores the existing vendor cache and fails if that cache is missing.
Generation does not fetch Grafonnet or fall back to a different revision.
The repository retains the [Grafana Jsonnet libraries license](../licenses/grafana-jsonnet-libs-LICENSE), [Grafonnet library license](../licenses/grafonnet-lib-LICENSE), and [license for the rfmoz dashboard source](../licenses/rfmoz-grafana-dashboards-LICENSE) credited by the mixin.

The dashboard adapter omits obsolete fields and uses Classic data source references for the query variables.
It orders rows by their upstream vertical positions and uses each row's tallest panel to place the next row.

The adapter scopes the three new alerts to `apache-exporter` and retains the upstream pending periods, severities, and thresholds.
Generation checks each upstream expression against the version paired with its scoped expression and fails if they differ.
The existing `ApacheStatusScrapeFailed` pair covers the mixin's `ApacheDown` condition.
The worker alert keeps job and cluster labels and requires a positive scoreboard total.
The response-time alert requires a positive request increase before dividing.
The upstream Loki option stays disabled because the static exporter lacks the log-derived HTTP status histograms.
The mixin has no recording rules.

## CoreDNS inputs

Generation pins the [CoreDNS mixin](https://github.com/povilasv/coredns-mixin/tree/eb356cfbdcb901fa1a3c3d008faa2a5773a917a1) by commit and retains its [license](../licenses/coredns-mixin-LICENSE).
The dashboard uses the [shared Grafonnet dependency](#apache-http-server-inputs).
The adapter sets the `coredns` job and uses `instance` in the dashboard.
It preserves the upstream layout in Classic stat and time-series panels and derives cache misses from requests and hits.
The forwarding panels and alerts select the `forward` proxy metrics from [CoreDNS 1.15.0](targets.md#coredns-metrics).

The generated alerts retain the upstream thresholds, severities, and pending periods.
The warning and critical SERVFAIL variants can both fire above 3%.
The static-target rules cover failed scrapes for configured targets.
The upstream `CoreDNSDown` omission leaves service discovery coverage to the operator.
The adapter drops upstream runbook URLs because the pinned mixin contains no runbook.
The mixin supplies no recording rules.

## Alert evaluation

Grafana evaluates the Prometheus alert expression as an instant query and triggers for each returned sample, including a zero-valued sample.
`NodeClockNotSynchronising` returns zero when the clock is unsynchronised.
`IstioMetricsDown` likewise returns zero for a failed scrape.
The Vector rule uses its existing Grafana query with the `0 < $A` Math condition.
Prometheus applies the same comparison in PromQL.
The Grafana adapter rewrites the Prometheus annotation variable `$value` to `$values.A.Value`.
It keeps `$labels` references, rule labels such as `severity`, pending durations, and group intervals.

Grafana includes variant labels in titles when several rules share a Prometheus name.
The `prometheus_alertname` label keeps the original name for routing and parity checks.
Grafana treats an empty query result as normal and can emit a separate `DatasourceError` when the query fails.
A single missing series can keep its previous Grafana state until eviction.
See [Grafana's missing-series behavior](https://grafana.com/docs/grafana/latest/alerting/fundamentals/alert-rule-evaluation/stale-alert-instances/).

## Configuration contracts

- [Prometheus rule tests](https://github.com/prometheus/prometheus/blob/main/docs/configuration/unit_testing_rules.md) and [promtool commands](https://github.com/prometheus/prometheus/blob/main/docs/command-line/promtool.md) define the native rule checks.
- [Alertmanager configuration](https://github.com/prometheus/alertmanager/blob/main/docs/configuration.md) defines receiver and grouping behavior.
- Grafana's [V2 dashboard specification](https://github.com/grafana/grafana/blob/main/apps/dashboard/kinds/v2/dashboard_spec.cue) defines the resource's panel, query, and layout shape.
  The checker uses Grafana `v13.3.1` for the V2 and [Classic](https://github.com/grafana/grafana/blob/v13.3.1/kinds/dashboard/dashboard_kind.cue) specifications.
  The Classic check requires a populated UID, title, and panel list.
- Grafana's [alert provisioning implementation](https://github.com/grafana/grafana/blob/main/pkg/services/provisioning/alerting/rules_types.go) defines rule group, query, and no-data fields.
- Grafana Core provides guidance for three parts of the configuration.
  - [PromQL](https://github.com/grafana/skills/tree/main/skills/grafana-core/promql) covers query windows.
  - [Alerting and IRM](https://github.com/grafana/skills/tree/main/skills/grafana-core/alerting-irm) covers annotations.
  - [Dashboarding](https://github.com/grafana/skills/tree/main/skills/grafana-core/dashboarding) covers panel form and import verification.

## Visualization

A stat tile shows the current number of configured scrape targets reporting a failure.
A table identifies the target and an adjacent table gives each trend's current values.
Time-series panels use thin, unfilled lines, hover values, and native Grafana theme text.
The two-series panel lists HTTP before Stream, with a fixed blue and orange palette and a visible legend.
Each chart uses one quantity and one axis.
The two Node Exporter trends each use one blue series and a table of current values.

The blue and orange strokes have a minimum simulated CIEDE2000 distance of 49.99 at full severity across protan, deutan, and tritan simulations.
The adjacent table lists both protocols and their current counts.
The two line colors have at least 3.33:1 contrast against the tested white and dark-gray backgrounds.
The plot has no filled areas or bar ends.

The local Grafana import was queried through Prometheus using synthetic HTTP and stream health samples.
Grafana rendered the legend and returned one failed HTTP probe and zero failed stream probes in the table.
