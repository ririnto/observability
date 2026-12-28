local dashboard = import '../../rendered/platform-dashboards/platform-health.json';
local fixture = import 'fixture.libsonnet';
local cases = fixture.buildRuleCase(['../../rendered/platform-alert-rules.yaml']);
local firing(time, names) = fixture.query('count by (alertname) (ALERTS{alertstate="firing"})', time, [
  ['{alertname="%s"}' % name, 1]
  for name in names
]);

cases('reloads, evaluations and downstream notifications fire and clear without confusing idle receivers', [
  ['prometheus_config_last_reload_successful{' + fixture.job('prometheus') + '}', '0x20 1x20'],
  ['alertmanager_config_last_reload_successful{' + fixture.job('alertmanager') + '}', '0x20 1x20'],
  ['prometheus_rule_evaluation_failures_total{' + fixture.job('prometheus') + ',rule_group="work"}', '0+1x20 20x20'],
  ['alertmanager_notifications_failed_total{' + fixture.job('alertmanager') + ',integration="email",reason="serverError"}', '0+1x20 20x20'],
  ['alertmanager_notifications_failed_total{' + fixture.job('alertmanager') + ',integration="email",reason="clientError"}', '0+1x20 20x20'],
  ['alertmanager_notifications_total{' + fixture.job('alertmanager') + ',integration="email"}', '0+100x40'],
  ['alertmanager_notifications_total{' + fixture.job('alertmanager') + ',integration="idle"}', '0x40'],
  ['alertmanager_notifications_failed_total{' + fixture.job('alertmanager') + ',integration="idle",reason="serverError"}', '0x40'],
], [], [
  firing('5m', []),
  firing('16m', ['PrometheusConfigReloadFailed', 'AlertmanagerConfigReloadFailed', 'PrometheusRuleEvaluationFailures', 'AlertmanagerNotificationFailures']),
  firing('36m', []),
]) +

cases('delivery measures failed requests per endpoint even when requests contain multiple alerts', [
  ['prometheus_notifications_errors_total{' + fixture.job('prometheus') + ',alertmanager="outage"}', '0+1x20 20x20'],
  ['prometheus_notifications_latency_seconds_count{' + fixture.job('prometheus') + ',alertmanager="outage"}', '0+1x40'],
  ['prometheus_notifications_sent_total{' + fixture.job('prometheus') + ',alertmanager="outage"}', '0+64x40'],
  ['prometheus_notifications_errors_total{' + fixture.job('prometheus') + ',alertmanager="partial"}', '0+2x20 40x20'],
  ['prometheus_notifications_latency_seconds_count{' + fixture.job('prometheus') + ',alertmanager="partial"}', '0+100x40'],
  ['prometheus_notifications_sent_total{' + fixture.job('prometheus') + ',alertmanager="partial"}', '0+200x40'],
  ['prometheus_notifications_errors_total{' + fixture.job('prometheus') + ',alertmanager="below"}', '0+2x40'],
  ['prometheus_notifications_latency_seconds_count{' + fixture.job('prometheus') + ',alertmanager="below"}', '0+250x40'],
  ['prometheus_notifications_sent_total{' + fixture.job('prometheus') + ',alertmanager="below"}', '0+500x40'],
  ['prometheus_notifications_errors_total{' + fixture.job('prometheus') + ',alertmanager="idle"}', '0x40'],
  ['prometheus_notifications_latency_seconds_count{' + fixture.job('prometheus') + ',alertmanager="idle"}', '17x40'],
  ['prometheus_notifications_sent_total{' + fixture.job('prometheus') + ',alertmanager="idle"}', '21x40'],
], [], [
  firing('15m', []),
  fixture.query('count by (alertmanager) (ALERTS{alertname="PrometheusAlertDeliveryErrors",alertstate="firing"})', '16m', [['{alertmanager="outage"}', 1], ['{alertmanager="partial"}', 1]]),
  firing('26m', []),
]) +

