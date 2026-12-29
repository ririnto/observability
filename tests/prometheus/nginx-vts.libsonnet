local fixture = import 'fixture.libsonnet';
local description(job, rate) = 'The NGINX VTS request success rate for %s is %s%%. Check 4xx and 5xx responses.' % [fixture.jobName(job), rate];
local ruleCase = fixture.buildRuleCase(['../../rendered/nginx-vts-alert-rules.yaml']);

local dashboard = import '../../rendered/nginx-vts-dashboards/nginx-vts-enhanced.json';
local allPods(panelTitle, targetIndex, job=fixture.jobRegex('nginx'), cluster='west', source=dashboard) =
  local panel = [p for p in source.panels if p.type == 'timeseries' && p.title == panelTitle][0];
  std.foldl(function(expr, pair) std.strReplace(expr, '$' + pair[0], pair[1]), [
    ['cluster', cluster],
    ['namespace', '.*'],
    ['pod', '.*'],
    ['job', job],
    ['host', '.*'],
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
  fixture.query(allPods('Transmit/Receive Bandwidth', 0), '5m', [['{cluster="west",namespace="edge",pod="proxy"}', 1]]),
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
  fixture.query(allPods('Transmit/Receive Bandwidth', 0, cluster='.*'), '5m', [
    ['{cluster="west",namespace="edge",pod="proxy"}', 1],
    ['{cluster="west",namespace="app",pod="proxy"}', 10],
    ['{cluster="east",namespace="edge",pod="proxy"}', 1000],
  ]),
  fixture.query(allPods('Transmit/Receive Bandwidth', 1), '5m', [['{cluster="west",namespace="edge",pod="proxy"}', 2], ['{cluster="west",namespace="app",pod="proxy"}', 20]]),
  fixture.query(allPods('Transmit/Receive Drops', 0), '5m', [['{cluster="west",namespace="edge",pod="proxy"}', 3], ['{cluster="west",namespace="app",pod="proxy"}', 30]]),
  fixture.query(allPods('Transmit/Receive Drops', 1), '5m', [['{cluster="west",namespace="edge",pod="proxy"}', 4], ['{cluster="west",namespace="app",pod="proxy"}', 40]]),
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
]) +

(local base = import '../../rendered/nginx-vts-dashboards/nginx-vts.json';
 local query(panel, time, samples, cluster='.*') = fixture.query(allPods(panel, 0, '.*', cluster, base), time, samples);
 local a = ',cluster="west",namespace="edge",instance="proxy.example.org:8080"';
 local b = ',cluster="west",namespace="edge",instance="exporter-b:9113",nginx_instance="proxy.example.org:8081"';
 local same = ',cluster="west",namespace="edge",instance="exporter-a:9113",nginx_instance="proxy.example.org:8080"';
 local east = ',cluster="east",namespace="edge",instance="proxy.example.org:8080"';
 local other = ',cluster="west",namespace="app",instance="proxy.example.org:8080"';
 local ipv6 = ',cluster="west",namespace="edge",instance="[2001:db8::1]:8080"';
 local ipv4 = ',cluster="west",namespace="edge",instance="192.0.2.2:8080"';
 local alias = ',cluster="west",namespace="edge",instance="192.0.2.3:8080",nginx_target_host="real-proxy.example.org"';
 local vts(status, labels=a, job='vts-other-job') = 'nginx_vts_main_connections{%s,status="%s"%s}' % [fixture.job(job), status, labels];
 local exporter(metric, labels) = 'nginx_%s{%s%s}' % [metric, fixture.job('exporter-other-job'), labels];
 local edgeA = 'cluster="west",namespace="edge",instance="proxy.example.org:8080"';
 local edgeB = 'cluster="west",namespace="edge",instance="proxy.example.org:8081"';
 local host = '{cluster="west",namespace="edge",nginx_host="proxy.example.org"}';
 ruleCase('common panels prefer live VTS per process before adding requests on the same machine', [
   [vts('requests'), '0+180x5 stale _ 1440+180x4'],
   [vts('requests', job='duplicate-vts'), '0+180x5 stale _ 1440+180x4'],
   [vts('active'), '0x5 stale _ 0x3'],
   [vts('waiting'), '2x5 stale _ 2x3'],
   [exporter('http_requests_total', same), '0+180x5 1140+240x6'],
   [exporter('connections_active', same), '40x11'],
   [exporter('connections_reading', same), '2x11'],
   [exporter('up', same), '1x11'],
   [exporter('http_requests_total', b), '0+300x11'],
   [exporter('connections_active', b), '7x11'],
   [exporter('up', b), '1x11'],
   [exporter('http_requests_total', other), '0+660x11'],
   [exporter('http_requests_total', east), '0+780x11'],
   [vts('requests', ipv6), '0+120x11'],
   [vts('requests', ipv4), '0+60x11'],
   [vts('requests', alias), '0+60x11'],
   ['nginx_vts_server_requests_total{cluster="west",namespace="edge",instance="proxy.example.org:8080",host="shop",code="2xx"}', '0+60x11'],
   ['nginx_vts_server_requests_total{cluster="west",namespace="edge",instance="proxy.example.org:8080",host="*",code="2xx"}', '0+60x11'],
   ['nginx_vts_server_requests_total{cluster="west",namespace="edge",instance="proxy.example.org:8080",host="shop",code="total"}', '0+60x11'],
 ], [], [
   query('Server Requests', '5m', [['{code="2xx"}', 1]]),
   query('Server Connections', '5m', [
     ['{' + edgeA + ',status="active"}', 0],
     ['{' + edgeA + ',status="reading"}', 2],
     ['{' + edgeA + ',status="waiting"}', 2],
     ['{' + edgeB + ',status="active"}', 7],
   ]),
   query('Server Connections', '6m', [
     ['{' + edgeA + ',status="active"}', 40],
     ['{' + edgeA + ',status="reading"}', 2],
     ['{' + edgeB + ',status="active"}', 7],
   ]),
   query('NGINX status', '5m', [['{' + edgeA + '}', 1], ['{' + edgeB + '}', 1]]),
   query('Requests by host', '5m', [
     [host, 8],
     ['{cluster="east",namespace="edge",nginx_host="proxy.example.org"}', 13],
     ['{cluster="west",namespace="app",nginx_host="proxy.example.org"}', 11],
     ['{cluster="west",namespace="edge",nginx_host="2001:db8::1"}', 2],
     ['{cluster="west",namespace="edge",nginx_host="192.0.2.2"}', 1],
     ['{cluster="west",namespace="edge",nginx_host="real-proxy.example.org"}', 1],
   ]),
   query('Requests by host', '7m', [
     [host, 8.4],
     ['{cluster="west",namespace="app",nginx_host="proxy.example.org"}', 11],
     ['{cluster="west",namespace="edge",nginx_host="2001:db8::1"}', 2],
     ['{cluster="west",namespace="edge",nginx_host="192.0.2.2"}', 1],
     ['{cluster="west",namespace="edge",nginx_host="real-proxy.example.org"}', 1],
   ], 'west'),
   query('Total requests', '12m', [
     ['{' + edgeA + '}', 3],
     ['{' + edgeB + '}', 5],
     ['{cluster="west",namespace="app",instance="proxy.example.org:8080"}', 11],
     ['{cluster="west",namespace="edge",instance="[2001:db8::1]:8080"}', 2],
     ['{cluster="west",namespace="edge",instance="192.0.2.2:8080"}', 1],
     ['{cluster="west",namespace="edge",instance="192.0.2.3:8080"}', 1],
   ], 'west'),
 ])) +

