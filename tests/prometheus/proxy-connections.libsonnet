local dashboard = import '../../rendered/platform-dashboards/proxy-connections.json';
local fixture = import 'fixture.libsonnet';
local query(time, samples) = fixture.query(dashboard.panels[0].targets[0].expr, time, samples);
local haproxy = 'proxy_connection_info{job="haproxy-proxy-info",instance="proxy:9101",cluster="east",namespace="edge",proxy="haproxy",source="main",target="api",protocol="http"}';
local nginx = 'proxy_connection_info{job="nginx-proxy-info",instance="proxy:9102",cluster="east",proxy="nginx",source="main",target="api",protocol="http"}';
local web = 'proxy_connection_info{job="haproxy-proxy-info",instance="proxy:9101",cluster="east",namespace="edge",proxy="haproxy",source="main",target="web",protocol="http"}';

fixture.buildRuleCase([])('configured proxy connections retain inventory labels and disappear with removed series', [
  [haproxy, '1x4'],
  [nginx, '1x4'],
  [web, '1x2 stale'],
  ['proxy_connection_info{job="haproxy",instance="proxy:9101",cluster="east",namespace="edge",proxy="haproxy",source="main",target="api",protocol="http"}', '1x4'],
], [], [
  query('2m', [[haproxy, 1], [nginx, 1], [web, 1]]),
  query('3m', [[haproxy, 1], [nginx, 1]]),
])
