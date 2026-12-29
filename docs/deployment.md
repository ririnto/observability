# Deploy the configuration

## Build a deployment bundle

Choose `ENGINE=prometheus` or `ENGINE=grafana`.
Run the package task from the repository root and give it a new output directory.

```sh
go tool task package:deployment ENGINE=prometheus OUTPUT_DIR=./observability-bundle
```

See the [package task](../Taskfile.yaml) for the file layout and alert-engine selection.
Populate `prometheus/targets/<job>.json` for the static jobs you run, and mount the entire `prometheus/` directory so the relative paths resolve.
Each inventory starts empty, so an unused integration produces neither an outbound request nor a scrape-failure alert.
For example, a Node Exporter inventory entry looks like this:

```json
[{ "targets": ["node.example.org:9100"], "labels": { "cluster": "production" } }]
```

Add separate scrape jobs for Kubernetes or Istio using the integration instructions below.
In Prometheus mode, populate `prometheus/alertmanagers.json` with the same target-group format and configure a receiver before expecting delivery.
If an endpoint requires TLS or authentication, configure the corresponding scrape or Alertmanager client in `prometheus/prometheus.yml` and mount credentials separately.

Set `PROMETHEUS_URL` in the Grafana server environment to the query endpoint before loading `grafana/provisioning/datasources/`.
If a data source with UID `prometheus` already exists, keep that source instead of installing the bundled definition.
Match its scrape interval to the Prometheus default so Grafana [rate windows](https://grafana.com/docs/grafana/latest/datasources/prometheus/template-variables/#use-__rate_interval) include enough samples at short time ranges.
For Classic dashboards, mount `grafana/dashboards/` at `/var/lib/grafana/dashboards` and install `grafana/provisioning/dashboards/` in the Grafana provisioning directory.
The file provider uses the integration subdirectories as folders and leaves existing dashboards in place when a file disappears.
Review existing dashboard UIDs before enabling the provider.
A matching UID updates an existing dashboard.
Remove obsolete dashboards explicitly.
In Grafana mode, provision `grafana/provisioning/alerting/` and enable the selected rules after checking their routing.

### Upgrade Grafana alert UIDs

Generated alert rule UIDs join rule names and title-cased qualifiers, as in `ApacheRestartInfo`.
Before applying the bundle to an existing installation, compare the deployed rules with the new rules by folder and title to find the UIDs that changed.
A rule still present under its old UID can conflict with the replacement's title in the same folder.
Plan the cutover with [Grafana's `deleteRules` provisioning](https://grafana.com/docs/grafana/latest/alerting/set-up/provision-alerting-resources/file-provisioning/#delete-alert-rules), then update bookmarks that use the old alert UIDs.
Dashboard links keep their existing UIDs.

### Deliver Grafana notifications

The default Grafana bundle leaves notification policies and contact points unchanged.
For a dedicated webhook, package with `ENGINE=grafana GRAFANA_NOTIFICATIONS=webhook` and set `OBSERVABILITY_WEBHOOK_URL` in the Grafana server environment before provisioning.
This mode creates the `observability-webhook` contact point.
The [bundle definition](../mixins/deployment.jsonnet) sets the contact point name and UID.
Reserve both for the bundle.
In Grafana, add a child policy to the existing tree that matches `owner = grafana` and selects `observability-webhook`.
Place it ahead of any broader sibling that would otherwise catch the bundled rules.
Check the destination and policy with a matching test alert before unpausing the bundled rules.
Remove that child policy and the contact point when you no longer use the webhook.

### Check an installation

In Prometheus, open **Status** and choose [**Targets**](https://github.com/prometheus/prometheus/blob/v2.43.0/web/ui/react-app/src/Navbar.tsx).
Check for an expected job, address, path, and cluster label, then query `up` for that job and instance.
In Grafana, open [Scrape health](#diagnose-scrape-health) and confirm the same job and instance appear over a time range containing samples.
In Prometheus mode, query Prometheus at `/api/v1/alertmanagers` and check the active targets for the intended endpoint.
Before enabling paging, send a test notification through a non-paging receiver and check that the intended destination receives it.
Passing repository checks does not prove that an installed exporter is reachable or a notification can be delivered.

### Diagnose scrape health

Open **Scrape health** in the Classic platform dashboards.
Select a job, then an instance.
Check the other labels before acting, especially when clusters reuse addresses.
The table evaluates `up` at the end of the selected range.
Move the end time to investigate a past incident.

| State | Evidence | Next step |
| --- | --- | --- |
| Healthy | The latest scrape succeeded and at least two attempts were recorded in the last five minutes. | Check the history for earlier failures and, for probes, inspect `probe_success` in **Platform health overview** as well. |
| Down | The latest scrape failed, even if it was the only attempt. | Read the last error on the **Targets** page under **Status** in Prometheus and compare the endpoint with the [target reference](targets.md). |
| Sparse | The latest scrape succeeded but fewer than two samples arrived in five minutes. | Check the start time and scrape interval before assuming a collection gap. |
| Missing | The series appeared in the selected range but has no current value at its end. | Compare service discovery and the target inventory for relabeling or planned removals. |

Prometheus can return the last sample until it goes stale or falls outside the lookback window.
The five-minute sample count stays fixed when you zoom.
Widen the range to find older series.
If no rows appear, clear the filters and check the data source and inventory.
An empty inventory and a target that never reported cannot be distinguished from `up` alone.

## Load the configuration

1. Scrape the jobs in the [target reference](targets.md) under the job names shown there, because the generated PromQL selects data by job name.
2. [Choose which engine delivers alerts](#choose-which-engine-delivers-alerts), then load the recording rules and the alert rules selected for Prometheus from the table into `rule_files`.
3. Load `rendered/alertmanager.yaml` into Alertmanager to check grouping.
   Alerts with different non-empty `cluster` labels form separate notification groups even when their job and alert name match.
   The example has one receiver that discards notifications, so configure a real receiver before relying on it.
4. Create a Grafana Prometheus data source with UID `prometheus`.
   Grafana alert queries and the static-target dashboard use that UID.
   Select the data source in the Classic dashboards that expose a data-source variable.
5. Import the Classic dashboards from the table.
6. Provision the Grafana alert files from the table into their folders.
   The rules start paused, so unpause only the alerts selected for Grafana.

| Component | Prometheus rules | Recording rules | Dashboards | Grafana alert rules |
| --- | --- | --- | --- | --- |
| Static targets and Vector | [`prometheus-rules.yaml`](../rendered/prometheus-rules.yaml) and [`vector-rules.yaml`](../rendered/vector-rules.yaml) | None | [`static-targets.json`](../rendered/static-dashboards/static-targets.json) | [`grafana-alerts.yaml`](../rendered/grafana-alerts.yaml) in `Static targets` |
| HTTP responses | [`http-status-alert-rules.yaml`](../rendered/http-status-alert-rules.yaml) | [`http-status-recording-rules.yaml`](../rendered/http-status-recording-rules.yaml) | [`http-responses.json`](../rendered/platform-dashboards/http-responses.json) | [`http-status-grafana-alerts.yaml`](../rendered/http-status-grafana-alerts.yaml) in `HTTP responses` |
| JVM pools | None | [`jvm-pool-recording-rules.yaml`](../rendered/jvm-pool-recording-rules.yaml) | [`spring-jvm-memory.json`](../rendered/platform-dashboards/spring-jvm-memory.json) | None |
| Scrape health | None | None | [`scrape-health.json`](../rendered/platform-dashboards/scrape-health.json) | None |
| Platform health | [`platform-alert-rules.yaml`](../rendered/platform-alert-rules.yaml) | None | [`platform-health.json`](../rendered/platform-dashboards/platform-health.json) | [`platform-grafana-alerts.yaml`](../rendered/platform-grafana-alerts.yaml) in `Platform health` |
| Kubernetes | [`kubernetes-alert-rules.yaml`](../rendered/kubernetes-alert-rules.yaml) | [`kubernetes-recording-rules.yaml`](../rendered/kubernetes-recording-rules.yaml) | [`kubernetes-dashboards/`](../rendered/kubernetes-dashboards/) | [`kubernetes-grafana-alerts.yaml`](../rendered/kubernetes-grafana-alerts.yaml) in `Kubernetes` |
| Node Exporter | [`node-exporter-alert-rules.yaml`](../rendered/node-exporter-alert-rules.yaml) | [`node-exporter-recording-rules.yaml`](../rendered/node-exporter-recording-rules.yaml) | [`node-exporter-dashboards/`](../rendered/node-exporter-dashboards/) | [`node-exporter-grafana-alerts.yaml`](../rendered/node-exporter-grafana-alerts.yaml) in `Node Exporter` |
| Istio | [`istio-alert-rules.yaml`](../rendered/istio-alert-rules.yaml) | None | [`istio-dashboards/`](../rendered/istio-dashboards/) | [`istio-grafana-alerts.yaml`](../rendered/istio-grafana-alerts.yaml) in `Istio` |
| NGINX | [`nginx-vts-alert-rules.yaml`](../rendered/nginx-vts-alert-rules.yaml) | None | [`nginx-vts-dashboards/`](../rendered/nginx-vts-dashboards/) | [`nginx-vts-grafana-alerts.yaml`](../rendered/nginx-vts-grafana-alerts.yaml) in `NGINX VTS` |
| Apache HTTP Server | [`apache-http-alert-rules.yaml`](../rendered/apache-http-alert-rules.yaml) | None | [`apache-http-dashboards/`](../rendered/apache-http-dashboards/) | [`apache-http-grafana-alerts.yaml`](../rendered/apache-http-grafana-alerts.yaml) in `Apache HTTP Server` |
| CoreDNS | [`coredns-alert-rules.yaml`](../rendered/coredns-alert-rules.yaml) | None | [`coredns-dashboards/`](../rendered/coredns-dashboards/) | [`coredns-grafana-alerts.yaml`](../rendered/coredns-grafana-alerts.yaml) in `CoreDNS` |

The scrape-failure alerts see only targets that service discovery already knows.
A target that leaves service discovery stops feeding its series, so manage scrape coverage separately.
A missing time series leaves a dashboard panel empty instead of showing zero.

### Choose which engine delivers alerts

Prometheus rules carry `owner="prometheus"` and Grafana rules carry `owner="grafana"`.
Grafana rules keep the Prometheus name in `prometheus_alertname`.
Enable one evaluator per alert, or configure the receivers so that only one engine notifies for it.
Route by `severity` and `owner`.
To select a specific rule, use `alertname` for Prometheus and `prometheus_alertname` for Grafana.
Grafana can raise `DatasourceError` alerts on its own, so route those separately when you enable them.
See [alert evaluation](design.md#alert-evaluation) for the Grafana behaviors that differ from Prometheus.

## Inspect configured proxy connections

Populate the `apache-httpd-proxy-info`, `haproxy-proxy-info`, or `nginx-proxy-info` inventory when the corresponding monitoring listener exposes `/proxy_info`.
Keep the existing metrics jobs unchanged and use matching `instance`, `cluster`, and `namespace` inventory labels when the jobs use different addresses.
For Apache, scrape the HTTP Server monitoring listener directly, not Apache Exporter.
Open [Configured proxy connections](../rendered/platform-dashboards/proxy-connections.json) to inspect the configured listener and backend names separately for each target.

## Monitor HTTP response classes

Load the HTTP recording rules into the Prometheus data source even when Grafana evaluates the alerts.
Both [deployment modes](#build-a-deployment-bundle) already include them and provision the Classic platform dashboards.
In Grafana, open **HTTP responses by observation point**, select a series for the affected observer, and compare its error ratio with its response volume.
HTTP alerts link to their respective dashboard panels.
A healthy observed target with traffic can show zero errors.
Absent instrumentation or an idle interval does not imply zero percent errors.

- For HAProxy use frontend response counters, for NGINX use named VTS hosts, and for standalone Envoy enable the downstream HTTP connection manager counters with default stat tags.
- For Istio use source-reporter HTTP or HTTP/2 traffic with destination service labels, not a sum of source and destination reports.
- The Kubernetes API server (`kube-apiserver`), Prometheus, Alertmanager, Grafana and Spring Actuator use their status-labelled request counters or classic histogram counts.
  Populate the `grafana` inventory to scrape the Grafana server itself.
- Node.js default process metrics do not contain HTTP status codes.
  Expose `http_requests_total{status_code="503"}` and the corresponding counters for **all** completed response codes under `nodejs`, incrementing once per finished response.
- Apache `mod_status` does not expose a status breakdown.
  For Apache Combined access logs use the optional [Vector configuration](../examples/vector/apache-http-status.yaml), adjust its input path and private listener, then add that listener to the `apache-access` inventory.
  Keep the separate `apache-exporter` job for worker and scrape health.

For rollout, test the contact point and route `owner=grafana` or `owner=prometheus` to one notification path before enabling the matching rules.
An edge proxy, a mesh proxy and an application can observe the same request.
Choose the paging layer rather than adding their rates or paging once per observer.
The existing Istio and NGINX aggregate alerts intentionally include mixed failures and can overlap the class-specific alerts.
Spring retains its existing 5xx rule instead of sending a second notification.
For DNS, JVM process metrics, host collectors, Vector internals and other non-HTTP signals, use the service-specific alerts rather than attributing scrape or probe failures to HTTP 4xx or 5xx.

## Monitor platform services

Populate the [platform inventories](targets.md#platform-targets) for the components you run.
The `alertmanager` scrape inventory collects its metrics, separately from the list of Alertmanager destinations that receive Prometheus alerts.
For Spring Boot, expose the `prometheus` Actuator endpoint only on an authorized management interface.
Use an independent heartbeat receiver to detect a stopped evaluator or a broken notification path.
The failing system cannot reliably report its own outage.

### Probe dnsmasq and Monit

Run [Blackbox Exporter](https://github.com/prometheus/blackbox_exporter) on a private listener with the bundled `blackbox/blackbox.yml`.
Replace `probe.example.invalid.` with a record you control and set the expected answer pattern for your resolver.
For Monit, target `/_status?format=xml` and configure authentication in the `monit_http` module if required, using mounted secrets rather than URL credentials.
Use separate modules or exporters for different trust domains.
A dnsmasq inventory looks like this:

```json
[{ "targets": ["dns.example.org:53"], "labels": { "prober": "blackbox.example.org:9115", "cluster": "production" } }]
```

Use the same shape with the Monit status URL in `targets/monit.json`.
The `prober` label is required.
Groups without it are not scraped.
`probe_success` reports the target result, whereas `up` reports whether Prometheus could scrape the exporter for that probe.
Neither signal detects an inventory entry that was removed.

## Monitor Kubernetes

1. Scrape the job names that the [mixin configuration](https://github.com/kubernetes-sigs/kubernetes-mixin/blob/version-1.5.6/config.libsonnet) expects, plus `kubernetes-windows-exporter` for the Windows dashboards.
   Scrape the API server every 15 seconds and the other jobs at least once a minute.
2. Set one `cluster` label per cluster on every Kubernetes job, for example with [target relabeling](https://prometheus.io/docs/prometheus/latest/configuration/configuration/#relabel_config), whenever one data source holds several clusters.
   Use the same non-empty value for all jobs in that cluster.
   A missing or inconsistent label hides panels or mixes data.
3. Select the Prometheus data source that evaluates the recording rules when you import the dashboards.

## Monitor Node Exporter

1. Scrape `/metrics` as `node-exporter` every 30 seconds or less.
2. Enable the collectors that the alerts and dashboards read, and set `--collector.systemd` and `--collector.systemd.enable-restarts-metrics` for the systemd rules.
   The RAID, bonding, conntrack, and clock alerts need the matching Linux metrics.
3. Set `--collector.textfile.directory` on exporters that collect textfiles.

See the [textfile collector model](../.claude/skills/formal-verification/references/node-textfile/README.md) for the alert lifecycle.

## Monitor Istio

1. Scrape Istiod's `/metrics` monitoring port and the proxies' `/stats/prometheus`, including gateways, at least once a minute, following [Istio's Prometheus integration](https://istio.io/latest/docs/ops/integrations/prometheus/).
2. Label both scrape sets `job="integrations/istio"` and attach `cluster` and `pod`.
   Control-plane alerts match pod names that start with `istiod`, and request alerts use the canonical service labels.
   When upgrading an existing Grafana installation, use [file provisioning](https://grafana.com/docs/grafana/latest/alerting/set-up/provision-alerting-resources/file-provisioning/#delete-alert-rules) to remove the superseded `IstiodScrapeFailed` rule (`obs-4644b0e52baced1e8c42f2c47ec44914`) after confirming `IstioMetricsDown` is enabled for the same targets.
3. For the optional [Istio logs dashboard](../rendered/istio-dashboards/istio-logs.json), select a Loki data source with Envoy access logs that include the `cluster`, `request_method`, `response_code`, and `protocol` labels.

## Monitor NGINX VTS

1. Scrape either endpoint at least once a minute.
   - Enable the [NGINX VTS module](https://github.com/vozlt/nginx-module-vts) and populate the `nginx` inventory with the VTS Prometheus endpoint.
     Use `/status/format/prometheus` when the display location is `/status`.
   - Point the [official NGINX Prometheus Exporter](https://github.com/nginx/nginx-prometheus-exporter) at the private `stub_status` URL and populate the `nginx-exporter` inventory with the exporter listener.
2. Keep `cluster` and `namespace` consistent across scrapes of the same process.
   When the scrape `instance` differs from the NGINX process address, add the target label `nginx_instance` with the NGINX address and port.
   For example, label an exporter target at `proxy.example.org:9113` with `nginx_instance="proxy.example.org:8080"` when NGINX listens there.
   If VTS uses a separate monitoring listener, set the same label on its target as well.
   Use a different port for each NGINX process on the same machine.
3. In the existing Nginx VTS dashboards, keep **Job** on **All** to prefer VTS when both jobs monitor the same process.
   The common panels show status, process-wide HTTP requests and connections.
   Host and upstream filters apply to VTS panels.
   Those panels need VTS series for the selected feature.
   For **Nginx VTS Enhanced**, attach `namespace` and `pod` to the targets and load the Kubernetes recording rules for the resource panels.

Set `nginx_target_host` on targets when discovery provides the machine name.
Otherwise **Requests by host** and the virtual-host alert derive it from the process address, omitting the port.
Use a consistent machine name across processes you want to aggregate in the same cluster and namespace.
The virtual-host and upstream backend alerts require more than 5% HTTP 5xx responses and at least 20 classified requests in five minutes, sustained for five minutes.
The aggregate VTS success alert, the upstream peer checks and the optional `/proxy_info` inventory continue to use their respective endpoints.

## Monitor Apache HTTP Server

1. Enable `mod_status` at `/server-status` with `ExtendedStatus On`, restrict it to the exporter, and point the exporter's `--scrape_uri` at `/server-status?auto`.
2. Scrape the exporter's `/metrics` as `apache-exporter` every 15 seconds or less.
   Attach `cluster` to the targets so that the worker alert keeps targets with the same `instance` label in different clusters separate.
3. Select the `apache-exporter` job and an instance when you import the dashboard.

## Monitor CoreDNS

1. Enable the `prometheus` plugin in the Corefile and bind it where Prometheus can reach it.
2. Scrape `/metrics` as `coredns` at least once a minute and keep the `instance` label, because the dashboard filters by instance.
3. Load the `forward` and `cache` plugins for the forwarding alerts and the cache panels.
