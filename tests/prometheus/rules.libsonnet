local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/prometheus-rules.yaml', '../../rendered/vector-rules.yaml', '../../rendered/kubernetes-recording-rules.yaml', '../../rendered/kubernetes-alert-rules.yaml']);

ruleCase('down scrape pages after five minutes and clears on recovery', [
  ['up{' + fixture.job('coredns') + ',instance="fixture"}', '0+0x5 1+0x2'],
  ['up{' + fixture.job('unmonitored') + ',instance="fixture"}', '0+0x8'],
], [
  fixture.alert('StaticTargetScrapeFailed', '4m'),
  fixture.alert('StaticTargetScrapeFailed', '5m', [fixture.firing({ instance: 'fixture', job: fixture.jobName('coredns'), severity: 'warning' }, 'Prometheus cannot scrape %s at fixture.' % fixture.jobName('coredns'), 'Check the target process, listener, scrape path, and network reachability.')]),
  fixture.alert('StaticTargetScrapeFailed', '7m'),
]) +

ruleCase('proxy configuration scrape failure is separate from the normal metrics scrape and backend health', [
  ['up{' + fixture.job('apache-exporter') + ',instance="fixture"}', '1x6'],
  ['apache_up{' + fixture.job('apache-exporter') + ',instance="fixture"}', '1x6'],
  ['up{' + fixture.job('apache-httpd-proxy-info') + ',instance="fixture"}', '0x5 1'],
  ['up{' + fixture.job('haproxy') + ',instance="fixture"}', '1x6'],
  ['up{' + fixture.job('haproxy-proxy-info') + ',instance="fixture"}', '0x5 1'],
  ['up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="fixture"}', '1x6'],
  ['up{' + fixture.job('nginx-proxy-info') + ',instance="fixture"}', '1x6'],
  ['up{' + fixture.job('nginx-exporter') + ',instance="fixture"}', '0x5 1'],
], [
  fixture.alert('StaticTargetScrapeFailed', '4m'),
  fixture.alert('StaticTargetScrapeFailed', '5m', [
    fixture.firing({ instance: 'fixture', job: fixture.jobName('haproxy-proxy-info'), severity: 'warning' }, 'Prometheus cannot scrape %s at fixture.' % fixture.jobName('haproxy-proxy-info'), 'Check the target process, listener, scrape path, and network reachability.'),
    fixture.firing({ instance: 'fixture', job: fixture.jobName('nginx-exporter'), severity: 'warning' }, 'Prometheus cannot scrape %s at fixture.' % fixture.jobName('nginx-exporter'), 'Check the target process, listener, scrape path, and network reachability.'),
    fixture.firing({ instance: 'fixture', job: fixture.jobName('apache-httpd-proxy-info'), severity: 'warning' }, 'Prometheus cannot scrape %s at fixture.' % fixture.jobName('apache-httpd-proxy-info'), 'Check the target process, listener, scrape path, and network reachability.'),
  ]),
  fixture.alert('ApacheStatusScrapeFailed', '5m'),
  fixture.alert('HAProxyBackendDown', '5m'),
  fixture.alert('StaticTargetScrapeFailed', '6m'),
]) +

ruleCase('Apache status failure is distinct from exporter scrape success', [
  ['up{' + fixture.job('apache-exporter') + ',instance="fixture"}', '1+0x6'],
  ['apache_up{' + fixture.job('apache-exporter') + ',instance="fixture"}', '0+0x6'],
], [
  fixture.alert('StaticTargetScrapeFailed', '6m'),
  fixture.alert('ApacheStatusScrapeFailed', '6m', [fixture.firing({ instance: 'fixture', job: fixture.jobName('apache-exporter'), severity: 'warning' }, 'The Apache exporter cannot read Apache status at fixture.', 'Check the configured scrape URI, mod_status access rules, and the Apache service.')]),
]) +

