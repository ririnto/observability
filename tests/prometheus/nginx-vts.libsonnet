local fixture = import 'fixture.libsonnet';
local description(job, rate) = 'The NGINX VTS request success rate for %s is %s%%. Check 4xx and 5xx responses.' % [fixture.jobName(job), rate];
local ruleCase = fixture.buildRuleCase(['../../rendered/nginx-vts-alert-rules.yaml']);

local dashboard = import '../../rendered/nginx-vts-dashboards/nginx-vts-enhanced.json';
local allPods(panelTitle, targetIndex) =
  local panel = [p for p in dashboard.panels if p.type == 'timeseries' && p.title == panelTitle][0];
  std.foldl(function(expr, pair) std.strReplace(expr, '$' + pair[0], pair[1]), [
    ['cluster', 'west'],
    ['namespace', '.*'],
    ['pod', '.*'],
    ['job', fixture.jobRegex('nginx')],
    ['upstream', '(api|admin)'],
  ], panel.targets[targetIndex].expr);

ruleCase('All pods in the enhanced dashboard includes only pods of the selected VTS job', [
  ['nginx_vts_main_connections{cluster="west",' + fixture.job('nginx') + ',namespace="edge",pod="proxy",status="active"}', '0x5'],
  ['nginx_vts_main_connections{cluster="west",' + fixture.job('other') + ',namespace="app",pod="proxy",status="active"}', '2x5'],
  ['kube_pod_container_resource_limits{cluster="west",namespace="edge",pod="proxy",resource="cpu"}', '2x5'],
  ['kube_pod_container_resource_limits{cluster="west",namespace="app",pod="proxy",resource="cpu"}', '16x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="edge",pod="proxy"}', '0+60x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="app",pod="proxy"}', '0+600x5'],
], [], [
  fixture.query(allPods('CPU Usage', 2), '5m', [['{}', 2]]),
  fixture.query(allPods('Transmit/Receive Bandwidth', 0), '5m', [['{namespace="edge",pod="proxy"}', 1]]),
]) +

ruleCase('network panels distinguish equal pod names across selected namespaces', [
  ['nginx_vts_main_connections{cluster="west",' + fixture.job('nginx') + ',namespace="edge",pod="proxy",status="active"}', '1x5'],
  ['nginx_vts_main_connections{cluster="west",' + fixture.job('nginx') + ',namespace="app",pod="proxy",status="active"}', '1x5'],
  ['nginx_vts_main_connections{cluster="west",' + fixture.job('other') + ',namespace="unselected",pod="proxy",status="active"}', '1x5'],
  ['nginx_vts_main_connections{cluster="east",' + fixture.job('nginx') + ',namespace="edge",pod="proxy",status="active"}', '1x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="edge",pod="proxy"}', '0+60x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="app",pod="proxy"}', '0+600x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="unselected",pod="proxy"}', '0+6000x5'],
  ['container_network_transmit_bytes_total{cluster="east",namespace="edge",pod="proxy"}', '0+60000x5'],
  ['container_network_receive_bytes_total{cluster="west",namespace="edge",pod="proxy"}', '0+120x5'],
  ['container_network_receive_bytes_total{cluster="west",namespace="app",pod="proxy"}', '0+1200x5'],
  ['container_network_transmit_packets_dropped_total{cluster="west",namespace="edge",pod="proxy"}', '0+180x5'],
  ['container_network_transmit_packets_dropped_total{cluster="west",namespace="app",pod="proxy"}', '0+1800x5'],
  ['container_network_receive_packets_dropped_total{cluster="west",namespace="edge",pod="proxy"}', '0+240x5'],
  ['container_network_receive_packets_dropped_total{cluster="west",namespace="app",pod="proxy"}', '0+2400x5'],
], [], [
  fixture.query(allPods('Transmit/Receive Bandwidth', 0), '5m', [['{namespace="edge",pod="proxy"}', 1], ['{namespace="app",pod="proxy"}', 10]]),
  fixture.query(allPods('Transmit/Receive Bandwidth', 1), '5m', [['{namespace="edge",pod="proxy"}', 2], ['{namespace="app",pod="proxy"}', 20]]),
  fixture.query(allPods('Transmit/Receive Drops', 0), '5m', [['{namespace="edge",pod="proxy"}', 3], ['{namespace="app",pod="proxy"}', 30]]),
  fixture.query(allPods('Transmit/Receive Drops', 1), '5m', [['{namespace="edge",pod="proxy"}', 4], ['{namespace="app",pod="proxy"}', 40]]),
]) +