cases('an unreachable probe exporter is distinct from a responding exporter with a failed service check', [
  ['up{' + fixture.job('dnsmasq') + ',instance="resolver"}', '1x10'],
  ['probe_success{' + fixture.job('dnsmasq') + ',instance="resolver"}', '0x5 1x5'],
  ['up{' + fixture.job('monit') + ',instance="monitor"}', '0x5 1x5'],
  ['probe_success{' + fixture.job('monit') + ',instance="monitor"}', '_ _ _ _ _ _ 1x4'],
], [], [firing('4m', []), firing('5m', ['ServiceProbeFailed', 'PlatformTargetScrapeFailed']), firing('6m', [])]) +

cases('only stream is unavailable when HTTP has a ready backup and a separate upstream is disabled', [
  ['nginx_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="api",peer="a",backup="0"}', '0x8'],
  ['nginx_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="api",peer="a",backup="0"}', '0x8'],
  ['nginx_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="api",peer="b",backup="1"}', '1x8'],
  ['nginx_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="api",peer="b",backup="1"}', '0x8'],
  ['nginx_stream_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="api",peer="a"}', '0x5 1x2'],
  ['nginx_stream_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="api",peer="a"}', '0x8'],
  ['nginx_stream_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="disabled",peer="a"}', '0x8'],
  ['nginx_stream_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy",upstream="disabled",peer="a"}', '1x8'],
], [
  fixture.alert('NginxUpstreamNoReadyPeers', '5m', [fixture.firing({ job: fixture.jobName('nginx-upstream-healthcheck'), instance: 'proxy', upstream: 'api', protocol: 'stream', severity: 'warning' }, 'No eligible peer is ready for api.', 'Check primary and backup peers, probe thresholds and recent reloads. See Configured proxy connections (/d/obs-proxy-connections) for associated listeners.')]),
  fixture.alert('NginxUpstreamNoReadyPeers', '6m'),
]) +

cases('platform alerts respect heap bounds and minimum HTTP volume', [
  ['up{' + fixture.job('kube-state-metrics') + '}', '0x15 1x10'],
  ['node_vmstat_oom_kill{' + fixture.job('node-exporter') + '}', '0+1x15 15x10'],
  ['envoy_cluster_upstream_cx_overflow{' + fixture.job('envoy') + '}', '0+1x15 15x10'],
  ['nodejs_eventloop_lag_p99_seconds{' + fixture.job('nodejs') + '}', '0.3x15 0x10'],
  ['jmx_scrape_error{' + fixture.job('jvm-exporter') + '}', '1x15 0x10'],
  ['jvm_memory_used_bytes{' + fixture.job('jvm-exporter') + ',instance="hot",area="heap"}', '95x15 10x10'],
  ['jvm_memory_max_bytes{' + fixture.job('jvm-exporter') + ',instance="hot",area="heap"}', '100x25'],
  ['jvm_memory_used_bytes{' + fixture.job('jvm-exporter') + ',instance="unknown",area="heap"}', '95x25'],
  ['jvm_memory_max_bytes{' + fixture.job('jvm-exporter') + ',instance="unknown",area="heap"}', '-1x25'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="busy",status="500"}', '0+1x15 15x10'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="busy",status="200"}', '0+9x25'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="quiet",status="500"}', '0+1x25'],
], [], [
  firing('11m', ['KubeStateMetricsScrapeFailed', 'NodeKernelOOMKill', 'EnvoyUpstreamConnectionOverflow', 'NodejsEventLoopLagHigh', 'JvmExporterScrapeError', 'JvmHeapNearLimit', 'SpringHttpServerErrors']),
  firing('25m', []),
]) +

cases('Spring server errors use classified response volume when aborted requests have unknown status', [
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="busy",application_group="file-exchange",application_name="worker",status="503"}', '0+10x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="busy",application_group="file-exchange",application_name="worker",status="200"}', '0+90x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="busy",application_group="file-exchange",application_name="worker",status="UNKNOWN"}', '0+1000x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="quiet",status="503"}', '0+2x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',instance="quiet",status="UNKNOWN"}', '0+10x15'],
], [], [
  fixture.query('count by (application_group, application_name, instance) (ALERTS{alertname="SpringHttpServerErrors",alertstate="firing"})', '11m', [['{application_group="file-exchange",application_name="worker",instance="busy"}', 1]]),
])

+

