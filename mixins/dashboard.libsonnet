local jobs = import 'jobs.libsonnet';
local prometheus = { type: 'prometheus', uid: 'prometheus' };
local fieldColor(hex) = { mode: 'fixed', fixedColor: hex };
local panel(id, title, viz, queries, unit, options, gridPos, custom={}) = {
  id: id,
  title: title,
  type: viz,
  gridPos: gridPos,
  datasource: prometheus,
  links: [],
  targets: std.mapWithIndex(function(index, query) {
    datasource: prometheus,
    refId: ['A', 'B'][index],
    expr: query.expr,
    legendFormat: query.name,
    instant: viz != 'timeseries',
    range: viz == 'timeseries',
    format: if viz == 'timeseries' then 'time_series' else 'table',
  }, queries),
  transformations:
    if viz == 'table' then [{
      id: 'organize',
      options: { excludeByName: { Time: true, __name__: true } },
    }]
    else [],
  options: options,
  fieldConfig: {
    defaults: { unit: unit, custom: custom, color: fieldColor('#0072B2') },
    overrides: [
      {
        matcher: { id: 'byName', options: query.name },
        properties: [{ id: 'color', value: fieldColor(query.color) }],
      }
      for query in queries
      if viz == 'timeseries' && std.objectHas(query, 'color')
    ],
  },
};
local queries(metric) =
  if std.objectHas(metric, 'queries') then metric.queries
  else [{ name: metric.name, expr: metric.expr }];
local trend(index, metric, y) = panel(
  10 + 2 * index,
  metric.title,
  'timeseries',
  queries(metric),
  metric.unit,
  {
    tooltip: { mode: if std.length(queries(metric)) > 1 then 'multi' else 'single', sort: 'none' },
    legend: { showLegend: std.length(queries(metric)) > 1, displayMode: 'list', placement: 'bottom', calcs: [] },
  },
  { x: 0, y: y, w: 16, h: 7 },
  { lineWidth: 1, fillOpacity: 0, drawStyle: 'line', showPoints: 'never' }
);
local tableQueries(metric) =
  local inputs = queries(metric);
  if std.length(inputs) == 1 then inputs
  else [{
    name: 'Failing peers',
    expr: std.join(' or ', [
      'label_replace((%s), "protocol", "%s", "", "")' % [query.expr, query.name]
      for query in inputs
    ]),
  }];
local table(index, metric, y) = panel(
  11 + 2 * index,
  metric.title + ' now',
  'table',
  tableQueries(metric),
  metric.unit,
  { showHeader: true },
  { x: 16, y: y, w: 8, h: 7 }
);

function(targets) {
  uid: 'static-targets',
  title: 'Static scrape targets',
  description: 'Scrape health, traffic, and upstream peer readiness.',
  schemaVersion: 38,
  graphTooltip: 0,
  timezone: 'utc',
  time: { from: 'now-1h', to: 'now' },
  timepicker: { refresh_intervals: ['30s', '1m', '5m', '15m', '1h'] },
  fiscalYearStartMonth: 0,
  refresh: '1m',
  annotations: { list: [] },
  templating: { list: [] },
  links: [],
  tags: [],
  panels: [
    panel(
      1,
      'Unreachable scrape targets',
      'stat',
      [{
        name: 'Unreachable scrape targets',
        expr: 'sum(up{%s} == bool 0)' % jobs.selectors(targets.jobs),
      }],
      'short',
      { colorMode: 'none', graphMode: 'none', reduceOptions: { calcs: ['lastNotNull'], values: false } },
      { x: 0, y: 0, w: 6, h: 5 }
    ),
    panel(
      2,
      'Scrape status by instance',
      'table',
      [{
        name: 'Scrape status',
        expr: 'up{%s}' % jobs.selectors(targets.jobs),
      }],
      'none',
      { showHeader: true },
      { x: 6, y: 0, w: 18, h: 5 }
    ),
  ] + std.flattenArrays([
    [trend(index, targets.panels[index], y), table(index, targets.panels[index], y)]
    for index in std.range(0, std.length(targets.panels) - 1)
    for y in [5 + 7 * index]
  ]),
}