ruleCase('HAProxy alert preserves the affected backend and ignores zero-valued down series', [
  ['haproxy_backend_status{' + fixture.job('haproxy') + ',instance="fixture",proxy="unavailable",state="DOWN"}', '1x5 0'],
  ['haproxy_backend_status{' + fixture.job('haproxy') + ',instance="fixture",proxy="available",state="DOWN"}', '0+0x6'],
  ['proxy_connection_info{' + fixture.job('haproxy-proxy-info') + ',instance="fixture",proxy="haproxy",backend="unavailable",source="main",target="api",protocol="http"}', '_ _ 1 1 stale'],
], [
  fixture.alert('HAProxyBackendDown', '4m'),
  fixture.alert('HAProxyBackendDown', '5m', [fixture.firing({ instance: 'fixture', job: fixture.jobName('haproxy'), proxy: 'unavailable', state: 'DOWN', severity: 'warning' }, 'HAProxy backend unavailable is down at fixture.', 'Check server health and connectivity in the affected backend. See Configured proxy connections (/d/obs-proxy-connections) for associated listeners.')]),
  fixture.alert('HAProxyBackendDown', '6m'),
]) +

ruleCase('Node Exporter distinguishes a textfile error from a failed scrape', [
  ['up{' + fixture.job('node-exporter') + ',instance="fixture"}', '1+0x8'],
  ['node_textfile_scrape_error{' + fixture.job('node-exporter') + ',instance="fixture"}', '1+0x5 0+0x2'],
  ['up{' + fixture.job('node-exporter') + ',instance="unreachable"}', '0+0x8'],
  ['node_textfile_scrape_error{' + fixture.job('node-exporter') + ',instance="unreachable"}', '1+0x8'],
  ['up{' + fixture.job('other') + ',instance="different-job"}', '1+0x8'],
  ['node_textfile_scrape_error{' + fixture.job('other') + ',instance="different-job"}', '1+0x8'],
], [
  fixture.alert('NodeTextFileCollectorScrapeError', '5m', [fixture.firing({ instance: 'fixture', job: fixture.jobName('node-exporter'), severity: 'warning' }, 'Node Exporter could not read textfile metrics at fixture.', 'Check the configured textfile directories, permissions, and Prometheus format of the metric files.')]),
  fixture.alert('StaticTargetScrapeFailed', '5m', [fixture.firing({ instance: 'unreachable', job: fixture.jobName('node-exporter'), severity: 'warning' }, 'Prometheus cannot scrape %s at unreachable.' % fixture.jobName('node-exporter'), 'Check the target process, listener, scrape path, and network reachability.')]),
]) +

ruleCase('Node Exporter checks reachability in the cluster reporting a textfile error', [
  ['up{' + fixture.job('node-exporter') + ',instance="shared",cluster="east"}', '1+0x5'],
  ['up{' + fixture.job('node-exporter') + ',instance="shared",cluster="west"}', '0+0x5'],
  ['node_textfile_scrape_error{' + fixture.job('node-exporter') + ',instance="shared",cluster="east"}', '1+0x5'],
  ['node_textfile_scrape_error{' + fixture.job('node-exporter') + ',instance="shared",cluster="west"}', '1+0x5'],
], [
  fixture.alert('NodeTextFileCollectorScrapeError', '5m', [fixture.firing({ cluster: 'east', instance: 'shared', job: fixture.jobName('node-exporter'), severity: 'warning' }, 'Node Exporter could not read textfile metrics at shared.', 'Check the configured textfile directories, permissions, and Prometheus format of the metric files.')]),
]) +

ruleCase('Vector distinguishes lost events from intentional filtering and counter resets', [
  ['vector_component_discarded_events_total{' + fixture.job('vector') + ',instance="one",component_id="sink",intentional="false"}', '4 4 5 0 0x6'],
  ['vector_component_discarded_events_total{' + fixture.job('vector') + ',instance="one",component_id="filter",intentional="true"}', '0+10x10'],
], [
  fixture.alert('VectorUnintentionalEventLoss', '1m'),
  fixture.alert('VectorUnintentionalEventLoss', '2m', [fixture.firing({ job: fixture.jobName('vector'), instance: 'one', component_id: 'sink', severity: 'warning' }, 'Vector discarded events unexpectedly.', 'Inspect the affected component, sink capacity and error logs to determine which events were lost.')]),
  fixture.alert('VectorUnintentionalEventLoss', '7m'),
]) +

