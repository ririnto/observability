local dashboard = import 'classic-timeseries.libsonnet';
local proxyConnections = {
  uid: 'obs-proxy-connections',
  title: 'Configured proxy connections',
  schemaVersion: 38,
  tags: ['observability'],
  time: { from: 'now-6h', to: 'now' },
  refresh: '1m',
  panels: [
    local datasource = { type: 'prometheus', uid: 'prometheus' };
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
        expr: 'proxy_connection_info{job=~"haproxy-proxy-info|nginx-proxy-info"} == 1',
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
    { title: 'Prometheus and Alertmanager config reload success', unit: 'short', expr: 'prometheus_config_last_reload_successful{job="prometheus"} or alertmanager_config_last_reload_successful{job="alertmanager"}' },
    { title: 'Prometheus rule evaluation failures per second', unit: 'ops', expr: 'rate(prometheus_rule_evaluation_failures_total{job="prometheus"}[$__rate_interval])' },
    { title: 'Prometheus alert delivery errors per second', unit: 'ops', expr: 'rate(prometheus_notifications_errors_total{job="prometheus"}[$__rate_interval])' },
    { title: 'Alertmanager failed notifications per second', unit: 'ops', expr: 'sum without (reason) (rate(alertmanager_notifications_failed_total{job="alertmanager"}[$__rate_interval]))' },
    { title: 'DNS and Monit probe success', unit: 'short', expr: 'probe_success{job=~"dnsmasq|monit"}' },
    { title: 'Node.js p99 event loop lag', unit: 's', expr: 'nodejs_eventloop_lag_p99_seconds{job="nodejs"}' },
    { title: 'JMX collection errors', unit: 'short', expr: 'jmx_scrape_error{job="jvm-exporter"}' },
    { title: 'JVM heap used relative to maximum', unit: 'percentunit', expr: 'jvm_memory_used_bytes{job="jvm-exporter",area="heap"} / (jvm_memory_max_bytes{job="jvm-exporter",area="heap"} > 0)' },
    { title: 'Envoy upstream connection overflows per second', unit: 'ops', expr: 'rate(envoy_cluster_upstream_cx_overflow{job="envoy"}[$__rate_interval])' },
    { title: 'Kernel OOM kills in five minutes', unit: 'short', expr: 'increase(node_vmstat_oom_kill{job="node-exporter"}[5m])' },
    { title: 'Platform scrape success', unit: 'short', expr: 'up{job=~"%s"}' % std.join('|', std.objectFields(import 'platform-jobs.libsonnet')) },
    { title: 'Vector unintentional event loss per second', unit: 'eps', expr: 'sum by (cluster, instance, component_id) (rate(vector_component_discarded_events_total{job="vector",intentional="false"}[$__rate_interval]))' },
  ]), '  ') + '\n',
}
