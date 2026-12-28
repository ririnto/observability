local jobs = import '../../mixins/jobs.libsonnet';
local fixture = import 'fixture.libsonnet';
local labels(fields) = '{' + std.join(',', [key + '=' + std.escapeStringJson(fields[key]) for key in std.objectFields(fields)]) + '}';
local sample(metric, job, fields, values) = [metric + labels(fields { job: job }), values];
local configured(metric, key, fields, values) = sample(metric, jobs.names[key], fields, values);
local decoy(metric, fields, values) = sample(metric, fixture.jobName('outside-configured-jobs'), fields, values);
local countFiring(alert, by, time, expected) =
  fixture.query('count by (%s) (ALERTS{alertname="%s",alertstate="firing"})' % [by, alert], time, expected);
local dns = std.parseJson(importstr '../../rendered/coredns-dashboards/coredns.json');
local dnsExpr = std.strReplace([panel.targets[0].expr for panel in dns.panels if panel.title == 'DNS responses'][0], '${instance:regex}', '.+');
local istio = std.parseJson(importstr '../../rendered/istio-dashboards/istio-request-paths.json');
local istioExpr = std.foldl(
  function(query, replacement) std.strReplace(query, replacement[0], replacement[1]),
  [['$protocol', 'http'], ['$cluster', 'east'], ['$namespace', 'orders'], ['${rank}', 'errors']],
  [panel.targets[0].expr for panel in istio.panels if panel.id == 3][0]
);
local route = {
  cluster: 'east',
  reporter: 'source',
  request_protocol: 'http',
  source_workload_namespace: 'shop',
  source_canonical_service: 'web',
  destination_workload_namespace: 'orders',
  destination_canonical_service: 'api',
};
local ruleFiles = [
  '../../rendered/coredns-alert-rules.yaml',
  '../../rendered/node-exporter-alert-rules.yaml',
  '../../rendered/kubernetes-alert-rules.yaml',
  '../../rendered/istio-alert-rules.yaml',
  '../../rendered/prometheus-rules.yaml',
  '../../rendered/platform-alert-rules.yaml',
  '../../rendered/http-status-recording-rules.yaml',
  '../../rendered/jvm-pool-recording-rules.yaml',
];
fixture.buildRuleCase(ruleFiles)('configured exporter jobs select alerts and dashboard values without admitting unrelated jobs', [
  configured('coredns_dns_responses_total', 'coredns', { instance: 'dns', rcode: 'SERVFAIL' }, '0+60x20'),
  configured('coredns_dns_responses_total', 'coredns', { instance: 'dns', rcode: 'NOERROR' }, '0+60x20'),
  decoy('coredns_dns_responses_total', { instance: 'other-dns', rcode: 'SERVFAIL' }, '0+6000x20'),
  configured('node_filefd_allocated', 'node-exporter', { instance: 'node' }, '95x20'),
  configured('node_filefd_maximum', 'node-exporter', { instance: 'node' }, '100x20'),
  decoy('node_filefd_allocated', { instance: 'other-node' }, '95x20'),
  decoy('node_filefd_maximum', { instance: 'other-node' }, '100x20'),
  configured('rest_client_requests_total', 'kube-apiserver', { cluster: 'east', instance: 'api', code: '500' }, '0+60x20'),
  configured('rest_client_requests_total', 'kube-apiserver', { cluster: 'east', instance: 'api', code: '200' }, '0+60x20'),
  decoy('rest_client_requests_total', { cluster: 'east', instance: 'other-api', code: '500' }, '0+6000x20'),
  configured('kube_pod_container_status_waiting_reason', 'kube-state-metrics', { cluster: 'east', namespace: 'shop', pod: 'web', container: 'web', reason: 'CrashLoopBackOff' }, '1x20'),
  decoy('kube_pod_container_status_waiting_reason', { cluster: 'east', namespace: 'shop', pod: 'other', container: 'web', reason: 'CrashLoopBackOff' }, '1x20'),
  configured('kubernetes_build_info', 'kube-apiserver', { cluster: 'clean', git_version: 'v1.30.0' }, '1x20'),
  configured('kubernetes_build_info', 'kube-scheduler', { cluster: 'clean', git_version: 'v1.30.0' }, '1x20'),
  configured('kubernetes_build_info', 'coredns', { cluster: 'clean', git_version: 'v9.1.0' }, '1x20'),
  configured('kubernetes_build_info', 'kube-dns', { cluster: 'clean', git_version: 'v9.2.0' }, '1x20'),
  configured('kubernetes_build_info', 'kube-apiserver', { cluster: 'mixed', git_version: 'v1.30.0' }, '1x20'),
  configured('kubernetes_build_info', 'kube-scheduler', { cluster: 'mixed', git_version: 'v1.31.0' }, '1x20'),
  configured('istio_requests_total', 'integrations/istio', route { response_code: '503' }, '0+60x20'),
  configured('istio_requests_total', 'integrations/istio', route { response_code: '200' }, '0+60x20'),
  decoy('istio_requests_total', route { source_canonical_service: 'other', response_code: '503' }, '0+6000x20'),
], [], [
  countFiring('CoreDNSErrorsHigh', 'job', '11m', [[labels({ job: jobs.names.coredns }), 2]]),
  countFiring('NodeFileDescriptorLimit', 'job', '16m', [[labels({ job: jobs.names['node-exporter'] }), 2]]),
  countFiring('KubeClientErrors', 'job', '16m', [[labels({ job: jobs.names['kube-apiserver'] }), 1]]),
  countFiring('KubePodCrashLooping', 'job', '16m', [[labels({ job: jobs.names['kube-state-metrics'] }), 1]]),
  countFiring('KubeVersionMismatch', 'cluster', '16m', [[labels({ cluster: 'mixed' }), 1]]),
  countFiring('IstioHighHTTPRequestErrorsCritical', 'job', '6m', [[labels({ job: jobs.names['integrations/istio'] }), 1]]),
  fixture.query(dnsExpr, '6m', [[labels({ rcode: 'NOERROR' }), 1], [labels({ rcode: 'SERVFAIL' }), 1]]),
  fixture.query(istioExpr, '6m', [['{}', 1]]),
])

