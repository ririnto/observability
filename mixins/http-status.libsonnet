local dashboard = import 'classic-timeseries.libsonnet';
local grafana = import 'grafana-alerts.libsonnet';
local jobs = import 'jobs.libsonnet';
local rule = import 'rule.libsonnet';
local record = 'target_status_class:http_responses:increase5m';
local adapter(source, metric, selector, label, suffix='[0-9]{2}', dimensions='job, cluster, namespace, instance') = {
  record: record,
  // Extract the first digit only after selecting valid, mutually exclusive codes/classes.
  expr: 'sum by (%s, status_class) (label_replace(increase(%s{%s,%s=~"[1-5]%s"}[5m]), "status_class", "${1}xx", "%s", "([1-5])%s"))' % [dimensions, metric, selector, label, suffix, label, suffix],
  labels: { observer: source },
};
local counts = [
  adapter('nginx', 'nginx_vts_server_requests_total', jobs.selectors(['nginx', 'nginx-health-traffic']) + ',host!="*"', 'code', 'xx'),
  adapter('haproxy', 'haproxy_frontend_http_responses_total', jobs.selector('haproxy'), 'code', 'xx', 'job, cluster, namespace, instance, proxy'),
  adapter('envoy', 'envoy_http_downstream_rq_xx', jobs.selector('envoy'), 'envoy_response_code_class', '', 'job, cluster, namespace, instance, envoy_http_conn_manager_prefix'),
  adapter('istio', 'istio_requests_total', jobs.selector('integrations/istio') + ',reporter="source",request_protocol=~"http|http2"', 'response_code', dimensions='job, cluster, destination_workload_namespace, destination_canonical_service'),
  adapter('kubernetes', 'apiserver_request_total', jobs.selector('kube-apiserver'), 'code'),
  adapter('spring', 'http_server_requests_seconds_count', jobs.selector('spring-actuator'), 'status', dimensions='job, cluster, namespace, instance, application_group, application_name'),
  adapter('nodejs', 'http_requests_total', jobs.selector('nodejs'), 'status_code'),
  adapter('apache', 'apache_http_responses_total', jobs.selector('apache-access'), 'status'),
  adapter('prometheus', 'prometheus_http_requests_total', jobs.selector('prometheus'), 'code'),
  adapter('alertmanager', 'alertmanager_http_request_duration_seconds_count', jobs.selector('alertmanager'), 'code'),
  adapter('grafana', 'grafana_http_request_duration_seconds_count', jobs.selector('grafana'), 'status_code'),
];
local total = 'sum without (status_class) (%s)' % record;
local numerator(code, extra='') = 'sum without (status_class) (%s{status_class="%s"%s})' % [record, code, extra];
local ratio(code) = '((%s or (0 * %s)) / (%s > 0))' % [numerator(code), total, total];
local groups = [{
  name: 'http-status',
  interval: '1m',
  rules: [
    local client = code == '4xx';
    // Spring already has a server-error rule with a provisioned UID.
    rule(
      if client then 'HttpClientErrorRatioHigh' else 'HttpServerErrorRatioHigh',
      '%s / (%s >= 20) > %s' % [numerator(code, if client then '' else ',observer!="spring"'), total, if client then '0.2' else '0.05'],
      '5m',
      'Sustained HTTP %s responses at {{ $labels.observer }}.' % code,
      if client then 'Inspect client requests, routing, authentication and rate limits.' else 'Inspect application failures and upstream availability.'
    ) { labels+: { status_class: code } }
    for code in ['4xx', '5xx']
  ],
}];
{
  'http-status-recording-rules.yaml': std.manifestYamlDoc({ groups: [{ name: 'http-response-counts', interval: '1m', rules: counts }] }) + '\n',
  'http-status-alert-rules.yaml': std.manifestYamlDoc({ groups: groups }) + '\n',
  'http-status-grafana-alerts.yaml': std.manifestYamlDoc(grafana(groups, 'HTTP responses', {
    HttpClientErrorRatioHigh: { panel: { dashboard: 'obs-http-responses', id: 3 } },
    HttpServerErrorRatioHigh: { panel: { dashboard: 'obs-http-responses', id: 4 } },
  })) + '\n',
  'platform-dashboards/http-responses.json': std.manifestJsonEx(dashboard('obs-http-responses', 'HTTP responses by observation point', [
    { title: 'Responses by HTTP class over five minutes', expr: record, unit: 'short' },
    { title: 'Response volume over five minutes', expr: total, unit: 'short' },
    { title: 'Client error ratio (4xx)', expr: ratio('4xx'), unit: 'percentunit' },
    { title: 'Server error ratio (5xx)', expr: ratio('5xx'), unit: 'percentunit' },
  ]), '  ') + '\n',
}
