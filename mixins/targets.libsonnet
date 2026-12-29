local jobs = import 'jobs.libsonnet';
local rate(metric, job) = 'sum(rate(%s{%s}[5m]))' % [metric, jobs.selector(job)];
local vtsRequests(job) = 'sum(rate(nginx_vts_server_requests_total{%s,host!="*",code!="total"}[5m]))' % jobs.selector(job);
local unhealthy(prefix) =
  'sum((nginx_%(prefix)shealthcheck_check_status{%(selector)s} == bool 0) unless (nginx_%(prefix)shealthcheck_admin_down{%(selector)s} == 1))' % { prefix: prefix, selector: jobs.selector('nginx-upstream-healthcheck') };
local nodeReachable = 'and on (job, instance, cluster, namespace) (up{' + jobs.selector('node-exporter') + '} == 1)';
local nodeCollectorSuccess = 'node_scrape_collector_success{' + jobs.selector('node-exporter') + '}';

{
  scrapes: {
    'apache-exporter': { scrape_interval: '15s' },
    'apache-httpd-proxy-info': { metrics_path: '/proxy_info' },
    coredns: {},
    haproxy: {},
    'haproxy-proxy-info': { metrics_path: '/proxy_info' },
    nginx: { metrics_path: '/status/format/prometheus' },
    'nginx-exporter': {},
    'nginx-health-traffic': { metrics_path: '/traffic-metrics' },
    'nginx-proxy-info': { metrics_path: '/proxy_info' },
    'nginx-upstream-healthcheck': { metrics_path: '/health-metrics' },
    'node-exporter': { scrape_interval: '30s' },
    vector: {},
  },
  jobs: std.objectFields(self.scrapes),
  panels: [
    { title: 'Apache requests', expr: rate('apache_accesses_total', 'apache-exporter'), name: 'Requests', unit: 'reqps' },
    { title: 'CoreDNS queries', expr: rate('coredns_dns_requests_total', 'coredns'), name: 'Queries', unit: 'reqps' },
    {
      title: 'HAProxy HTTP responses',
      expr: rate('haproxy_frontend_http_responses_total', 'haproxy'),
      name: 'Responses',
      unit: 'reqps',
    },
    {
      title: 'NGINX virtual-host requests',
      expr: vtsRequests('nginx'),
      name: 'Requests',
      unit: 'reqps',
    },
    {
      title: 'Health-check NGINX virtual-host requests',
      expr: vtsRequests('nginx-health-traffic'),
      name: 'Requests',
      unit: 'reqps',
    },
    {
      title: 'NGINX peers with failing probes',
      queries: [
        { name: 'HTTP', color: '#0072B2', expr: unhealthy('') },
        { name: 'Stream', color: '#D55E00', expr: unhealthy('stream_') },
      ],
      unit: 'short',
    },
    {
      title: 'Vector events received from sources',
      expr: 'sum(rate(vector_component_received_events_total{' + jobs.selector('vector') + ',component_kind="source",component_type!="internal_metrics"}[5m]))',
      name: 'Events',
      unit: 'eps',
    },
    {
      title: 'Node Exporter collectors without a successful scrape',
      expr: 'sum((%s == bool 0) %s)' % [nodeCollectorSuccess, nodeReachable],
      name: 'Non-successful collectors',
      unit: 'short',
    },
    {
      title: 'Slowest successful Node Exporter collector',
      expr: 'max(node_scrape_collector_duration_seconds{' + jobs.selector('node-exporter') + '} and (%s == 1) %s)' % [nodeCollectorSuccess, nodeReachable],
      name: 'Collector duration',
      unit: 's',
    },
    {
      title: 'Vector events discarded unintentionally',
      expr: 'sum by (cluster, namespace, instance, component_id) (rate(vector_component_discarded_events_total{' + jobs.selector('vector') + ',intentional="false"}[5m]))',
      name: '{{cluster}} {{namespace}} {{instance}} {{component_id}}',
      unit: 'eps',
    },
  ],
  nodeTextfileError: '(node_textfile_scrape_error{' + jobs.selector('node-exporter') + '} == 1) ' + nodeReachable,
  vectorErrors: 'sum by (job, instance, component_id, cluster, namespace) (rate(vector_component_errors_total{' + jobs.selector('vector') + '}[5m]))',
}
