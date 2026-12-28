local platform = import '../../rendered/platform-dashboards/platform-health.json';
local static = import '../../rendered/static-dashboards/static-targets.json';
local fixture = import 'fixture.libsonnet';
local panel(dashboard, title) = std.filter(function(p) p.title == title, dashboard.panels)[0].targets[0].expr;
local cases = fixture.buildRuleCase(['../../rendered/prometheus-rules.yaml', '../../rendered/platform-alert-rules.yaml', '../../rendered/vector-rules.yaml', '../../rendered/http-status-recording-rules.yaml']);

cases('namespace-specific reachability', [
  ['up{' + fixture.job('node-exporter') + ',instance="shared:9100",cluster="east",namespace="north"}', '0x6'],
  ['up{' + fixture.job('node-exporter') + ',instance="shared:9100",cluster="east",namespace="south"}', '1x6'],
  ['node_textfile_scrape_error{' + fixture.job('node-exporter') + ',instance="shared:9100",cluster="east",namespace="north"}', '1x6'],
  ['node_textfile_scrape_error{' + fixture.job('node-exporter') + ',instance="shared:9100",cluster="east",namespace="south"}', '0x6'],
  ['node_scrape_collector_success{' + fixture.job('node-exporter') + ',instance="shared:9100",cluster="east",namespace="north",collector="textfile"}', '0x6'],
  ['node_scrape_collector_success{' + fixture.job('node-exporter') + ',instance="shared:9100",cluster="east",namespace="south",collector="textfile"}', '1x6'],
], [], [
  fixture.query('ALERTS{alertname="NodeTextFileCollectorScrapeError",alertstate="firing"}', '5m', []),
  fixture.query(panel(static, 'Node Exporter collectors without a successful scrape'), '5m', [['{}', 0]]),
]) +

cases('namespace-isolated HTTP and stream upstream readiness', [
  ['nginx_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="north"}', '0x6'],
  ['nginx_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="south"}', '1x6'],
  ['nginx_stream_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="north"}', '0x6'],
  ['nginx_stream_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="south"}', '1x6'],
  ['nginx_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="north"}', '0x6'],
  ['nginx_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="south"}', '0x6'],
  ['nginx_stream_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="north"}', '0x6'],
  ['nginx_stream_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="shared:9102",cluster="east",upstream="api",peer="a",namespace="south"}', '0x6'],
], [], [
  fixture.query('count by(namespace,protocol) (ALERTS{alertname="NginxUpstreamNoReadyPeers",alertstate="firing"})', '5m', [['{namespace="north",protocol="http"}', 1], ['{namespace="north",protocol="stream"}', 1]]),
]) +

cases('namespace-isolated Spring error rate', [
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="worker:8080",cluster="east",application_group="operations",application_name="worker",namespace="north",status="503"}', '0+10x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="worker:8080",cluster="east",application_group="operations",application_name="worker",namespace="north",status="200"}', '0+90x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="worker:8080",cluster="east",application_group="operations",application_name="worker",namespace="south",status="200"}', '0+1000x15'],
], [], [
  fixture.query('count by(namespace) (ALERTS{alertname="SpringHttpServerErrors",alertstate="firing"})', '11m', [['{namespace="north"}', 1]]),
  fixture.query('count by(namespace) (target_status_class:http_responses:increase5m{observer="spring",status_class="2xx"})', '11m', [['{namespace="north"}', 1], ['{namespace="south"}', 1]]),
]) +

cases('alternating Vector errors across namespaces never constitute sustained errors', [
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="shared:9598",cluster="east",component_id="ingest",namespace="north"}', '0 1+0x7 2+0x7'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="shared:9598",cluster="east",component_id="ingest",namespace="south"}', '0+0x4 1+0x7 2+0x3'],
  ['vector_component_discarded_events_total{' + fixture.job('vector') + ',instance="shared:9598",cluster="east",component_id="ingest",namespace="north",intentional="false"}', '0+60x15'],
  ['vector_component_discarded_events_total{' + fixture.job('vector') + ',instance="shared:9598",cluster="east",component_id="ingest",namespace="south",intentional="false"}', '0+120x15'],
], [], [
  fixture.query('ALERTS{alertname="VectorComponentErrors",alertstate="firing"}', '11m', []),
  fixture.query('ALERTS{alertname="VectorComponentErrors",alertstate="firing"}', '15m', []),
  fixture.query('count by(namespace) (ALERTS{alertname="VectorUnintentionalEventLoss",alertstate="firing"})', '5m', [['{namespace="north"}', 1], ['{namespace="south"}', 1]]),
  fixture.query(panel(static, 'Vector events discarded unintentionally'), '5m', [['{cluster="east",instance="shared:9598",component_id="ingest",namespace="north"}', 1], ['{cluster="east",instance="shared:9598",component_id="ingest",namespace="south"}', 2]]),
  fixture.query(std.strReplace(panel(platform, 'Vector unintentional event loss per second'), '$__rate_interval', '5m'), '5m', [['{cluster="east",instance="shared:9598",component_id="ingest",namespace="north"}', 1], ['{cluster="east",instance="shared:9598",component_id="ingest",namespace="south"}', 2]]),
])