cases('runtime diagnostic panels preserve proxy side, error scope and connection states', [
  ['haproxy_frontend_ssl_failed_handshake{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_main",mod="ssl"}', '0+60x6'],
  ['haproxy_frontend_ssl_failed_handshake{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_healthy",mod="ssl"}', '0x6'],
  ['haproxy_frontend_ssl_sess{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_healthy",mod="ssl"}', '10x6'],
  ['haproxy_frontend_ssl_failed_handshake{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_unused",mod="ssl"}', '0x6'],
  ['haproxy_frontend_ssl_sess{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_unused",mod="ssl"}', '0x6'],
  ['haproxy_frontend_ssl_sess{' + fixture.job('haproxy') + ',instance="proxy",cluster="west",proxy="fe_unused",mod="ssl"}', '10x6'],
  ['haproxy_frontend_ssl_failed_handshake{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_missing",mod="ssl"}', '0x3 stale'],
  ['haproxy_frontend_ssl_sess{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_missing",mod="ssl"}', '10x3 stale'],
  ['haproxy_backend_ssl_failed_handshake{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="be_main__api",mod="ssl"}', '0+120x6'],
  ['haproxy_frontend_ssl_failed_handshake{' + fixture.job('other') + ',instance="proxy",proxy="outside",mod="ssl"}', '0+600x6'],
  ['haproxy_frontend_h2_detected_conn_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_main",mod="h2"}', '0+60x6'],
  ['haproxy_frontend_h2_detected_strm_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_main",mod="h2"}', '0+120x6'],
  ['haproxy_backend_h2_detected_conn_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="be_main__api",mod="h2"}', '0+180x6'],
  ['haproxy_backend_h2_detected_strm_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="be_main__api",mod="h2"}', '0x6'],
  ['haproxy_frontend_h2_detected_conn_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_h2",mod="h2"}', '0x6'],
  ['haproxy_frontend_h2_detected_strm_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_h2",mod="h2"}', '0x6'],
  ['haproxy_frontend_h2_total_connections{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_h2",mod="h2"}', '4x6'],
  ['haproxy_frontend_h2_detected_conn_protocol_errors{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_unused",mod="h2"}', '0x6'],
  ['haproxy_frontend_h2_total_connections{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_unused",mod="h2"}', '0x6'],
  ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="total"}', '6x6'],
  ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="writing"}', '2x6'],
  ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="keepalive"}', '3x6'],
  ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="closing"}', '1x6'],
  ['apache_connections{' + fixture.job('other') + ',instance="apache",state="total"}', '99x6'],
], [], [
  fixture.query(std.strReplace(dashboard.panels[12].targets[0].expr, '$__range', '300s'), '5m', [
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_main",mod="ssl",side="frontend",error_scope="handshake"}', 1],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="be_main__api",mod="ssl",side="backend",error_scope="handshake"}', 2],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_healthy",mod="ssl",side="frontend",error_scope="handshake"}', 0],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_main",mod="h2",side="frontend",error_scope="connection"}', 1],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_main",mod="h2",side="frontend",error_scope="stream"}', 2],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="be_main__api",mod="h2",side="backend",error_scope="connection"}', 3],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="be_main__api",mod="h2",side="backend",error_scope="stream"}', 0],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_h2",mod="h2",side="frontend",error_scope="connection"}', 0],
    ['{' + fixture.job('haproxy') + ',instance="proxy",cluster="east",proxy="fe_h2",mod="h2",side="frontend",error_scope="stream"}', 0],
  ]),
  fixture.query(dashboard.panels[13].targets[0].expr, '5m', [
    ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="total"}', 6],
    ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="writing"}', 2],
    ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="keepalive"}', 3],
    ['apache_connections{' + fixture.job('apache-exporter') + ',instance="apache",state="closing"}', 1],
  ]),
])

+

cases('positive historical error rate survives a stale counter and absent selected-range activity evidence', [
  ['haproxy_frontend_ssl_failed_handshake{' + fixture.job('haproxy') + ',instance="proxy",proxy="fe_closed",mod="ssl"}', '0 60 120 180 stale'],
], [], [
  fixture.query('(%s) > bool 0' % std.strReplace(dashboard.panels[12].targets[0].expr, '$__range', '60s'), '5m', [
    ['{' + fixture.job('haproxy') + ',instance="proxy",proxy="fe_closed",mod="ssl",side="frontend",error_scope="handshake"}', 1],
  ]),
])
