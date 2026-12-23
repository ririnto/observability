local dashboard = import 'classic-timeseries.libsonnet';
local up = 'up{job=~"$job",instance=~"$instance"}';
local attempts = '(count_over_time(%s[5m]) or 0 * %s)' % [up, up];
local base = dashboard('obs-scrape-health', 'Scrape health', [
  { title: 'Scrape history · 1 succeeded, 0 failed', unit: 'short', expr: up },
]);
local history = base.panels[0];
base {
  templating: {
    list: [
      {
        name: v.name,
        type: 'query',
        datasource: history.datasource,
        query: v.query,
        refresh: 2,
        sort: 1,
        multi: true,
        includeAll: true,
        allValue: '.*',
        current: { text: 'All', value: '$__all' },
      }
      for v in [
        { name: 'job', query: 'label_values(up, job)' },
        { name: 'instance', query: 'label_values(up{job=~"$job"}, instance)' },
      ]
    ],
  },
  links: [
    {
      type: 'link',
      title: link.title,
      url: '/d/' + link.uid,
      keepTime: true,
      icon: 'dashboard',
      tooltip: link.title,
      tags: [],
    }
    for link in [
      { title: 'Platform health overview', uid: 'obs-platform-health' },
      { title: 'Node Exporter', uid: '7d57716318ee0dddbac5a7f451fb7753' },
      { title: 'Apache HTTP', uid: 'apache-http' },
      { title: 'CoreDNS overview', uid: 'thael1rie7ohG6OY3eMeisahtee2iGoo1gooGhuu' },
      { title: 'NGINX VTS', uid: 'nginxvts' },
      { title: 'Istio', uid: 'istio-overview' },
      { title: 'Kubernetes API server', uid: '09ec8aa1e996d6ffcd6817bbaff4db1b' },
    ]
  ],
  panels: [
    {
      id: 2,
      type: 'table',
      title: 'Targets at the end of the selected range',
      datasource: history.datasource,
      gridPos: { x: 0, y: 0, w: 16, h: 10 },
      targets: [{
        refId: 'A',
        datasource: history.datasource,
        format: 'table',
        instant: true,
        range: false,
        expr: '(%s * (1 + (%s < bool 2))) or (3 * present_over_time(%s[$__range]))' % [up, attempts, up],
      }],
      fieldConfig: {
        defaults: { custom: { filterable: true } },
        overrides: [
          {
            matcher: { id: 'byType', options: 'time' },
            properties: [{ id: 'custom.hidden', value: true }],
          },
          {
            matcher: { id: 'byType', options: 'number' },
            properties: [
              { id: 'displayName', value: 'Scrape state' },
              { id: 'custom.cellOptions', value: { type: 'color-text' } },
              {
                id: 'mappings',
                value: [{
                  type: 'value',
                  options: {
                    '0': { text: 'Down', color: 'red' },
                    '1': { text: 'Healthy', color: 'green' },
                    '2': { text: 'Sparse', color: 'orange' },
                    '3': { text: 'Missing', color: 'purple' },
                  },
                }],
              },
            ],
          },
        ],
      },
    },
    {
      id: 3,
      type: 'text',
      title: 'Investigate a target',
      gridPos: { x: 16, y: 0, w: 8, h: 10 },
      options: {
        mode: 'markdown',
        content: |||
          Filter by job and instance. Compare cluster and other labels when names repeat.

          **Down** means the latest scrape failed. Check the last error in Prometheus Targets.

          **Sparse** means the latest scrape succeeded but fewer than two samples arrived in five minutes. Check the scrape interval and target start time.

          **Missing** means the series appeared in this range but has no current value. Check discovery and label changes.

          **No data?** Reset filters, widen the range and verify the data source. Targets never seen here require a separate inventory.
        |||,
      },
    },
    history {
      gridPos: { x: 0, y: 10, w: 24, h: 9 },
      fieldConfig+: { defaults+: { max: 1, decimals: 0, custom: { spanNulls: false, lineInterpolation: 'stepAfter' } } },
    },
  ],
}
