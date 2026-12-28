local dashboard = import 'classic-timeseries.libsonnet';
local jobs = import 'jobs.libsonnet';
local identity = 'cluster, namespace, instance, backend';
local failures(proxy, metric, runtimeKey, protocol='') =
  local keys = identity + (if protocol == '' then '' else ', protocol');
  local runtime = 'max by (job, %s, proxy) (label_replace(label_replace((0 * (%s) + 1), "backend", "$1", "%s", "(.+)"), "proxy", "%s", "backend", ".+"))' % [
    identity,
    metric,
    runtimeKey,
    proxy,
  ];
  local classified = if protocol == '' then runtime else 'label_replace(%s, "protocol", "%s", "backend", ".+")' % [runtime, protocol];
  local info = 'max by (job, %s, proxy, source, target, frontend, protocol) (proxy_connection_info{%s,proxy="%s",backend!=""%s} == 1)' % [
    identity,
    jobs.selector(proxy + '-proxy-info'),
    proxy,
    if protocol == '' then '' else ',protocol="%s"' % protocol,
  ];
  '((%s * on (%s) group_left() %s) or (%s unless on (%s) %s))' % [info, keys, classified, classified, keys, info];
local haproxyFailures = failures('haproxy', 'haproxy_backend_status{' + jobs.selector('haproxy') + ',state="DOWN"} == 1', 'proxy');
local nginxFailures(protocol) =
  local prefix = if protocol == 'http' then '' else 'stream_';
  failures('nginx', 'max by (job, cluster, namespace, instance, upstream) (nginx_%(prefix)shealthcheck_peer_up{%(selector)s} and (nginx_%(prefix)shealthcheck_admin_down{%(selector)s} == 0)) == 0' % { prefix: prefix, selector: jobs.selector('nginx-upstream-healthcheck') }, 'upstream', protocol);
local haproxyCounter(side, metric) = 'haproxy_%s_%s{%s}' % [side, metric, jobs.selector('haproxy')];
local protocolErrors(side, metric, scope, signals) =
  local counter = haproxyCounter(side, metric);
  local rate = 'rate(%s[5m])' % counter;
  local activity = std.join(' or ', [
    'max_over_time(%s[$__range] @ end()) > 0' % haproxyCounter(side, signal)
    for signal in signals
  ]);
  local visible = '((%s and (%s) and %s) or (%s > 0))' % [rate, activity, counter, rate];
  'label_replace(label_replace(%s, "side", "%s", "", ""), "error_scope", "%s", "", "")' % [visible, side, scope];
