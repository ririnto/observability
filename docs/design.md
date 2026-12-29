# Design and checks

## Upstream inputs

The root [go.mod](../go.mod) pins the Jsonnet modules, and [go.sum](../go.sum) records their checksums.
[Taskfile.yaml](../Taskfile.yaml) links the module directories selected by Go into the common `JSONNET_PATH`.
Apache HTTP and CoreDNS use the archived Grafonnet library.
The other mixins use the shared Grafonnet 10.0.0 library.

Use the upstream tag when one exists.
Use `go mod download -json module@version` to resolve the canonical Go version, then update the root requirement with `go mod edit -require=module@version`.
Run `go tool task generate` and review the root module files and rendered changes.
Keep the resource-only requirements in `go.mod` when updating Go dependencies.

| Input | Retained licenses |
| --- | --- |
| Kubernetes mixin | [license](../licenses/kubernetes-mixin-LICENSE), [notice](../licenses/kubernetes-mixin-NOTICE), [Grafonnet](../licenses/grafonnet-LICENSE), [xtd](../licenses/xtd-LICENSE) |
| Node Exporter mixin | [license](../licenses/node-exporter-LICENSE), [notice](../licenses/node-exporter-NOTICE) |
| Grafana Istio and Apache HTTP mixins | [Grafana Jsonnet libraries](../licenses/grafana-jsonnet-libs-LICENSE), [Grafonnet](../licenses/grafonnet-LICENSE), [xtd](../licenses/xtd-LICENSE) |
| dNation Kubernetes Monitoring | [license](../licenses/dnation-kubernetes-monitoring-LICENSE), [notice](../licenses/dnation-kubernetes-monitoring-NOTICE), [Grafonnet](../licenses/grafonnet-LICENSE), [Docsonnet](../licenses/docsonnet-LICENSE), [xtd](../licenses/xtd-LICENSE) |
| Archived Grafonnet | [license](../licenses/grafonnet-lib-LICENSE), [rfmoz dashboard source](../licenses/rfmoz-grafana-dashboards-LICENSE) |
| CoreDNS mixin | [license](../licenses/coredns-mixin-LICENSE) |
| Embedded Grafana schemas | [Grafana license](../licenses/grafana-LICENSE) |

## Adapters

Keep scrape reachability separate from application health so operators can distinguish lost visibility from an observed application failure.

### HTTP responses

The [HTTP adapter](../mixins/http-status.libsonnet) applies `increase` before combining counters so it sees individual resets.
Ratios compare volume from the same observer and routing scope.
Spring's HTTP alert and response dashboard preserve the `application_group` and `application_name` common metric tags when present.
A volume floor avoids paging on one bad request.
[HAProxy](https://github.com/haproxy/haproxy/tree/master/addons/promex) labels response classes as `4xx`.
[Envoy](https://github.com/envoyproxy/envoy/blob/main/source/common/config/well_known_names.cc) uses the digit.
The [Apache log adapter](../examples/vector/apache-http-status.yaml) deliberately excludes paths and client identities.

### Platform health

The [platform rules](../mixins/platform-alerts.libsonnet) follow the [Prometheus](https://github.com/prometheus/prometheus/tree/main/documentation/prometheus-mixin) and [Alertmanager](https://github.com/prometheus/alertmanager/tree/main/doc/alertmanager-mixin) guidance without assuming an HA topology.
The [Prometheus 2.43.0 notifier](https://github.com/prometheus/prometheus/blob/v2.43.0/notifier/notifier.go#L527-L538) records an error per failed HTTP request and one latency observation per attempt.
The delivery rule compares these rates for each Alertmanager endpoint, so batching several alerts in a request cannot dilute the failure ratio.
Alertmanager counts all attempts.

### Kubernetes

- The [adapter](../mixins/kubernetes.libsonnet) omits threshold step `index` because Classic Grafana no longer accepts it.
- Recording rules need their own cadence even when the deployment has no global evaluation interval.
- The four hourly API server request expressions cover disjoint status classes, so a union produces one recording rule without triggering duplicate-rule linting.

### Node Exporter

The [adapter](../mixins/node-exporter.libsonnet) converts ratio annotations to percentages for operators.
The [textfile model](../.claude/skills/formal-verification/references/node-textfile/README.md) explains why a scrape outage must not page for a collector error.

### Istio

The [dashboard adapter](../mixins/istio.libsonnet) widens row headers for the Classic schema and moves the overview resource panels to avoid the upstream overlap with the alert list.

### NGINX VTS

The [NGINX adapter](../mixins/nginx-vts.libsonnet) prefers VTS for each process identified by cluster, namespace and NGINX address including its port.
The VTS global request and connection counters come from the same NGINX counters as the official exporter's `stub_status` metrics.
The enhanced dashboard filters resource data by the selected NGINX pods before aggregation.
The success rate excludes the duplicate `host="*"` aggregate and distinguishes all-error traffic from no traffic.
The virtual-host alert sums classified traffic across processes on a machine before calculating the error ratio.
The upstream alert retains the process, upstream and backend so operators can identify the affected peer.
VTS status-class and upstream metrics remain optional for installations using the official exporter.

### Apache HTTP Server

The [dashboard adapter](../mixins/apache-http.libsonnet) leaves Loki off because a static exporter has no log-derived HTTP status histograms.
The existing `ApacheStatusScrapeFailed` pair already covers the upstream `ApacheDown` condition.

### CoreDNS

The [CoreDNS adapter](../mixins/coredns.libsonnet) leaves scrape reachability to the static-target rules and service discovery coverage to the operator.

## Alert evaluation

Grafana must trigger for every sample returned by the instant query, including a zero-valued sample.
An empty result is normal, but a failed query can emit a separate `DatasourceError` alert.
Prometheus resolves a disappeared series at the next evaluation, while Grafana can retain its state until [series eviction](https://grafana.com/docs/grafana/latest/alerting/fundamentals/alert-rule-evaluation/stale-alert-instances/).
[Alert parity](../cmd/alertparity/main.go) checks the rendered contract, including operator response instructions.
The [Grafana adapter](../mixins/grafana-alerts.libsonnet) keeps the alert name's casing and appends title-cased label values for rule UIDs.
Duration qualifiers retain their units, as in `KubeAPIErrorBudgetBurn1hCritical5m`.
It omits the evaluator label and treats `warning` as the default severity.
Use a UID override to retain an existing identity, or a shorter stem when the name and qualifiers exceed Grafana's UID limit.
Alert parity rejects invalid and duplicate rule UIDs in an organization.

## Visualization

The static-target dashboard puts current values beside trends.
It uses an Okabe-Ito palette so the two HTTP and Stream series remain distinguishable in light and dark themes.

## Routing

Notification grouping uses the cluster rather than the Kubernetes namespace as the deployment context.

## Configuration contracts

- [Prometheus rule fixtures](https://github.com/prometheus/prometheus/blob/main/docs/configuration/unit_testing_rules.md) and [Alertmanager configuration](https://github.com/prometheus/alertmanager/blob/main/docs/configuration.md) define the native checks.
- [Grafana dashboard check](../cmd/dashboardcheck/main.go) uses the [Grafana 10.0.2 Classic schema](https://github.com/grafana/grafana/blob/v10.0.2/kinds/dashboard/dashboard_kind.cue).
- [Grafana 10.0.2 alert provisioning](https://github.com/grafana/grafana/blob/v10.0.2/pkg/services/provisioning/alerting/rules_types.go) defines rule groups, queries, and no-data fields.
