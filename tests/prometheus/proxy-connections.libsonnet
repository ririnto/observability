local dashboard = import '../../rendered/platform-dashboards/proxy-connections.json';
local fixture = import 'fixture.libsonnet';
local query(time, samples) = fixture.query(dashboard.panels[0].targets[0].expr, time, samples);
local haproxy = 'proxy_connection_info{' + fixture.job('haproxy-proxy-info') + ',instance="proxy:9101",cluster="east",namespace="edge",proxy="haproxy",source="main",target="api",protocol="http"}';
local nginx = 'proxy_connection_info{' + fixture.job('nginx-proxy-info') + ',instance="proxy:9102",cluster="east",proxy="nginx",source="main",target="api",protocol="http"}';
local apacheApi = 'proxy_connection_info{' + fixture.job('apache-httpd-proxy-info') + ',instance="apache:8080",cluster="east",namespace="edge",proxy="apache_httpd",source="main",target="api",protocol="https"}';
local apacheApp = 'proxy_connection_info{' + fixture.job('apache-httpd-proxy-info') + ',instance="apache:8080",cluster="east",namespace="edge",proxy="apache_httpd",source="secondary",target="app",protocol="http"}';
local web = 'proxy_connection_info{' + fixture.job('haproxy-proxy-info') + ',instance="proxy:9101",cluster="east",namespace="edge",proxy="haproxy",source="main",target="web",protocol="http"}';

fixture.buildRuleCase([])('configured proxy connections retain inventory labels and disappear with removed series', [
  [haproxy, '1x4'],
  [nginx, '1x4'],
  [web, '1x2 stale'],
  [apacheApi, '1x4'],
  [apacheApp, '1x2 stale'],
  ['proxy_connection_info{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",proxy="haproxy",source="main",target="api",protocol="http"}', '1x4'],
], [], [
  query('2m', [[haproxy, 1], [nginx, 1], [web, 1], [apacheApi, 1], [apacheApp, 1]]),
  query('3m', [[haproxy, 1], [nginx, 1], [apacheApi, 1]]),
])

+ (
  local failureQuery(time, samples) = fixture.query(dashboard.panels[1].targets[0].expr, time, samples);
  local fixtureInfo(proxy, backend, source, target, protocol, cluster='east', namespace='edge') =
    'proxy_connection_info{%s,instance="proxy:9101",cluster="%s",namespace="%s",proxy="%s",source="%s",target="%s",backend="%s",protocol="%s"%s}' % [fixture.job(proxy + '-proxy-info'), cluster, namespace, proxy, source, target, backend, protocol, if proxy == 'haproxy' then ',frontend="fe_main"' else ''];
  local mappedHA = fixtureInfo('haproxy', 'be_main__api', 'main', 'api', 'http');
  local mappedWeb = fixtureInfo('haproxy', 'be_main__web', 'main', 'web', 'http');
  local mappedNginx = fixtureInfo('nginx', 'api', 'main', 'api', 'http');
  local sharedNginx = fixtureInfo('nginx', 'api', 'other', 'api', 'http');
  local wrongNamespace = fixtureInfo('haproxy', 'be_main__api', 'wrong', 'api', 'http', namespace='other');
  local wrongCluster = fixtureInfo('haproxy', 'be_main__api', 'wrong', 'api', 'http', cluster='west');
  local wrongProtocol = fixtureInfo('nginx', 'api', 'wrong', 'api', 'stream');
  local row(metric) = std.strReplace(metric, 'proxy_connection_info', '');
  fixture.buildRuleCase([])('runtime failures associate exact backend IDs and keep unmatched failures visible', [
    [mappedHA, '1x2 stale'],
    [mappedWeb, '1x4'],
    [mappedNginx, '1x4'],
    [sharedNginx, '1x4'],
    [wrongNamespace, '1x4'],
    [wrongCluster, '1x4'],
    [wrongProtocol, '1x4'],
    ['haproxy_backend_status{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",proxy="be_main__api",state="DOWN"}', '1x3 0'],
    ['haproxy_backend_status{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",proxy="be_unknown",state="DOWN"}', '1x3 0'],
    ['haproxy_backend_status{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",proxy="be_main__web",state="DOWN"}', '0x4'],
    ['nginx_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy:9101",cluster="east",namespace="edge",upstream="api",peer="a"}', '0x3 1'],
    ['nginx_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy:9101",cluster="east",namespace="edge",upstream="api",peer="a"}', '0x4'],
    ['nginx_stream_healthcheck_peer_up{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy:9101",cluster="east",namespace="edge",upstream="api",peer="a"}', '1x4'],
    ['nginx_stream_healthcheck_admin_down{' + fixture.job('nginx-upstream-healthcheck') + ',instance="proxy:9101",cluster="east",namespace="edge",upstream="api",peer="a"}', '0x4'],
  ], [], [
    failureQuery('2m', [[row(mappedHA), 1], [row(mappedNginx), 1], [row(sharedNginx), 1], ['{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",backend="be_unknown",proxy="haproxy"}', 1]]),
    failureQuery('3m', [[row(mappedNginx), 1], [row(sharedNginx), 1], ['{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",backend="be_unknown",proxy="haproxy"}', 1], ['{' + fixture.job('haproxy') + ',instance="proxy:9101",cluster="east",namespace="edge",backend="be_main__api",proxy="haproxy"}', 1]]),
    failureQuery('4m', []),
  ])
)
