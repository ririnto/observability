local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/nginx-vts-alert-rules.yaml']);

local dashboard = import '../../rendered/nginx-vts-dashboards/nginx-vts-enhanced.json';
local allPods(panelTitle, targetIndex) =
  local panel = [p for p in dashboard.panels if p.type == 'timeseries' && p.title == panelTitle][0];
  std.foldl(function(expr, pair) std.strReplace(expr, '$' + pair[0], pair[1]), [
    ['cluster', 'west'],
    ['namespace', '.*'],
    ['pod', '.*'],
    ['job', 'nginx'],
  ], panel.targets[targetIndex].expr);

ruleCase('All pods in the enhanced dashboard includes only pods of the selected VTS job', [
  ['nginx_vts_main_connections{cluster="west",job="nginx",namespace="edge",pod="proxy",status="active"}', '0x5'],
  ['nginx_vts_main_connections{cluster="west",job="other",namespace="app",pod="proxy",status="active"}', '2x5'],
  ['kube_pod_container_resource_limits{cluster="west",namespace="edge",pod="proxy",resource="cpu"}', '2x5'],
  ['kube_pod_container_resource_limits{cluster="west",namespace="app",pod="proxy",resource="cpu"}', '16x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="edge",pod="proxy"}', '0+60x5'],
  ['container_network_transmit_bytes_total{cluster="west",namespace="app",pod="proxy"}', '0+600x5'],
], [], [
  fixture.query(allPods('CPU Usage', 2), '5m', [['{}', 2]]),
  fixture.query(allPods('Transmit/Receive Bandwidth', 0), '5m', [['{pod="proxy"}', 1]]),
]) +

ruleCase('both severities distinguish jobs and clusters, wait five minutes, and recover', [
  ['nginx_vts_server_requests_total{job="nginx",cluster="west",host="site",code="2xx"}', '0+90x13'],
  ['nginx_vts_server_requests_total{job="nginx",cluster="west",host="site",code="4xx"}', '0+10x8 80x4'],
  ['nginx_vts_server_requests_total{job="nginx",cluster="east",host="site",code="5xx"}', '0+10x8 80x4'],
  ['nginx_vts_server_requests_total{job="nginx-health-traffic",cluster="east",host="site",code="3xx"}', '0+1000x13'],
  ['nginx_vts_server_requests_total{job="nginx",cluster="east",host="*",code="2xx"}', '0+1000x13'],
  ['nginx_vts_server_requests_total{job="nginx",cluster="west",host="site",code="total"}', '0+1000x13'],
], [
  fixture.alert('NginxVTSSuccessRateLow', '5m'),
  fixture.alert('NginxVTSSuccessRateLow', '6m', [
    fixture.firing({ job: 'nginx', cluster: 'east', severity: 'critical' }, 'NGINX VTS request success rate is low.', 'The NGINX VTS request success rate for nginx is 0%. Check 4xx and 5xx responses.'),
    fixture.firing({ job: 'nginx', cluster: 'east', severity: 'warning' }, 'NGINX VTS request success rate is low.', 'The NGINX VTS request success rate for nginx is 0%. Check 4xx and 5xx responses.'),
    fixture.firing({ job: 'nginx', cluster: 'west', severity: 'warning' }, 'NGINX VTS request success rate is low.', 'The NGINX VTS request success rate for nginx is 90%. Check 4xx and 5xx responses.'),
  ]),
  fixture.alert('NginxVTSSuccessRateLow', '13m'),
]) +

ruleCase('both thresholds are strict and idle targets stay quiet', [
  ['nginx_vts_server_requests_total{job="at-warning",host="site",code="2xx"}', '0+57x15'],
  ['nginx_vts_server_requests_total{job="at-warning",host="site",code="5xx"}', '0+3x15'],
  ['nginx_vts_server_requests_total{job="at-critical",host="site",code="2xx"}', '0+510x15'],
  ['nginx_vts_server_requests_total{job="at-critical",host="site",code="5xx"}', '0+90x15'],
  ['nginx_vts_server_requests_total{job="idle-nginx",host="site",code="5xx"}', '0x15'],
], [
  fixture.alert('NginxVTSSuccessRateLow', '15m', [fixture.firing({ job: 'at-critical', severity: 'warning' }, 'NGINX VTS request success rate is low.', 'The NGINX VTS request success rate for at-critical is 85%. Check 4xx and 5xx responses.')]),
])
