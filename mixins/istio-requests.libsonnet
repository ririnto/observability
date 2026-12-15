local ds = { type: 'prometheus', uid: '${datasource}' };
local dimensions = ['cluster', 'source_workload_namespace', 'source_canonical_service', 'destination_workload_namespace', 'destination_canonical_service'];
// Keep the path separator and URL delimiters out of IDs and data links.
local identity = std.join(',', [d + '=~"[a-zA-Z0-9_.-]+",' + d + '!="unknown"' for d in dimensions]);
local common = 'job="integrations/istio",reporter="source",request_protocol=~"$protocol"';
local scope = common + ',cluster=~"$cluster",destination_workload_namespace=~"$namespace"';
local selected = common + ',' + identity + ',' + std.join(',', [d + '="$' + d + '"' for d in dimensions]);
local rate(metric, filters) = 'rate(' + metric + '{' + filters + '}[5m])';
local requests(filters) = rate('istio_requests_total', filters);
local http = 'request_protocol=~"http|http2",response_code=~"';
local grpc = 'request_protocol="grpc",grpc_response_status=~"';
local statuses(filters, web, rpc) =
  '(%s or %s)' % [requests(filters + ',' + http + web + '"'), requests(filters + ',' + grpc + rpc + '"')];
local failureCodes = {
  http: '[45][0-9]{2}',
  grpc: '[1-9]|1[0-6]',
  knownHttp: '[1-5][0-9]{2}',
  knownGrpc: '0|[1-9]|1[0-6]',
};
local known(filters) = statuses(filters, failureCodes.knownHttp, failureCodes.knownGrpc);
local failures(filters) = statuses(filters, failureCodes.http, failureCodes.grpc);
local mapped = scope + ',' + identity;
local qualifyingPairs = 'sum by (' + std.join(',', dimensions) + ') (' + statuses(mapped, '${rank.http}', '${rank.grpc}') + ') > 0';
local pairCount = '(count(' + qualifyingPairs + ') or 0 * sum(' + statuses(mapped, '${rank.knownHttp}', '${rank.knownGrpc}') + '))';
local limit = 12;
local edges = |||
  label_join(
    label_join(
      label_join(topk(%d, %s), "source", "/", "cluster", "source_workload_namespace", "source_canonical_service"),
      "target", "/", "cluster", "destination_workload_namespace", "destination_canonical_service"
    ), "id", ">", "source", "target"
  )
||| % [limit, qualifyingPairs];

local shared = { type: 'dashboard', uid: '-- Dashboard --' };
local sharedTarget(panelId) = { refId: 'A', datasource: shared, panelId: panelId, withTransforms: false };
local base = {
  schemaVersion: 41,
  tags: ['observability', 'istio'],
  time: { from: 'now-1h', to: 'now' },
  refresh: '',
  graphTooltip: 1,
};
local datasource = { name: 'datasource', label: 'Data source', type: 'datasource', query: 'prometheus' };
local protocol = {
  name: 'protocol',
  label: 'Protocol',
  type: 'custom',
  query: 'http,http2,grpc',
  multi: true,
  includeAll: true,
  allValue: 'http|http2|grpc',
  current: { text: 'All', value: '$__all' },
};
local cluster = {
  name: 'cluster',
  label: 'Cluster',
  datasource: ds,
  type: 'query',
  query: 'label_values(istio_requests_total{job="integrations/istio",reporter="source"}, cluster)',
  refresh: 2,
  sort: 1,
  multi: true,
  includeAll: true,
  allValue: '.+',
  current: { text: 'All', value: '$__all' },
};
local namespace = cluster {
  name: 'namespace',
  label: 'Destination namespace',
  query: 'label_values(istio_requests_total{job="integrations/istio",reporter="source",cluster=~"$cluster"}, destination_workload_namespace)',
  allValue: '.*',
};
local rank = {
  local errors = { text: 'Errors/s', value: 'errors' },
  name: 'rank',
  label: 'Rank by',
  type: 'custom',
  allowCustomValue: false,
  skipUrlSync: true,
  valuesFormat: 'json',
  query: std.manifestJsonMinified([
    errors + failureCodes { paths: 'Failing paths' },
    {
      text: 'Requests/s',
      value: 'requests',
      paths: 'Active paths',
      http: '.*',
      grpc: '.*',
      knownHttp: '.*',
      knownGrpc: '.*',
    },
  ]),
  current: errors,
};
local pos(x, y, w, h) = { x: x, y: y, w: w, h: h };
local instant(expr) = { datasource: ds, refId: 'A', expr: expr, instant: true, range: false };
local stat(id, title, target, unit, color) = {
  id: id,
  type: 'stat',
  title: title,
  gridPos: pos((id - 1) * 6, 0, 6, 4),
  datasource: target.datasource,
  targets: [target],
  fieldConfig: { defaults: { unit: unit, color: { mode: 'fixed', fixedColor: color } }, overrides: [] },
  options: { colorMode: 'value', graphMode: 'none', textMode: 'value', justifyMode: 'center' },
};
local pathCount = stat(3, '${rank.paths} · 5m', instant(pairCount) { format: 'table' }, 'short', 'purple');
local outside = stat(4, 'Outside top %d' % limit, sharedTarget(pathCount.id), 'short', 'text') {
  transformations: [{
    id: 'calculateField',
    options: {
      mode: 'binary',
      binary: { left: { matcher: { id: 'byName', options: 'Value' } }, operator: '-', right: { fixed: std.toString(limit) } },
      replaceFields: true,
      alias: 'Outside',
    },
  }],
  fieldConfig+: {
    defaults+: {
      mappings: [{ type: 'range', options: { from: -limit, to: 0, result: { text: '0' } } }],
    },
  },
};
local link = '/d/istio-request-detail?from=${__from}&to=${__to}&timezone=${__timezone}&${datasource:queryparam}&${protocol:queryparam}&' +
             std.join('&', ['var-' + d + '=${__data.fields["' + d + '"]}' for d in dimensions]);
