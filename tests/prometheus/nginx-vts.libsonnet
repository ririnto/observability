local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/nginx-vts-alert-rules.yaml']);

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