+ (
  local topology = std.parseJson(importstr '../../rendered/platform-dashboards/proxy-connections.json');
  local platform = std.parseJson(importstr '../../rendered/platform-dashboards/platform-health.json');
  local countPanel(dashboard, index) = 'count by (job) (%s)' % dashboard.panels[index].targets[0].expr;
  local protocol = std.strReplace([panel.targets[0].expr for panel in platform.panels if panel.title == 'HAProxy TLS and HTTP/2 protocol errors per second'][0], '$__range', '5m');
  local backend = { instance: 'edge', cluster: 'east', namespace: 'shop' };
  local edge = backend { proxy: 'haproxy', source: 'main', target: 'api', backend: 'be_api', frontend: 'fe_main', protocol: 'http' };
  local pool = { instance: 'jvm', cluster: 'east', namespace: 'shop' };
  fixture.buildRuleCase(ruleFiles)('configured jobs retain scrape alerts, response counts, JVM precedence and proxy diagnostics', [
    configured('up', 'haproxy', { instance: 'down' }, '0x8'),
    configured('up', 'prometheus', { instance: 'down' }, '0x8'),
    decoy('up', { instance: 'outside' }, '0x8'),
    configured('haproxy_frontend_http_responses_total', 'haproxy', backend { proxy: 'fe_main', code: '2xx' }, '0+60x8'),
    decoy('haproxy_frontend_http_responses_total', backend { proxy: 'fe_main', code: '2xx' }, '0+6000x8'),
    configured('jvm_memory_used_bytes', 'spring-actuator', pool { id: 'Heap' }, '10x8'),
    configured('jvm_memory_pool_used_bytes', 'jvm-exporter', pool { pool: 'Heap' }, '20x8'),
    configured('jvm_memory_pool_used_bytes', 'jvm-exporter', pool { pool: 'Other' }, '30x8'),
    decoy('jvm_memory_used_bytes', pool { id: 'Outside' }, '99x8'),
    configured('proxy_connection_info', 'haproxy-proxy-info', edge, '1x8'),
    decoy('proxy_connection_info', edge { source: 'outside' }, '1x8'),
    configured('haproxy_backend_status', 'haproxy', backend { proxy: 'be_api', state: 'DOWN' }, '1x8'),
    decoy('haproxy_backend_status', backend { proxy: 'be_outside', state: 'DOWN' }, '1x8'),
    configured('haproxy_frontend_ssl_failed_handshake', 'haproxy', backend { proxy: 'fe_main', mod: 'ssl' }, '0+60x8'),
    decoy('haproxy_frontend_ssl_failed_handshake', backend { proxy: 'fe_outside', mod: 'ssl' }, '0+600x8'),
  ], [], [
    countFiring('StaticTargetScrapeFailed', 'job', '6m', [[labels({ job: jobs.names.haproxy }), 1]]),
    countFiring('PlatformTargetScrapeFailed', 'job', '6m', [[labels({ job: jobs.names.prometheus }), 1]]),
    fixture.query('sum by (job) (target_status_class:http_responses:increase5m{observer="haproxy"})', '6m', [[labels({ job: jobs.names.haproxy }), 300]]),
    fixture.query('sum by (id) (target_jvm_memory_pool:used_bytes)', '6m', [[labels({ id: 'Heap' }), 10], [labels({ id: 'Other' }), 30]]),
    fixture.query(countPanel(topology, 0), '6m', [[labels({ job: jobs.names['haproxy-proxy-info'] }), 1]]),
    fixture.query(countPanel(topology, 1), '6m', [[labels({ job: jobs.names['haproxy-proxy-info'] }), 1]]),
    fixture.query('sum by (job) (%s)' % protocol, '6m', [[labels({ job: jobs.names.haproxy }), 1]]),
  ])
)
