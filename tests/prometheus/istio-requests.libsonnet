local dashboards = import '../../mixins/istio-requests.libsonnet';
local fixture = import 'fixture.libsonnet';
local paths = dashboards['istio-request-paths.json'];
local detail = dashboards['istio-request-detail.json'];
local path = {
  cluster: 'east',
  source_workload_namespace: 'shop',
  source_canonical_service: 'web',
  destination_workload_namespace: 'orders',
  destination_canonical_service: 'api',
};
local labels(fields) = '{' + std.join(',', [k + '="' + fields[k] + '"' for k in std.objectFields(fields)]) + '}';
local sample(metric, extra, step) = [
  'istio_' + metric + labels(path { job: 'integrations/istio', reporter: 'source', request_protocol: 'http' } + extra),
  '0+%dx6' % step,
];
local traffic(extra, step) = sample('requests_total', extra, step);
local duration(suffix, step, extra={}) = sample('request_duration_milliseconds_' + suffix, extra, step);
local check(dashboard, id, expected, filters={}) =
  local variables = path { namespace: 'orders', protocol: 'http|http2|grpc' } + filters;
  local expr = [p.targets[0].expr for p in dashboard.panels if p.id == id][0];
  fixture.query(std.foldl(function(q, key) std.strReplace(q, '$' + key, variables[key]), std.objectFields(variables), expr), '6m', expected);
local http = '{request_protocol="http"}';
local grpc = '{request_protocol="grpc"}';
local edge = labels(path { source: 'east/shop/web', target: 'east/orders/api', id: 'east/shop/web>east/orders/api' });
local failed = { response_code: '503' };
local ok = { response_code: '200' };
local case = fixture.buildRuleCase([]);

case('only source reports contribute and missing codes stay outside the error denominator', [
  traffic(failed, 60),
  traffic(ok, 180),
  traffic({}, 120),
  traffic({ request_protocol: 'grpc', grpc_response_status: '14', response_code: '500' }, 120),
  traffic({ request_protocol: 'grpc', grpc_response_status: '0', response_code: '200' }, 120),
  traffic({ request_protocol: 'grpc', grpc_response_status: '99' }, 60),
  traffic(failed { reporter: 'destination' }, 600),
  traffic(failed { job: 'another' }, 600),
  traffic(failed { destination_workload_namespace: 'other' }, 600),
  traffic(failed { cluster: 'west' }, 600),
  traffic(ok { source_workload_namespace: 'other' }, 600),
  traffic(failed { source_canonical_service: 'unknown' }, 60),
  duration('sum', 6000),
  duration('count', 60),
  duration('sum', 600000, { pod: 'missing-count' }),
  duration('count', 600, { pod: 'missing-sum' }),
  duration('sum', 12000, { pod: 'another' }),
  duration('count', 30, { pod: 'another' }),
], [], [
  check(paths, 1, [['{}', 22]]),
  check(paths, 2, [['{}', 4]]),
  check(paths, 3, [['{}', 1]]),
  check(paths, 4, [['{}', 0]]),
  check(paths, 5, [[edge, 3]]),
  check(paths, 5, [[edge, 2]], { protocol: 'grpc' }),
  check(detail, 1, [[http, 6], [grpc, 5]]),
  check(detail, 2, [[http, 0.25], [grpc, 0.5]]),
  check(detail, 3, [[http, 200]]),
  check(detail, 4, [[http, 1], [grpc, 2]]),
  check(detail, 5, [[http, 4], [grpc, 4]]),
  check(detail, 6, [[http, 1.5]]),
  check(detail, 2, [[http, 0]], { source_workload_namespace: 'other' }),
  check(detail, 2, [], { destination_canonical_service: 'missing' }),
]) +
case('missing status and zero denominators do not imply a healthy error ratio or latency', [
  traffic({ response_code: '0' }, 60),
  traffic({ request_protocol: 'grpc', grpc_response_status: '0' }, 0),
  duration('sum', 0),
  duration('count', 0),
], [], [
  check(detail, 2, []),
  check(detail, 3, []),
  check(detail, 4, [[grpc, 0]]),
  check(paths, 2, [], { protocol: 'http' }),
  check(paths, 5, []),
]) +
case('rank by failed rate and count paths outside the displayed set', [
  traffic({ request_protocol: 'http2', source_canonical_service: 'client%d' % i, response_code: '404' }, 60 * i)
  for i in std.range(1, 13)
], [], [
  check(paths, 3, [['{}', 13]]),
  check(paths, 4, [['{}', 1]]),
  check(paths, 5, [
    [labels(path {
      source_canonical_service: 'client%d' % i,
      source: 'east/shop/client%d' % i,
      target: 'east/orders/api',
      id: 'east/shop/client%d>east/orders/api' % i,
    }), i]
    for i in std.range(2, 13)
  ]),
])