local inspect = { title: 'Inspect path', url: link, targetBlank: true };
local field(name, properties) = {
  matcher: { id: 'byName', options: name },
  properties: [{ id: key, value: properties[key] } for key in std.objectFields(properties)],
};
local ranking = {
  local rateColumn = 'Per second',
  id: 5,
  title: '${rank.paths} · top %d by ${rank.value}/s' % limit,
  type: 'table',
  datasource: ds,
  gridPos: pos(0, 4, 13, 12),
  targets: [instant(edges) { format: 'table' }],
  transformations: [{
    id: 'organize',
    options: {
      excludeByName: { Time: true, id: true },
      indexByName: { source: 0, target: 1, Value: 2 },
    },
  }],
  fieldConfig: {
    defaults: {},
    overrides: [field(d, { 'custom.hidden': true }) for d in dimensions] + [
      field('source', {
        displayName: 'Source',
        'custom.tooltip.field': 'source',
        'custom.tooltip.placement': 'left',
      }),
      field('target', {
        displayName: 'Destination → details',
        links: [inspect],
        'custom.tooltip.field': 'target',
        'custom.tooltip.placement': 'right',
      }),
      field('Value', { displayName: rateColumn, decimals: 3, 'custom.width': 132, 'custom.align': 'right' }),
    ],
  },
  options: { sortBy: [{ displayName: rateColumn, desc: true }], cellHeight: 'md', hoverOverflow: false },
};
local graph = {
  id: 6,
  type: 'nodeGraph',
  title: 'Incoming ${rank.value}/s · select an arrow for details',
  description: 'Arrows point to destinations. Node totals sum the selected incoming rate on displayed paths only.',
  gridPos: pos(13, 4, 11, 12),
  datasource: shared,
  targets: [sharedTarget(ranking.id)],
  fieldConfig: {
    defaults: {},
    overrides: [field('id', { links: [inspect] })],
  },
  // Node graph reads the field name, not its display name.
  transformations: [
    { id: 'calculateField', options: { mode: 'reduceRow', reduce: { reducer: 'sum', include: ['Value'] }, alias: 'mainstat' } },
    { id: 'organize', options: { renameByName: { mainstat: 'Incoming ${rank.value}/s' } } },
  ],
  options: { layoutAlgorithm: 'layered', zoomMode: 'cooperative', edges: { mainStatUnit: '/s' }, nodes: { mainStatUnit: '/s' } },
};

