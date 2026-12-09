# Observability configuration

This repository renders Prometheus rules, Grafana dashboards and alert rules, and Alertmanager configuration from the Jsonnet mixins in `mixins/`.
The targets come from the [static-builds metadata](https://github.com/ririnto/static-builds/blob/main/metadata.json), and the mixins add Kubernetes, Node Exporter, Istio, NGINX VTS, Apache HTTP Server, and CoreDNS.
The [target metrics reference](docs/targets.md) lists every scrape job, path, and metric.
[Design and validation](docs/design.md) explains the upstream inputs, the adapter decisions, and how the checks cover them.

## Generate and verify

```sh
pnpm install --frozen-lockfile
pnpm check
pnpm generate
```

`pnpm check` runs every check without changing the repository.
`pnpm generate` rewrites `rendered/` from `mixins/` and fills the Go module cache and the Jsonnet inputs under `node_modules/.cache/`.
Commit the regenerated `rendered/` with the mixin change.
CI rejects a `rendered/` that differs from a fresh generation.

## Load the configuration

1. Scrape the jobs in the [target reference](docs/targets.md) under the job names shown there, because the generated PromQL selects data by job name.
2. Add the Prometheus rule files from the table to `rule_files`, and use a global evaluation interval of one minute.
3. Load `rendered/alertmanager.yaml` into Alertmanager to verify grouping.
   The example has one receiver that discards notifications, so configure a real receiver before relying on it.
4. Create a Grafana Prometheus data source with UID `prometheus`.
   Every Grafana alert query and dashboard variable uses that UID.
5. Import the dashboards from the table.
   Import `rendered/static-targets.json` as a V2 Dashboard resource and the mixin dashboards as Classic dashboards.
6. Provision the Grafana alert files from the table into their folders.
   The rules start paused, so unpause the ones you want Grafana to evaluate.
7. To evaluate Vector, add `rendered/vector-rules.yaml` to `rule_files`, or unpause `Vector component errors` in `rendered/grafana-alerts.yaml`.

| Component | Prometheus rules | Recording rules | Dashboards | Grafana alert rules |
| --- | --- | --- | --- | --- |
| Static targets and Vector | [`prometheus-rules.yaml`](rendered/prometheus-rules.yaml) and [`vector-rules.yaml`](rendered/vector-rules.yaml) | None | [`static-targets.json`](rendered/static-targets.json) | [`grafana-alerts.yaml`](rendered/grafana-alerts.yaml) in `Static targets` |
| Kubernetes | [`kubernetes-alert-rules.yaml`](rendered/kubernetes-alert-rules.yaml) | [`kubernetes-recording-rules.yaml`](rendered/kubernetes-recording-rules.yaml) | [`kubernetes-dashboards/`](rendered/kubernetes-dashboards/) | [`kubernetes-grafana-alerts.yaml`](rendered/kubernetes-grafana-alerts.yaml) in `Kubernetes` |
| Node Exporter | [`node-exporter-alert-rules.yaml`](rendered/node-exporter-alert-rules.yaml) | [`node-exporter-recording-rules.yaml`](rendered/node-exporter-recording-rules.yaml) | [`node-exporter-dashboards/`](rendered/node-exporter-dashboards/) | [`node-exporter-grafana-alerts.yaml`](rendered/node-exporter-grafana-alerts.yaml) in `Node Exporter` |
| Istio | [`istio-alert-rules.yaml`](rendered/istio-alert-rules.yaml) | None | [`istio-dashboards/`](rendered/istio-dashboards/) | [`istio-grafana-alerts.yaml`](rendered/istio-grafana-alerts.yaml) in `Istio` |
| NGINX VTS | [`nginx-vts-alert-rules.yaml`](rendered/nginx-vts-alert-rules.yaml) | None | [`nginx-vts-dashboards/`](rendered/nginx-vts-dashboards/) | [`nginx-vts-grafana-alerts.yaml`](rendered/nginx-vts-grafana-alerts.yaml) in `NGINX VTS` |
| Apache HTTP Server | [`apache-http-alert-rules.yaml`](rendered/apache-http-alert-rules.yaml) | None | [`apache-http-dashboards/`](rendered/apache-http-dashboards/) | [`apache-http-grafana-alerts.yaml`](rendered/apache-http-grafana-alerts.yaml) in `Apache HTTP Server` |
| CoreDNS | [`coredns-alert-rules.yaml`](rendered/coredns-alert-rules.yaml) | None | [`coredns-dashboards/`](rendered/coredns-dashboards/) | [`coredns-grafana-alerts.yaml`](rendered/coredns-grafana-alerts.yaml) in `CoreDNS` |

The scrape-failure alerts only see targets that service discovery already knows.
A target that leaves service discovery stops feeding its series, so manage scrape coverage separately.
A missing time series leaves a dashboard panel empty instead of showing zero.

### Choose which engine delivers alerts

Prometheus rules carry `owner="prometheus"` and Grafana rules carry `owner="grafana"`, and Grafana rules keep the Prometheus name in `prometheus_alertname`.
Enable one evaluator per alert, or configure the receivers so that only one engine notifies for it.
Route by `severity`, by alert name, and by the `owner` label.
Grafana can raise `DatasourceError` alerts on its own, so route those separately when you enable them.
See [alert evaluation](docs/design.md#alert-evaluation) for the Grafana behaviors that differ from Prometheus.

## Monitor Kubernetes

1. Scrape the job names that the [mixin configuration](https://github.com/kubernetes-sigs/kubernetes-mixin/blob/version-1.5.6/config.libsonnet) expects, plus `kubernetes-windows-exporter` for the Windows dashboards.
   Scrape the API server every 15 seconds and the other jobs at least once a minute.
2. Set one `cluster` label per cluster on every Kubernetes job, for example with [target relabeling](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#relabel_config), whenever one data source holds several clusters.
   Use the same non-empty value for all jobs in that cluster.
   The dashboards list clusters from `up{job="kube-state-metrics"}`, and the recording rules and alerts join and filter series by `cluster`, so a missing or inconsistent label hides panels or mixes data.
3. Select the Prometheus data source that evaluates the recording rules when you import the dashboards.

## Monitor Node Exporter

1. Scrape `/metrics` as `node-exporter` every 30 seconds or less.
2. Enable the collectors that the alerts and dashboards read, and set `--collector.systemd` and `--collector.systemd.enable-restarts-metrics` for the systemd rules.
   The RAID, bonding, conntrack, and clock alerts need the matching Linux metrics.
3. Set `--collector.textfile.directory` on exporters that collect textfiles.
   The static-target rules cover exporter reachability and textfile errors.

The [NodeTextfile statechart](.claude/skills/formal-verification/references/node-textfile/statechart.svg) shows how the textfile alert moves between inactive, pending, and firing.

![NodeTextfile statechart](.claude/skills/formal-verification/references/node-textfile/statechart.svg)

## Monitor Istio

1. Scrape Istiod's `/metrics` monitoring port and the proxies' `/stats/prometheus`, including gateways, at least once a minute, following [Istio's Prometheus integration](https://istio.io/latest/docs/ops/integrations/prometheus/).
2. Label both scrape sets `job="integrations/istio"` and attach `cluster` and `pod`.
   Control-plane alerts match pod names that start with `istiod`, and request alerts use the canonical service labels.
3. For the optional **Istio logs** dashboard, select a Loki data source with the Envoy access log labels that the [upstream mixin](https://github.com/grafana/jsonnet-libs/tree/59b6c850610f7fa8816851c981bc76b92a55cde9/istio-2-mixin#istio-logs) expects.

## Monitor NGINX VTS

1. Enable the [NGINX VTS module](https://github.com/vozlt/nginx-module-vts) and scrape its Prometheus display endpoint at least once a minute.
   Use `/status/format/prometheus` when the display location is `/status`.
   The rules read `nginx_vts_server_requests_total` with its native `host` and `code` labels.
2. Attach `cluster` to the VTS targets so the dashboards can separate clusters.
3. Select named hosts, or **All** to count each request once across all named hosts.
   For **Nginx VTS Enhanced**, attach `namespace` and `pod` to the targets and load the Kubernetes recording rules, because its resource panels also read kubelet cAdvisor and kube-state-metrics.

## Monitor Apache HTTP Server

1. Enable `mod_status` at `/server-status` with `ExtendedStatus On`, restrict it to the exporter, and point the exporter's `--scrape-uri` at `/server-status?auto`.
2. Scrape the exporter's `/metrics` as `apache-exporter` every 15 seconds or less.
   Attach `cluster` to the targets, because the worker alert separates identical instance labels from different clusters by it.
3. Select the `apache-exporter` job and an instance when you import the dashboard.

## Monitor CoreDNS

1. Enable the `prometheus` plugin in the Corefile and bind it where Prometheus can reach it.
2. Scrape `/metrics` as `coredns` at least once a minute and keep the `instance` label, because the dashboard filters by instance.
3. Load the `forward` and `cache` plugins for the forwarding alerts and the cache panels.