(local response = 'nginx_vts_upstream_response_seconds{';
 local backend = ',backend="10.0.0.10:8080"';
 local west = fixture.job('nginx') + ',cluster="west",namespace="edge"' + backend;
 local apiA = response + west + ',pod="proxy-a",instance="proxy-a:80",upstream="api"}';
 local apiB = response + west + ',pod="proxy-b",instance="proxy-b:80",upstream="api"}';
 local adminA = response + west + ',pod="proxy-a",instance="proxy-a:80",upstream="admin"}';
 ruleCase('backend latency preserves separate gauges across proxies and upstreams', [
   [apiA, '0.125x5'],
   [apiB, '0.25x5'],
   [adminA, '0.5x5'],
   [response + fixture.job('nginx') + ',cluster="east",namespace="edge",pod="proxy-a",instance="proxy-a:80",upstream="api"' + backend + '}', '2x5'],
   [response + fixture.job('other') + ',cluster="west",namespace="edge",pod="proxy-a",instance="proxy-a:80",upstream="api"' + backend + '}', '4x5'],
   [response + west + ',pod="proxy-a",instance="proxy-a:80",upstream="metrics"}', '8x5'],
 ], [], [
   fixture.query(allPods('Upstream Backend Response', 0), '5m', [[apiA, 0.125], [apiB, 0.25], [adminA, 0.5]]),
 ])) +

ruleCase('both severities distinguish jobs and clusters, wait five minutes, and recover', [
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',cluster="west",host="site",code="2xx"}', '0+90x13'],
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',cluster="west",host="site",code="4xx"}', '0+10x8 80x4'],
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',cluster="east",host="site",code="5xx"}', '0+10x8 80x4'],
  ['nginx_vts_server_requests_total{' + fixture.job('nginx-health-traffic') + ',cluster="east",host="site",code="3xx"}', '0+1000x13'],
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',cluster="east",host="*",code="2xx"}', '0+1000x13'],
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',cluster="west",host="site",code="total"}', '0+1000x13'],
], [
  fixture.alert('NginxVTSSuccessRateLow', '5m'),
  fixture.alert('NginxVTSSuccessRateLow', '6m', [
    fixture.firing({ job: fixture.jobName('nginx'), cluster: 'east', severity: 'critical' }, 'NGINX VTS request success rate is low.', description('nginx', 0)),
    fixture.firing({ job: fixture.jobName('nginx'), cluster: 'east', severity: 'warning' }, 'NGINX VTS request success rate is low.', description('nginx', 0)),
    fixture.firing({ job: fixture.jobName('nginx'), cluster: 'west', severity: 'warning' }, 'NGINX VTS request success rate is low.', description('nginx', 90)),
  ]),
  fixture.alert('NginxVTSSuccessRateLow', '13m'),
]) +

ruleCase('both thresholds are strict and idle targets stay quiet', [
  ['nginx_vts_server_requests_total{' + fixture.job('at-warning') + ',host="site",code="2xx"}', '0+57x15'],
  ['nginx_vts_server_requests_total{' + fixture.job('at-warning') + ',host="site",code="5xx"}', '0+3x15'],
  ['nginx_vts_server_requests_total{' + fixture.job('at-critical') + ',host="site",code="2xx"}', '0+510x15'],
  ['nginx_vts_server_requests_total{' + fixture.job('at-critical') + ',host="site",code="5xx"}', '0+90x15'],
  ['nginx_vts_server_requests_total{' + fixture.job('idle-nginx') + ',host="site",code="5xx"}', '0x15'],
], [
  fixture.alert('NginxVTSSuccessRateLow', '15m', [fixture.firing({ job: fixture.jobName('at-critical'), severity: 'warning' }, 'NGINX VTS request success rate is low.', description('at-critical', 85))]),
])