local byProtocol(expr) = 'sum by (request_protocol) (' + expr + ')';
local classified = byProtocol(known(selected));
// A zero needs a classified counter for the same protocol.
local errors = '(' + byProtocol(failures(selected)) + ' or 0 * ' + classified + ')';
local duration(suffix) = rate('istio_request_duration_milliseconds_' + suffix, selected);
// Match each sum to its own count before aggregating across pods.
local observed = byProtocol(duration('count') + ' and ' + duration('sum'));
local latency = byProtocol(duration('sum') + ' and ' + duration('count')) + ' / (' + observed + ' > 0)';
local series(id, title, unit, expr) = {
  id: id,
  title: title,
  type: 'timeseries',
  gridPos: pos((id - 1) % 3 * 8, 3 + std.floor((id - 1) / 3) * 9, 8, 9),
  datasource: ds,
  maxDataPoints: 360,
  targets: [{ refId: 'A', datasource: ds, expr: expr, range: true, instant: false, legendFormat: '{{request_protocol}}' }],
  fieldConfig: {
    defaults: { unit: unit, min: 0, custom: { spanNulls: false, lineWidth: 2, fillOpacity: 10 } },
    overrides: [
      field('http', { color: { mode: 'fixed', fixedColor: 'blue' } }),
      field('http2', { color: { mode: 'fixed', fixedColor: 'purple' } }),
      field('grpc', { color: { mode: 'fixed', fixedColor: 'orange' }, 'custom.lineStyle': { fill: 'dash', dash: [6, 3] } }),
    ],
  },
  options: { legend: { displayMode: 'list', placement: 'bottom', showLegend: true }, tooltip: { mode: 'multi' } },
};
{
  'istio-request-paths.json': base {
    uid: 'istio-request-paths',
    title: 'Istio request paths',
    templating: { list: [datasource, cluster, namespace, protocol, rank] },
    panels: [
      stat(1, 'Reported requests · 5m', instant('sum(' + requests(scope) + ')'), 'reqps', 'blue'),
      stat(2, 'Classified failures · 5m', instant('sum(' + failures(scope) + ') or 0 * sum(' + known(scope) + ')'), 'reqps', 'orange'),
      pathCount,
      outside,
      ranking,
      graph,
      {
        id: 7,
        type: 'text',
        title: 'Inspect a destination · last 5 minutes at range end',
        gridPos: pos(0, 16, 24, 4),
        options: {
          mode: 'markdown',
          content: |||
            Choose **Requests/s** to include paths without failures and requests with unclassified codes. Open a **destination** for rate, errors and mean duration. Nodes sum incoming rates on displayed paths only.

            Source reports only. Totals include unnamed traffic. **Errors/s** counts HTTP and HTTP/2 4xx–5xx and gRPC 1–16. **No data** can mean missing samples or no qualifying paths.
          |||,
        },
      },
    ],
  },
  'istio-request-detail.json': base {
    uid: 'istio-request-detail',
    title: 'Istio request detail',
    links: [{
      title: 'Browse request paths',
      type: 'link',
      url: '/d/istio-request-paths?${datasource:queryparam}&${protocol:queryparam}&${cluster:queryparam}&var-namespace=${destination_workload_namespace:percentencode}',
      keepTime: true,
    }],
    templating: {
      list: [datasource, protocol] + [
        { name: d, type: 'textbox', hide: 2, query: '', current: { text: '', value: '' } }
        for d in dimensions
      ],
    },
    panels: [
      {
        id: 7,
        type: 'text',
        title: '$cluster  ·  $source_workload_namespace/$source_canonical_service → $destination_workload_namespace/$destination_canonical_service',
        gridPos: pos(0, 0, 24, 3),
        options: {
          mode: 'markdown',
          content: 'Source reports · rolling **5 minutes**. Error share divides failures (HTTP and HTTP/2 4xx–5xx, gRPC 1–16) by classified requests. Unclassified codes only contribute to request rate. Gaps indicate missing data or an empty denominator.',
        },
      },
      series(1, 'Request rate', 'reqps', byProtocol(requests(selected))),
      series(2, 'Error share', 'percentunit', errors + ' / (' + classified + ' > 0)') {
        fieldConfig+: { defaults+: { max: 1 } },
      },
      series(3, 'Mean duration', 'ms', latency),
      series(4, 'Failed requests', 'reqps', errors),
      series(5, 'Classified requests', 'reqps', classified),
      series(6, 'Duration observations', 'ops', observed),
    ],
  },
}