local sslSignals = ['ssl_sess', 'ssl_reused_sess', 'ssl_failed_handshake'];
local http2Signals = ['h2_total_connections', 'h2_headers_rcvd', 'h2_detected_conn_protocol_errors', 'h2_detected_strm_protocol_errors'];
local haproxyProtocolErrors = std.join(' or ', [
  protocolErrors(side, signal[0], signal[1], signal[2])
  for side in ['frontend', 'backend']
  for signal in [
    ['ssl_failed_handshake', 'handshake', sslSignals],
    ['h2_detected_conn_protocol_errors', 'connection', http2Signals],
    ['h2_detected_strm_protocol_errors', 'stream', http2Signals],
  ]
]);
local datasource = { type: 'prometheus', uid: 'prometheus' };
local proxyConnections = {
  uid: 'obs-proxy-connections',
  title: 'Configured proxy connections',
  schemaVersion: 38,
  tags: ['observability'],
  time: { from: 'now-6h', to: 'now' },
  refresh: '1m',
  panels: [
    {
      id: 1,
      type: 'table',
      title: 'Configured listener and backend names',
      description: 'Configured logical connections at the end of the selected range, not runtime traffic or backend health. Missing data does not imply a healthy or empty proxy.',
      datasource: datasource,
      gridPos: { x: 0, y: 0, w: 24, h: 12 },
      targets: [{
        refId: 'A',
        datasource: datasource,
        expr: 'proxy_connection_info{' + jobs.selectors(['apache-httpd-proxy-info', 'haproxy-proxy-info', 'nginx-proxy-info']) + '} == 1',
        format: 'table',
        instant: true,
        range: false,
      }],
      fieldConfig: {
        defaults: { custom: { filterable: true } },
        overrides: [
          {
            matcher: { id: 'byType', options: 'time' },
            properties: [{ id: 'custom.hidden', value: true }],
          },
          {
            matcher: { id: 'byType', options: 'number' },
            properties: [{ id: 'custom.hidden', value: true }],
          },
        ],
      },
    },
    {
      id: 2,
      type: 'table',
      title: 'Reported backend failures',
      description: 'Runtime HAProxy DOWN and NGINX no-ready-peer signals, with configured listener and backend names when available. Shared upstreams can appear for multiple configured listeners; these are not separate traffic measurements. Missing rows do not imply health.',
      datasource: datasource,
      gridPos: { x: 0, y: 12, w: 24, h: 12 },
      targets: [{
        refId: 'A',
        datasource: datasource,
        expr: std.join(' or ', [haproxyFailures, nginxFailures('http'), nginxFailures('stream')]),
        format: 'table',
        instant: true,
        range: false,
      }],
      fieldConfig: {
        defaults: { custom: { filterable: true } },
        overrides: [
          {
            matcher: { id: 'byType', options: 'time' },
            properties: [{ id: 'custom.hidden', value: true }],
          },
          {
            matcher: { id: 'byType', options: 'number' },
            properties: [{ id: 'custom.hidden', value: true }],
          },
        ],
      },
    },
  ],
};
{
  'platform-dashboards/proxy-connections.json': std.manifestJsonEx(proxyConnections, '  ') + '\n',
  'platform-dashboards/scrape-health.json': std.manifestJsonEx(import 'scrape-health.libsonnet', '  ') + '\n',
  'platform-dashboards/platform-health.json': std.manifestJsonEx(dashboard('obs-platform-health', 'Platform health overview', [
    { title: 'Prometheus and Alertmanager config reload success', unit: 'short', expr: 'prometheus_config_last_reload_successful{' + jobs.selector('prometheus') + '} or alertmanager_config_last_reload_successful{' + jobs.selector('alertmanager') + '}' },
    { title: 'Prometheus rule evaluation failures per second', unit: 'ops', expr: 'rate(prometheus_rule_evaluation_failures_total{' + jobs.selector('prometheus') + '}[$__rate_interval])' },
    { title: 'Prometheus alert delivery errors per second', unit: 'ops', expr: 'rate(prometheus_notifications_errors_total{' + jobs.selector('prometheus') + '}[$__rate_interval])' },
    { title: 'Alertmanager failed notifications per second', unit: 'ops', expr: 'sum without (reason) (rate(alertmanager_notifications_failed_total{' + jobs.selector('alertmanager') + '}[$__rate_interval]))' },
    { title: 'DNS and Monit probe success', unit: 'short', expr: 'probe_success{' + jobs.selectors(['dnsmasq', 'monit']) + '}' },
    { title: 'Node.js p99 event loop lag', unit: 's', expr: 'nodejs_eventloop_lag_p99_seconds{' + jobs.selector('nodejs') + '}' },
    { title: 'JMX collection errors', unit: 'short', expr: 'jmx_scrape_error{' + jobs.selector('jvm-exporter') + '}' },
    { title: 'JVM heap used relative to maximum', unit: 'percentunit', expr: 'jvm_memory_used_bytes{' + jobs.selector('jvm-exporter') + ',area="heap"} / (jvm_memory_max_bytes{' + jobs.selector('jvm-exporter') + ',area="heap"} > 0)' },
    { title: 'Envoy upstream connection overflows per second', unit: 'ops', expr: 'rate(envoy_cluster_upstream_cx_overflow{' + jobs.selector('envoy') + '}[$__rate_interval])' },
    { title: 'Kernel OOM kills in five minutes', unit: 'short', expr: 'increase(node_vmstat_oom_kill{' + jobs.selector('node-exporter') + '}[5m])' },
    { title: 'Platform scrape success', unit: 'short', expr: 'up{%s}' % jobs.selectors(std.objectFields(import 'platform-jobs.libsonnet')) },
    { title: 'Vector unintentional event loss per second', unit: 'eps', expr: 'sum by (cluster, namespace, instance, component_id) (rate(vector_component_discarded_events_total{' + jobs.selector('vector') + ',intentional="false"}[$__rate_interval]))' },
    { title: 'HAProxy TLS and HTTP/2 protocol errors per second', description: 'Shows protocol errors and zero-error series with evidence of use. Zero-only counters without evidence are omitted. Missing data does not imply health; check scrape status.', unit: 'ops', expr: haproxyProtocolErrors },
    { title: 'Apache connections by state', unit: 'short', expr: 'apache_connections{' + jobs.selector('apache-exporter') + '}' },
  ]), '  ') + '\n',
}
