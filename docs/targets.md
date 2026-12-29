# Target metrics reference

These are the default job names for the applications and exporters you run.
Customize names in [`mixins/jobs.libsonnet`](../mixins/jobs.libsonnet) and regenerate the artifacts before packaging.
Use the same names in externally managed Kubernetes and Istio scrape configurations.
Inventory filenames retain their logical role names even when a scrape job name changes.
The [bundle](../mixins/deployment.jsonnet) leaves target inventories empty until an operator supplies addresses.

| Component | Collection contract | What the alert detects |
| --- | --- | --- |
| Apache HTTP Server | Enable [`mod_status`](https://httpd.apache.org/docs/2.4/mod/mod_status.html) and point Apache Exporter at `/server-status?auto`. | `ApacheStatusScrapeFailed` reports a reachable exporter that cannot read Apache status. |
| Apache Exporter (`apache-exporter`) | Scrape `/metrics` under `apache-exporter`. | `StaticTargetScrapeFailed` reports an unreachable exporter separately from Apache worker or response-time problems. |
| Apache access logs (`apache-access`) | Scrape the listener that the [Vector configuration](../examples/vector/apache-http-status.yaml) defines. | Scrape failure and HTTP response class ratios. |
| CoreDNS (`coredns`) | Enable the Prometheus plugin and scrape `coredns` at `/metrics`. | Scrape failure, DNS latency, SERVFAIL and forwarding failures. |
| dnsmasq (`dnsmasq`) | Send a DNS A query to the resolver through the `dnsmasq` probe job. | Failed DNS response or missing matching answer, independently of probe exporter reachability. |
| HAProxy (`haproxy`) | Configure a `prometheus-exporter` frontend and scrape `haproxy` at `/metrics`. | Scrape failure or a backend reporting `DOWN`. |
| Monit (`monit`) | Probe the Monit HTTP XML status URL through the `monit` job. | Failed HTTP status or a response without the Monit XML root, not the state of every service managed by Monit. |
| NGINX (`nginx`) | Scrape VTS at `/status/format/prometheus`. | Scrape failure, dropped connections, and errors at the job, virtual host and upstream backend levels. |
| NGINX Prometheus Exporter (`nginx-exporter`) | Scrape the official exporter at `/metrics` with its scrape URI pointing to NGINX `stub_status`. | Exporter scrape failure, failure reading NGINX status, or dropped connections. |
| NGINX upstream health checks (`nginx-upstream-healthcheck`) | Expose HTTP or stream peer metrics at `/health-metrics` and optionally VTS as `nginx-health-traffic` at `/traffic-metrics`. | No ready primary or backup among non-administratively-down peers for one upstream and protocol. |
| Proxy connections (`apache-httpd-proxy-info`, `haproxy-proxy-info`, `nginx-proxy-info`) | Optional `/proxy_info` on the respective private monitoring listener. | Configured listener and backend names, not health or traffic. |
| Node Exporter (`node-exporter`) | Scrape Linux collectors at `/metrics`. | Scrape, host and collector failures, including kernel OOM kills from vmstat. |
| Vector (`vector`) | Connect `internal_metrics` to a `prometheus_exporter` sink and scrape `/metrics`. | Scrape failure, sustained component errors or [unintentional event loss](https://vector.dev/docs/reference/configuration/sinks/prometheus_exporter/#component_discarded_events_total). |

## Platform targets

| Job | Endpoint or prerequisite | Signal |
| --- | --- | --- |
| `prometheus` | Prometheus `/metrics` | Configuration reload, rule evaluation and delivery to Alertmanager. |
| `alertmanager` | Alertmanager `/metrics` | Configuration reload and downstream notification failures by integration. |
| `grafana` | Grafana `/metrics` | Scrape failure and HTTP response class ratios. |
| `kube-apiserver` | Existing Kubernetes API server scrape configuration | HTTP response class ratios from `apiserver_request_total` with the `code` label. |
| `kube-state-metrics` | Existing Kubernetes scrape configuration | Unreachable Kubernetes object-state exporter, alongside the Kubernetes workload and control-plane rules. |
| `integrations/istio` | Existing Istio scrape configuration with `pod` identifying istiod | `IstioMetricsDown` covers unreachable istiod and proxy endpoints alongside the mesh request and control-plane rules. |
| `envoy` | Private Envoy admin `/stats/prometheus` with upstream cluster statistics enabled | Connection circuit-breaker overflow by upstream cluster. |
| `nodejs` | `/metrics` exposing [prom-client default metrics](https://github.com/siimon/prom-client#default-metrics) | Sustained p99 event loop lag. |
| `jvm-exporter` | `/metrics` from [JMX Exporter](https://prometheus.github.io/jmx_exporter/) | JMX collection errors and sustained heap pressure when `jvm_memory_used_bytes` and a positive `jvm_memory_max_bytes` with `area="heap"` are exported. |
| `spring-actuator` | Private `/actuator/prometheus` with the Micrometer Prometheus registry and HTTP server timer enabled | Sustained HTTP 5xx ratio above a request-volume floor. |

> [!CAUTION]
>
> Use a private listener for metrics that expose backend or virtual-host labels.

## CoreDNS metrics

The `coredns_dns_requests_total` metric has these labels.

- `server`
- `zone`
- `view`
- `proto`
- `family`
- `type`

| Signal | Metric families in CoreDNS 1.15.0 |
| --- | --- |
| DNS traffic | `coredns_dns_requests_total` and `coredns_dns_responses_total`. |
| | The response counter has `rcode` and `plugin` labels. |
| DNS latency and message sizes | `coredns_dns_request_duration_seconds`, `coredns_dns_request_size_bytes`, and `coredns_dns_response_size_bytes`. |
| | The queries use the classic histogram buckets. |
| Forwarded responses and latency | `coredns_proxy_request_duration_seconds` with `proxy_name="forward"`. |
| | The queries use the histogram's count and buckets with the `to` and `rcode` labels. |
| Forwarding health | `coredns_proxy_healthcheck_failures_total` with `proxy_name="forward"` and `to`. |
| | The `coredns_forward_healthcheck_broken_total` counter tracks queries for which all forwarding upstreams are unhealthy. |
| Cache | `coredns_cache_hits_total`, `coredns_cache_requests_total`, and `coredns_cache_entries`. |
| | Hits and entries break down by cache `type`. |
| Diagnostics | `coredns_panics_total` and `coredns_plugin_enabled`. |
| | The plugin gauge has a `name` label. |
| Process and Go runtime | `process_resident_memory_bytes`, `process_cpu_seconds_total`, and `go_goroutines` from the Prometheus client registry. |

## Proxy failure diagnostics

The configured proxy connections dashboard associates runtime backend failures with optional `proxy_connection_info` samples.
Supply matching `instance`, `cluster`, and `namespace` inventory labels for the two scrape jobs.
The `backend` label must identify the exact HAProxy backend or NGINX upstream, not its logical target name.
NGINX also matches the runtime protocol.
A shared upstream is displayed for each associated listener, while an unassociated runtime failure retains its backend identity.
Apache HTTP Server contributes configured connections only.
Apache Exporter does not expose a backend identity.
The alerts continue to use runtime signals alone.

## Proxy runtime metrics

The HAProxy scrape uses `/metrics` by default.
Set `"extra_counters": "true"` in a target's `labels` in `prometheus/targets/haproxy.json` to request the native `extra-counters` parameter.
Each target is scraped once under the configured HAProxy job label, regardless of this setting.
The optional counters do not affect the base health and HTTP response alerts.
The platform health dashboard combines SSL handshake failures and HTTP/2 connection and stream protocol errors on frontend and backend proxies.
It shows zero-error series when a corresponding connection, session, frame, or error counter provides evidence of use in the selected range.
A positive cumulative counter may represent activity before that range.
An observed positive error rate remains visible even without matching activity evidence.
A missing or stale counter is not a healthy zero.
Consult scrape health when no series is returned.
These are diagnostic rates, not additional alert thresholds.
Measure the scrape size and series count for each deployment because extra counters increase both.
An absent counter does not imply zero errors.

Apache Exporter also supplies the asynchronous connection gauges reported by `mod_status`.
The platform health dashboard shows these by state, without summing the total and its constituent states.

## JVM pools

Open the JVM memory pools dashboard and select the application group, application name, and instance.
The recording rules prefer Micrometer pool metrics from Spring Actuator over the equivalent JMX Exporter pool metrics for each target.
Both sources report bytes, so no unit conversion is required.
Match the exact instance and applicable cluster, namespace, application group, and application name labels in the scrape inventory to identify the same JVM.
A shared host does not imply that two ports identify the same JVM.
Pool names identify [one MXBean within a JVM](https://docs.oracle.com/en/java/javase/21/docs/api/java.management/java/lang/management/MemoryPoolMXBean.html).
The dashboard discovers memory and buffer pool IDs from the recorded series without guessing heap or non-heap from JMX pool names.
A present zero from Spring takes precedence, and absent metrics fall back independently.
An undefined maximum remains undisplayed rather than substituting a different value.
The source panel may remain without data when a pool query returns no values in Grafana 10.0.2.
Missing instrumentation or unavailable scrapes are not evidence of healthy memory usage.
The generic JMX heap-area alert retains its separate job and aggregate memory semantics.

## NGINX probe results

| Value | Probe result |
| --- | --- |
| `-1` | No probe has completed. |
| `0` | The last probe failed. |
| `1` | The last probe passed. |

The last probe result is not a routing decision.
The no-ready-peers rule uses `nginx_healthcheck_peer_up` or `nginx_stream_healthcheck_peer_up` with the corresponding `admin_down` gauge.
It cannot infer an empty upstream from missing series.

## Node Exporter collector results

Node Exporter returns a collector success value of zero for both an error and a no-data result.
See the [textfile alert lifecycle](../.claude/skills/formal-verification/references/node-textfile/README.md) for how scrape outages differ from collector errors.

## Source evidence

- Apache exporter v1.1.3 defines its listener and path in [startup](https://github.com/Lusitaniae/apache_exporter/blob/v1.1.3/apache_exporter.go) and its metrics in the [collector](https://github.com/Lusitaniae/apache_exporter/blob/v1.1.3/collector/collector.go).
- CoreDNS 1.15.0 defines its listener, default registry, and build gauge in the [Prometheus plugin](https://github.com/coredns/coredns/blob/v1.15.0/plugin/metrics/metrics.go) and DNS metrics in the [metric variables](https://github.com/coredns/coredns/blob/v1.15.0/plugin/metrics/vars/vars.go).
  See the [proxy metrics](https://github.com/coredns/coredns/blob/v1.15.0/plugin/pkg/proxy/metrics.go), [forward metrics](https://github.com/coredns/coredns/blob/v1.15.0/plugin/forward/metrics.go), [cache metrics](https://github.com/coredns/coredns/blob/v1.15.0/plugin/cache/metrics.go), and [default registry collectors](https://github.com/prometheus/client_golang/blob/v1.24.1/prometheus/registry.go).
- [HAProxy configuration](https://docs.haproxy.org/3.4/configuration.html#prometheus-exporter) selects the exporter listener, and the [addon source](https://github.com/haproxy/haproxy/tree/master/addons/promex) defines the metrics.
- NGINX VTS exposes [Prometheus metric families](https://github.com/vozlt/nginx-module-vts/blob/master/src/ngx_http_vhost_traffic_status_display_prometheus.h) through its [display handler](https://github.com/vozlt/nginx-module-vts/blob/master/src/ngx_http_vhost_traffic_status_display.c).
  The [official NGINX collector](https://github.com/nginx/nginx-prometheus-exporter/blob/main/collector/nginx.go) exports `nginx_up`, global request counts and connection metrics from [stub_status](https://nginx.org/en/docs/http/ngx_http_stub_status_module.html).
- Node Exporter sets port 9100 and registers build information in [startup](https://github.com/prometheus/node_exporter/blob/v1.13.1/node_exporter.go).
  The [collector](https://github.com/prometheus/node_exporter/blob/v1.13.1/collector/collector.go) defines success and duration, and the [textfile collector](https://github.com/prometheus/node_exporter/blob/v1.13.1/collector/textfile.go) defines its error gauge.
- Vector implements metrics in the [internal metrics source](https://github.com/vectordotdev/vector/tree/master/src/sources/internal_metrics) and its [Prometheus sink](https://github.com/vectordotdev/vector/blob/master/src/sinks/prometheus/exporter.rs).