(local status(metric, instance) = 'nginx_%s{%s,instance="%s",cluster="west"}' % [metric, fixture.job('custom-exporter'), instance];
 local broken = { severity: 'warning', cluster: 'west', instance: 'broken:9113' };
 local dropped = { severity: 'warning', cluster: 'west', instance: 'busy:8080' };
 ruleCase('exporter-only targets alert on stub_status and drops but have no VTS data', [
   [status('up', 'broken:9113'), '0x5 1x7'],
   [status('up', 'busy:9113'), '1x13'],
   ['nginx_connections_accepted{job="custom-exporter",cluster="west",instance="busy:9113",nginx_instance="busy:8080"}', '0+60x7 420x5'],
   ['nginx_connections_handled{job="custom-exporter",cluster="west",instance="busy:9113",nginx_instance="busy:8080"}', '0+30x7 210x5'],
   [status('connections_active', 'busy:9113'), '3x13'],
   [status('http_requests_total', 'busy:9113'), '0+60x13'],
 ], [
   fixture.alert('NginxStubStatusScrapeFailed', '4m'),
   fixture.alert('NginxStubStatusScrapeFailed', '5m', [
     fixture.firing(broken, 'The NGINX exporter cannot read status for broken:9113.', 'Check the stub_status endpoint, the exporter scrape URI and access rules.'),
   ]),
   fixture.alert('NginxStubStatusScrapeFailed', '6m'),
   fixture.alert('NginxConnectionsDropped', '5m'),
   fixture.alert('NginxConnectionsDropped', '6m', [
     fixture.firing(dropped, 'NGINX is dropping accepted connections at busy:8080.', 'Check worker_connections, open-file limits and NGINX error logs.'),
   ]),
   fixture.alert('NginxConnectionsDropped', '13m'),
   fixture.alert('NginxVTSSuccessRateLow', '6m'),
   fixture.alert('NginxVTSHostErrorsHigh', '6m'),
   fixture.alert('NginxVTSUpstreamBackendErrorsHigh', '6m'),
 ], [
   fixture.query(allPods('Total requests', 0, '.*'), '6m', [['{cluster="west",instance="busy:9113"}', 1]]),
   fixture.query(allPods('Server Requests', 0, '.*'), '6m', []),
   fixture.query(allPods('Server Bytes', 0, '.*'), '6m', []),
   fixture.query(allPods('Upstream Requests', 0, '.*'), '6m', []),
   fixture.query(allPods('Upstream Backend Response', 0, '.*'), '6m', []),
 ])) +