ruleCase('Vector alerts for affected components with or without a cluster and clears on recovery', [
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-a",component_id="ingest",error_type="request_failed"}', '0+1x11 11+0x5'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-b",component_id="ingest"}', '0+0x17'],
  ['vector_component_errors_total{' + fixture.job('other') + ',instance="vector-a",component_id="ingest"}', '0+1x17'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-a",component_id="ingest",cluster="east"}', '0+1x11 11+0x5'],
], [
  fixture.alert('VectorComponentErrors', '10m'),
] + [
  fixture.alert('VectorComponentErrors', time, [
    fixture.firing({ job: fixture.jobName('vector'), instance: 'vector-a', component_id: 'ingest', severity: 'warning' }, 'Vector records sustained component errors.', 'Inspect the error type, component logs, and pipeline inputs before enabling notifications.'),
    fixture.firing({ job: fixture.jobName('vector'), instance: 'vector-a', component_id: 'ingest', cluster: 'east', severity: 'warning' }, 'Vector records sustained component errors.', 'Inspect the error type, component logs, and pipeline inputs before enabling notifications.'),
  ])
  for time in ['11m', '15m']
] + [
  fixture.alert('VectorComponentErrors', '16m'),
]) +

ruleCase('Vector stays quiet when short error bursts alternate across instances, components, or clusters', [
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-a",component_id="ingest"}', '0 1+0x7 2+0x7'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-b",component_id="ingest"}', '0+0x4 1+0x7 2+0x3'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-a",component_id="forward"}', '0+0x4 1+0x7 2+0x3'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-c",component_id="ingest",cluster="east"}', '0 1+0x7 2+0x7'],
  ['vector_component_errors_total{' + fixture.job('vector') + ',instance="vector-c",component_id="ingest",cluster="west"}', '0+0x4 1+0x7 2+0x3'],
], [
  fixture.alert('VectorComponentErrors', '11m'),
  fixture.alert('VectorComponentErrors', '15m'),
]) +

ruleCase('Kubernetes reports a crash looping container after fifteen minutes and clears on recovery', [
  ['kube_pod_container_status_waiting_reason{' + fixture.job('kube-state-metrics') + ',reason="CrashLoopBackOff",namespace="demo",pod="web",container="server"}', '1+0x15 0+0x5'],
], [
  fixture.alert('KubePodCrashLooping', '14m'),
] + [
  fixture.alert('KubePodCrashLooping', time, [fixture.firing({ container: 'server', job: fixture.jobName('kube-state-metrics'), namespace: 'demo', pod: 'web', reason: 'CrashLoopBackOff', severity: 'warning' }, 'Pod is crash looping.', 'Pod demo/web (server) is in waiting state (reason: "CrashLoopBackOff").', { runbook_url: 'https://github.com/kubernetes-monitoring/kubernetes-mixin/tree/master/runbook.md#alert-name-kubepodcrashlooping' })])
  for time in ['15m', '20m']
] + [
  fixture.alert('KubePodCrashLooping', '21m'),
]) +

ruleCase('API server hourly request counts retain each upstream status class and verb', [
  ['apiserver_request_total{' + fixture.job('kube-apiserver') + ',cluster="demo",code="200",verb="GET"}', '0+1x60'],
  ['apiserver_request_total{' + fixture.job('kube-apiserver') + ',cluster="demo",code="302",verb="GET"}', '0+2x60'],
  ['apiserver_request_total{' + fixture.job('kube-apiserver') + ',cluster="demo",code="404",verb="POST"}', '0+3x60'],
  ['apiserver_request_total{' + fixture.job('kube-apiserver') + ',cluster="demo",code="503",verb="POST"}', '0+4x60'],
  ['apiserver_request_total{' + fixture.job('kube-apiserver') + ',cluster="demo",code="101",verb="GET"}', '0+5x60'],
  ['apiserver_request_total{' + fixture.job('other') + ',cluster="demo",code="200",verb="GET"}', '0+6x60'],
], [
], queries=[
  fixture.query('code_verb:apiserver_request_total:increase1h', '1h', [
    ['code_verb:apiserver_request_total:increase1h{cluster="demo",code="200",verb="GET"}', 60],
    ['code_verb:apiserver_request_total:increase1h{cluster="demo",code="302",verb="GET"}', 120],
    ['code_verb:apiserver_request_total:increase1h{cluster="demo",code="404",verb="POST"}', 180],
    ['code_verb:apiserver_request_total:increase1h{cluster="demo",code="503",verb="POST"}', 240],
  ]),
])
