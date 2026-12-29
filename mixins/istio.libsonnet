local lib = import 'grafana-jsonnet-libs/istio-2-mixin/main.libsonnet';
local requests = import 'istio-requests.libsonnet';
local jobs = import 'jobs.libsonnet';
local selector = jobs.selector('integrations/istio');
local mixin = lib.new() + lib.withConfigMixin({ filteringSelector: selector });
local grafanaAlerts = import 'grafana-alerts.libsonnet';
local byPath(expr) = 'sum by (job, cluster, source_canonical_service, destination_canonical_service, source_workload_namespace, destination_workload_namespace) (%s)' % expr;
local requestCounts(protocol, label, status) = byPath('increase(istio_requests_total{reporter="source", %s, %s=~"%s", %s}[5m])' % [protocol, label, status, selector]);
local duration(suffix) = 'increase(istio_request_duration_milliseconds_%s{reporter="source", %s}[5m])' % [suffix, selector];
local pairedDuration(suffix, other) = byPath(duration(suffix) + ' and ' + duration(other));
local alertGroups = [
  group {
    interval: '1m',
    rules: [
      rule {
        expr: if rule.alert == 'IstioHighRequestLatencyWarning' then
          '4000 < %s / clamp_min(%s, 1)' % [pairedDuration('sum', 'count'), pairedDuration('count', 'sum')]
        else if rule.alert == 'IstioListenerConfigConflictsCritical' then |||
          sum by (job, cluster, namespace, pod) (
            {__name__=~"pilot_conflict_inbound_listener|pilot_conflict_outbound_listener_tcp_over_current_tcp", pod=~"istiod.*", %s}
          ) > 0
        ||| % selector else if rule.alert == 'IstioHighHTTPRequestErrorsCritical' then
          local protocol = 'request_protocol=~"http|http2"';
          '5 < 100 * %s / clamp_min(%s, 1)' % [requestCounts(protocol, 'response_code', '[45][0-9]{2}'), requestCounts(protocol, 'response_code', '[1-5][0-9]{2}')]
        else if rule.alert == 'IstioHighGRPCRequestErrorsCritical' then
          local protocol = 'request_protocol="grpc"';
          '5 < 100 * %s / clamp_min(%s, 1)' % [requestCounts(protocol, 'grpc_response_status', '[1-9]|1[0-6]'), requestCounts(protocol, 'grpc_response_status', '0|[1-9]|1[0-6]')]
        else if std.member(['IstioGalleyValidationFailuresWarning', 'IstioXDSConfigRejectionsWarning'], rule.alert) then
          std.strReplace(rule.expr, 'sum by (job, cluster, pod)', 'sum by (job, cluster, namespace, pod)')
        else std.strReplace(
          rule.expr,
          ', source_canonical_service, destination_canonical_service)',
          ', source_canonical_service, destination_canonical_service, source_workload_namespace, destination_workload_namespace)'
        ),
        annotations+: {
          description: std.strReplace(
            std.strReplace(
              super.description,
              '{{$labels.source_canonical_service}}',
              '{{$labels.source_canonical_service}}{{with $labels.source_workload_namespace}} in namespace {{.}}{{end}}'
            ),
            '{{$labels.destination_canonical_service}}',
            '{{$labels.destination_canonical_service}}{{with $labels.destination_workload_namespace}} in namespace {{.}}{{end}}'
          ),
        },
        labels+: { owner: 'prometheus' },
      }
      for rule in group.rules
    ],
  }
  for group in mixin.prometheus.alerts.groups
];

{
  'istio-alert-rules.yaml': std.manifestYamlDoc({ groups: alertGroups }) + '\n',
  'istio-grafana-alerts.yaml': std.manifestYamlDoc(grafanaAlerts(alertGroups, 'Istio')) + '\n',
} + {
  local dashboard = mixin.grafana.dashboards[file],
  local overviewRows = {
    'Open file descriptors': 'vCPU usage',
    'Heap memory': 'Virtual & resident memory',
  },
  ['istio-dashboards/' + file]: std.manifestJsonEx(
    dashboard {
      [if file == 'istio-overview.json' then 'links']+: [{
        title: 'Istio request paths',
        type: 'link',
        url: '/d/istio-request-paths?${datasource:queryparam}&${cluster:queryparam}',
        keepTime: true,
        targetBlank: true,
      }],
      panels: [
        if panel.type == 'row' then panel { gridPos+: { w: 24, x: 0 } }
        else if file == 'istio-overview.json' && std.objectHas(overviewRows, panel.title) then
          panel { gridPos+: { y: [peer.gridPos.y for peer in dashboard.panels if peer.title == overviewRows[panel.title]][0] } }
        else panel
        for panel in dashboard.panels
      ],
    },
    '  '
  ) + '\n'
  for file in std.objectFields(mixin.grafana.dashboards)
} + {
  ['istio-dashboards/' + file]: std.manifestJsonEx(requests[file], '  ') + '\n'
  for file in std.objectFields(requests)
}