(local native(metric, instance) = 'nginx_vts_main_connections{job="custom-native",instance="%s",status="%s"}' % [instance, metric];
 local official(metric, instance) = 'nginx_%s{job="custom-exporter",instance="proxy:9113",nginx_instance="%s"}' % [metric, instance];
 ruleCase('VTS-only drops fire and status or drops use exporter evidence when paired VTS goes stale', [
   [native('accepted', 'native:80'), '0+60x13'],
   [native('handled', 'native:80'), '0+30x13'],
   [native('active', 'paired:80'), '0x6 stale'],
   [native('accepted', 'fallback:80'), '0+60x6 stale'],
   [native('handled', 'fallback:80'), '0+60x6 stale'],
   [official('up', 'paired:80'), '0x13'],
   [official('up', 'fallback:80'), '1x13'],
   [official('connections_accepted', 'fallback:80'), '0+60x13'],
   [official('connections_handled', 'fallback:80'), '0+30x13'],
 ], [
   fixture.alert('NginxConnectionsDropped', '6m', [
     fixture.firing({ severity: 'warning', instance: 'native:80' }, 'NGINX is dropping accepted connections at native:80.', 'Check worker_connections, open-file limits and NGINX error logs.'),
   ]),
   fixture.alert('NginxConnectionsDropped', '12m', [
     fixture.firing({ severity: 'warning', instance: 'native:80' }, 'NGINX is dropping accepted connections at native:80.', 'Check worker_connections, open-file limits and NGINX error logs.'),
     fixture.firing({ severity: 'warning', instance: 'fallback:80' }, 'NGINX is dropping accepted connections at fallback:80.', 'Check worker_connections, open-file limits and NGINX error logs.'),
   ]),
   fixture.alert('NginxStubStatusScrapeFailed', '6m'),
   fixture.alert('NginxStubStatusScrapeFailed', '11m'),
   fixture.alert('NginxStubStatusScrapeFailed', '12m', [
     fixture.firing({ severity: 'warning', instance: 'paired:80' }, 'The NGINX exporter cannot read status for paired:80.', 'Check the stub_status endpoint, the exporter scrape URI and access rules.'),
   ]),
 ])) +

(local requests(metric, cluster, namespace, port, target, code) =
   'nginx_vts_%s_requests_total{job="native",cluster="%s",namespace="%s",instance="proxy.example.org:%s",%s,code="%s"}' %
   [metric, cluster, namespace, port, target, code];
 local host(code, port, namespace='edge', cluster='west', name='shop.example.org') =
   requests('server', cluster, namespace, port, 'host="%s"' % name, code);
 local upstream(code, port, namespace='edge', cluster='west', backend='192.0.2.1:80') =
   requests('upstream', cluster, namespace, port, 'upstream="api",backend="%s"' % backend, code);
 ruleCase('VTS alerts sum a virtual host across processes and distinguish upstream peers and namespaces', [
   [host('5xx', '8080'), '0+12x7 84x6'],
   [host('2xx', '8081'), '0+90x14'],
   [host('2xx', '8080', namespace='app'), '0+900x14'],
   [host('2xx', '8080', cluster='east'), '0+900x14'],
   [host('2xx', '8080', name='*'), '0+900x14'],
   [host('total', '8080'), '0+900x14'],
   [host('5xx', '8080', name='low-traffic'), '0+1x14'],
   [host('5xx', '8080', name='diluted'), '0+12x14'],
   [host('2xx', '8081', name='diluted'), '0+300x14'],
   [upstream('5xx', '8080'), '0+12x7 84x6'],
   [upstream('2xx', '8080'), '0+48x14'],
   [upstream('2xx', '8081'), '0+900x14'],
   [upstream('2xx', '8080', namespace='app'), '0+900x14'],
   [upstream('2xx', '8080', cluster='east'), '0+900x14'],
   [upstream('5xx', '8080', backend='192.0.2.3:80'), '0+1x14'],
 ], [
   fixture.alert('NginxVTSHostErrorsHigh', '5m'),
   fixture.alert('NginxVTSUpstreamBackendErrorsHigh', '5m'),
   fixture.alert('NginxVTSHostErrorsHigh', '6m', [
     fixture.firing({ severity: 'warning', cluster: 'west', namespace: 'edge', nginx_host: 'proxy.example.org', host: 'shop.example.org' },
                    'NGINX is returning sustained 5xx responses for shop.example.org on proxy.example.org.',
                    'Inspect the virtual host error logs and compare the NGINX processes serving it.'),
   ]),
   fixture.alert('NginxVTSUpstreamBackendErrorsHigh', '6m', [
     fixture.firing({ severity: 'warning', cluster: 'west', namespace: 'edge', instance: 'proxy.example.org:8080', upstream: 'api', backend: '192.0.2.1:80' },
                    'NGINX is observing sustained 5xx responses for api backend 192.0.2.1:80.',
                    'Inspect backend errors and upstream retry behavior at proxy.example.org:8080.'),
   ]),
   fixture.alert('NginxVTSHostErrorsHigh', '13m'),
   fixture.alert('NginxVTSUpstreamBackendErrorsHigh', '13m'),
 ]))
