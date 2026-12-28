local dashboard = import '../../mixins/scrape-health.libsonnet';
local fixture = import 'fixture.libsonnet';
local query(panelType, time, samples, job='.*', instance='.*', window='10m') =
  local expr = [p.targets[0].expr for p in dashboard.panels if p.type == panelType][0];
  fixture.query(std.strReplace(std.strReplace(std.strReplace(expr, '$instance', instance), '$__range', window), '$job', if job == '.*' then job else fixture.jobRegex(job)), time, samples);

local east = '{' + fixture.job('node-exporter') + ',instance="shared",cluster="east"}';
local west = '{' + fixture.job('node-exporter') + ',instance="shared",cluster="west"}';
local dns = '{' + fixture.job('coredns') + ',instance="shared"}';
local missing = '{' + fixture.job('node-exporter') + ',instance="old"}';

fixture.buildRuleCase([])('scrape status preserves target identity and shows only disappearances in the selected range', [
  ['up' + east, '1x7'],
  ['up' + west, '_ _ _ _ _ _ 0 1'],
  ['up' + dns, '0 _ _ _ _ _ 1 1'],
  ['up' + missing, '0 stale'],
], [], [
  query('table', '0m', [[east, 2], [dns, 0], [missing, 0]]),
  query('table', '6m', [[east, 1], [west, 0], [dns, 2], [missing, 3]]),
  query('table', '6m', [], job='node-exporter', instance='old', window='5m'),
  query('table', '2m', [[missing, 3]], instance='old'),
  query('table', '7m', [[east, 1], [west, 1]], job='node-exporter', instance='shared'),
  query('table', '7m', [[dns, 1]], job='coredns'),
  query('table', '7m', [], job='unknown'),
  query('timeseries', '6m', [['up' + east, 1], ['up' + west, 0]], job='node-exporter', instance='shared'),
  query('timeseries', '2m', [], instance='old'),
])
