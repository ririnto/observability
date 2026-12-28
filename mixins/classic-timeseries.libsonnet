function(uid, title, panels) {
  uid: uid,
  title: title,
  schemaVersion: 38,
  tags: ['observability'],
  time: { from: 'now-6h', to: 'now' },
  refresh: '1m',
  panels: [
    local p = panels[i];
    local datasource = { type: 'prometheus', uid: 'prometheus' };
    {
      id: i + 1,
      title: p.title,
      [if std.objectHas(p, 'description') then 'description']: p.description,
      type: 'timeseries',
      datasource: datasource,
      gridPos: { x: i % 2 * 12, y: std.floor(i / 2) * 8, w: 12, h: 8 },
      fieldConfig: { defaults: { unit: p.unit, min: 0 }, overrides: [] },
      options: { legend: { showLegend: true, displayMode: 'list', placement: 'bottom' } },
      targets: [{ refId: 'A', datasource: datasource, expr: p.expr, range: true }],
    }
    for i in std.range(0, std.length(panels) - 1)
  ],
}
