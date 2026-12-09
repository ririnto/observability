# Design and validation

[kube-prometheus](https://github.com/prometheus-operator/kube-prometheus) shows how to compose monitoring modules, and [Awesome Prometheus Alerts](https://github.com/samber/awesome-prometheus-alerts) covers exporter reachability separately from application health under its [dual license](https://github.com/samber/awesome-prometheus-alerts/blob/master/LICENSE).
The expressions and annotations here are written for the target contracts in this repository.

## Upstream inputs

[Taskfile.yaml](../Taskfile.yaml) pins every upstream source and Jsonnet library to a Go module version or commit, and `generate:inputs` links each module directory under its Jsonnet import path.
The task tries the public Go module proxy before the source repository, because the proxy has not cached every pinned commit.
Checks run with `GOPROXY=off`, so they only read the cache.
The table records the license files that [licenses/](../licenses/) retains for each input.

| Input | Retained licenses |
| --- | --- |
| [kubernetes-mixin](https://github.com/kubernetes-sigs/kubernetes-mixin/tree/version-1.5.6) | [license](../licenses/kubernetes-mixin-LICENSE), [notice](../licenses/kubernetes-mixin-NOTICE), [Grafonnet](../licenses/grafonnet-LICENSE), [xtd](../licenses/xtd-LICENSE) |
| [Node Exporter mixin](https://github.com/prometheus/node_exporter/tree/v1.13.1/docs/node-mixin) | [license](../licenses/node-exporter-LICENSE), [notice](../licenses/node-exporter-NOTICE) |
| [Grafana Istio mixin](https://github.com/grafana/jsonnet-libs/tree/59b6c850610f7fa8816851c981bc76b92a55cde9/istio-2-mixin) and [Apache HTTP mixin](https://github.com/grafana/jsonnet-libs/tree/59b6c850610f7fa8816851c981bc76b92a55cde9/apache-http-mixin) | [Grafana Jsonnet libraries](../licenses/grafana-jsonnet-libs-LICENSE), [Grafonnet](../licenses/grafonnet-LICENSE), [xtd](../licenses/xtd-LICENSE) |
| [dNation Kubernetes Monitoring](https://github.com/dNationCloud/kubernetes-monitoring/tree/v3.0.0/jsonnet) | [license](../licenses/dnation-kubernetes-monitoring-LICENSE), [notice](../licenses/dnation-kubernetes-monitoring-NOTICE), [Grafonnet](../licenses/grafonnet-LICENSE), [Docsonnet](../licenses/docsonnet-LICENSE), [xtd](../licenses/xtd-LICENSE) |
| [archived Grafonnet library](https://github.com/grafana-cold-storage/grafonnet-lib/tree/a1d61cce1da59c71409b99b5c7568511fec661ea/grafonnet) | [license](../licenses/grafonnet-lib-LICENSE), [rfmoz dashboard source](../licenses/rfmoz-grafana-dashboards-LICENSE) |
| [CoreDNS mixin](https://github.com/povilasv/coredns-mixin/tree/eb356cfbdcb901fa1a3c3d008faa2a5773a917a1) | [license](../licenses/coredns-mixin-LICENSE) |
| Grafana dashboard schemas embedded in [dashboardcheck](../cmd/dashboardcheck/main.go) | [Grafana license](../licenses/grafana-LICENSE) |

The Apache HTTP and CoreDNS dashboards import `github.com/grafana/grafonnet-lib/grafonnet/grafana.libsonnet`, which the current `grafana/grafonnet` library does not provide, so both use the archived Grafonnet library.
The Node Exporter mixin shares the libraries of the Kubernetes mixin, and `generate:inputs` fails when the two dependency manifests differ.

## Rendering boundaries

[Monitoring Mixins](https://monitoring.mixins.dev/) packages dashboards and rules together, so the [render tasks](../Taskfile.yaml) keep each bundle with its import roots instead of sharing a global Grafonnet search path.
Kubernetes and Node Exporter share a bundle because their pinned libraries agree.
Istio, NGINX VTS, and the other exporters use separate bundles, which CI renders concurrently before one formatting pass and an exact comparison.
Generation formats the complete artifact tree before publishing it, rejects overlapping bundle outputs, and removes obsolete files from the default generated directory.

## Adapters

Each adapter in `mixins/` applies its upstream source to this repository's contracts.
The deviations below exist for the stated reasons.

### HTTP responses

The [HTTP adapter](../mixins/http-status.libsonnet) normalizes valid completed responses into five classes after applying `increase` to each original counter, preserving reset handling.
It retains the observer and routing scope but drops per-URL, raw status and method labels before storing the rolling counts.
Each ratio uses volume from the same scope and five-minute window, with a minimum volume and pending period to avoid paging on one bad request.
The [HAProxy exporter](https://github.com/haproxy/haproxy/tree/master/addons/promex) labels classes as `4xx`, while [Envoy](https://github.com/envoyproxy/envoy/blob/main/source/common/config/well_known_names.cc) extracts the digit into `envoy_response_code_class`.
The Apache access-log adapter counts only completed responses and exports no paths or client identities.

### Platform health

The [platform rules](../mixins/platform-alerts.libsonnet) select reload, evaluation and delivery signals from the [Prometheus](https://github.com/prometheus/prometheus/tree/main/documentation/prometheus-mixin) and [Alertmanager](https://github.com/prometheus/alertmanager/tree/main/doc/alertmanager-mixin) monitoring guidance rather than assuming an HA topology.
The [Prometheus notifier](https://github.com/prometheus/prometheus/blob/v3.16.0/notifier/sendloop.go) counts successful and failed sends separately, so the delivery failure ratio divides failures by their sum for each destination.
Alertmanager already counts all attempts and its failure reasons are combined before comparison.
The application rules use [Envoy cluster counters](https://www.envoyproxy.io/docs/envoy/latest/configuration/upstream/cluster_manager/cluster_stats), [Node.js default metrics](https://github.com/siimon/prom-client#default-metrics), [JMX Exporter](https://prometheus.github.io/jmx_exporter/) and [Spring HTTP server metrics](https://docs.spring.io/spring-boot/reference/actuator/metrics.html#actuator.metrics.supported.spring-mvc).
The Kubernetes, Istio and Node Exporter additions complement rather than replace their upstream adapters.

### Kubernetes

- The dashboard adapter sets the default Prometheus data source and drops the legacy `index` field from threshold steps, which the embedded Classic schema no longer accepts.
- The recording-rule adapter sets a one-minute `interval` on every group, so the recording rules keep their cadence without a global evaluation interval.
- The recording-rule adapter joins the four hourly API server request expressions with `or`, because each covers a disjoint HTTP status class and one output metric passes Prometheus duplicate-rule linting.
- The static-target dashboard and bespoke alerts describe scrape jobs, exporter states, and Vector pipeline metrics that the Kubernetes mixin does not define.

### Node Exporter

- The adapter uses this repository's `node-exporter` job name and evaluates alerts and recording rules once per minute.
- The network error annotations report percentages, because the upstream queries return ratios.
- [NodeTextFileCollectorScrapeError](../.claude/skills/formal-verification/references/node-textfile/README.md#source-mapping) scopes the upstream textfile signal to reachable exporters with a five-minute pending period.

### Istio

- Zero-width Grafonnet row headers become 24 columns, because the Classic dashboard schema requires a nonzero width.
- The overview places file descriptor and heap panels beside the CPU and memory panels to avoid the upstream overlap with the alert list.
- The HTTP error expression counts 4xx and 5xx responses, and the gRPC expression counts nonzero numeric status codes.
- `IstioListenerConfigConflictsCritical` sums the inbound and outbound listener conflict gauges, so either gauge can trigger it alone and both count when present.
- The adapter evaluates the seven upstream alerts once per minute.

### NGINX VTS

- The enhanced dashboard renders the upstream panels with Loki disabled.
  Its Kubernetes resource queries match pods reporting VTS connections for the selected job before aggregation, so **All** does not include unrelated workloads.
- The success rate divides response classes `1xx` through `3xx` by all five classes, excludes the duplicate `host="*"` aggregate, and requires a positive request rate.
- The adapter substitutes zero for a missing success series, because the upstream fallback for zero success can hide all-error traffic.
- When one job or cluster disappears while others still return results, Prometheus resolves its alert at the next evaluation, while Grafana can keep it until it evicts the series.

### Apache HTTP Server

- The dashboard adapter omits obsolete fields, uses Classic data source references for the query variables, and orders rows by their upstream vertical positions.
- The three new alerts are scoped to `apache-exporter`.
- The worker alert keeps the job and cluster labels and requires a positive scoreboard total.
- The response-time alert requires a positive request increase before dividing.
- The Loki option stays disabled, because the static exporter lacks the log-derived HTTP status histograms.
- The existing `ApacheStatusScrapeFailed` pair covers the mixin's `ApacheDown` condition.

### CoreDNS

- The adapter sets the `coredns` job, keeps `instance` for the dashboard, and derives cache misses from requests and hits.
- The adapter drops upstream runbook URLs, because the pinned mixin contains none.
- The static-target rules cover failed scrapes, because the upstream `CoreDNSDown` is omitted and leaves service discovery coverage to the operator.

## Alert evaluation

Grafana evaluates each Prometheus expression as an instant query and triggers for every returned sample, including zero-valued ones such as `NodeClockNotSynchronising` and `IstioMetricsDown`.
Prometheus applies the same comparison in PromQL, and the Vector rule keeps its Grafana query with the `0 < $A` Math condition.
Grafana treats an empty result as normal and can emit a separate `DatasourceError` alert when the query fails.
A series that disappears can keep its previous Grafana state until eviction, as described in [Grafana's missing-series behavior](https://grafana.com/docs/grafana/latest/alerting/fundamentals/alert-rule-evaluation/stale-alert-instances/).
The [alert parity checker](../cmd/alertparity/main.go) guards the rendered query, timing, routing labels, and operator annotations, including runbook URLs and engine-specific sample value templates.
[Awesome SRE](https://github.com/dastergon/awesome-sre#monitoring--observability--alerting) points to symptom-oriented alerting, and the [Prometheus Operator runbooks](https://runbooks.prometheus-operator.dev/) illustrate why losing the response instructions during conversion matters.
Grafana requires a [positive relative time range](https://github.com/grafana/grafana/blob/main/pkg/services/ngalert/models/alert_query.go) on data source queries but not on math expressions.
Grafana includes variant labels in titles when several rules share a Prometheus name, so the `prometheus_alertname` label keeps the original name for routing and parity checks.

## Visualization

The static-target dashboard uses thin, unfilled lines with native Grafana theme text, one quantity and one axis per chart, and a table of current values beside each trend.
The HTTP and Stream series use a fixed blue and orange from the Okabe-Ito palette, and [the repository contracts](../tests/repository/contracts.test.ts) keep both colors at a contrast ratio of 3:1 or more against the light and dark Grafana backgrounds.

## Deployment decisions

[Awesome Prometheus](https://github.com/roaldnefs/awesome-prometheus#alertmanager) points to Monitoring Mixins and exporter alert examples.
We reuse their separation of scrape reachability from application health rather than importing more generic thresholds.
The [bundle configuration](../mixins/deployment.jsonnet) uses [Prometheus file discovery](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#file_sd_config) so operators supply addresses without editing rule selectors.
[Grafana provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/#use-environment-variables) lets the query endpoint vary by deployment while preserving the UID used by dashboards and alerts.
The [Grafana file provider](https://grafana.com/docs/grafana/latest/administration/provisioning/#dashboards) uses the existing Classic dashboard directories and does not require import-time mappings.
[kube-prometheus](https://github.com/prometheus-operator/kube-prometheus/blob/main/manifests/alertmanager-secret.yaml) groups notifications by deployment context.
Here the shared context is the cluster rather than the Kubernetes namespace.

## Configuration contracts

- Prometheus [rule tests](https://github.com/prometheus/prometheus/blob/main/docs/configuration/unit_testing_rules.md) and [promtool](https://github.com/prometheus/prometheus/blob/main/docs/command-line/promtool.md) define the native rule checks.
- [Alertmanager configuration](https://github.com/prometheus/alertmanager/blob/main/docs/configuration.md) defines receiver and grouping behavior.
- Grafana's [V2 dashboard specification](https://github.com/grafana/grafana/blob/main/apps/dashboard/kinds/v2/dashboard_spec.cue) defines the resource's panel, query, and layout shape, and [dashboardcheck](../cmd/dashboardcheck/main.go) validates against the V2 and Classic schemas embedded under `cmd/dashboardcheck/schema/`.
- Grafana's [alert provisioning implementation](https://github.com/grafana/grafana/blob/main/pkg/services/provisioning/alerting/rules_types.go) defines rule group, query, and no-data fields.
- Grafana publishes authoring guidance for [PromQL](https://github.com/grafana/skills/tree/main/skills/grafana-core/promql), [Alerting and IRM](https://github.com/grafana/skills/tree/main/skills/grafana-core/alerting-irm), and [Dashboarding](https://github.com/grafana/skills/tree/main/skills/grafana-core/dashboarding).
