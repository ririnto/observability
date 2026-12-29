local config = import 'dnation-kubernetes-monitoring/jsonnet/config.libsonnet';
local mixin =
  (import 'dnation-kubernetes-monitoring/jsonnet/dashboards/apps/nginx-vts.libsonnet') +
  (import 'dnation-kubernetes-monitoring/jsonnet/dashboards/apps/nginx-vts-enhanced.libsonnet') +
  (import 'dnation-kubernetes-monitoring/jsonnet/dashboards/grafana-templates.libsonnet') +
  config.mergeConfig(config.defaultConfig, { grafanaDashboards: { isLoki: false } }) + {
    grafanaTemplates+: {
      datasourceTemplate():: super.datasourceTemplate() {
        current+: { text: 'Prometheus', value: 'prometheus' },
      },
      clusterTemplate(query):: super.clusterTemplate('label_values(nginx_vts_server_bytes_total, cluster)'),
      namespaceTemplate(query):: super.namespaceTemplate(query) {
        allValue: '.*',
        current: { text: 'All', value: '$__all' },
      },
      podTemplate(query):: super.podTemplate(query) {
        allValue: '.*',
        current: { text: 'All', value: '$__all' },
      },
    },
  };
// Restrict the upstream sum's input, before it drops the pod identity.
local scopeResource(expr) =
  assert std.startsWith(expr, 'sum(') && std.endsWith(expr, ')') : 'Unrecognized VTS resource query: ' + expr;
  local parts = std.splitLimit(expr, ') by (', 1);
  local podFilter = ' and on (cluster, namespace, pod) nginx_vts_main_connections{cluster="$cluster", job=~"$job", namespace!="", pod!="", status="active"}';
  if std.length(parts) == 2 then parts[0] + podFilter + ') by (' + parts[1]
  else std.substr(expr, 0, std.length(expr) - 1) + podFilter + ')';
// VTS already averages the response duration within each exporter.
local backendResponse(expr) =
  local prefix = 'sum(nginx_vts_upstream_response_seconds{';
  local suffix = '}) by (backend)';
  assert std.startsWith(expr, prefix) && std.endsWith(expr, suffix) : 'Unrecognized VTS backend response query: ' + expr;
  std.substr(expr, 4, std.length(expr) - 4 - std.length(') by (backend)'));
local grafanaAlerts = import 'grafana-alerts.libsonnet';
local upstreamAlert = config.defaultTemplate.L1.appTemplates.nginxVts.alert;
local requestRate = 'sum by (job, cluster) (rate(nginx_vts_server_requests_total{job=~".+", host!="*", code=~"%s"}[5m]))';
local totalRate = requestRate % '[1-5]xx';
local successRate = '100 * ((%s or (0 * %s)) / (%s > 0))' % [requestRate % '[1-3]xx', totalRate, totalRate];
local alertGroups = [{
  name: 'nginx-vts',
  interval: '1m',
  rules: [
    {
      alert: upstreamAlert.name % { prefix: '' },
      expr: '%s %s %s' % [successRate, upstreamAlert.thresholds.operator, upstreamAlert.thresholds[severity]],
      'for': config.defaultConfig.prometheusRules.alertInterval,
      labels: { severity: severity, owner: 'prometheus' },
      annotations: {
        summary: 'NGINX VTS request success rate is low.',
        description: 'The NGINX VTS request success rate for {{ $labels.job }} is {{ printf "%.4g" $value }}%. Check 4xx and 5xx responses.',
      },
    }
    for severity in ['critical', 'warning']
  ],
}];

{
  'nginx-vts-alert-rules.yaml': std.manifestYamlDoc({ groups: alertGroups }) + '\n',
  'nginx-vts-grafana-alerts.yaml': std.manifestYamlDoc(grafanaAlerts(alertGroups, 'NGINX VTS')) + '\n',
} + {
  local dashboard = mixin.grafanaDashboards[name],
  ['nginx-vts-dashboards/' + name + '.json']: std.manifestJsonEx(
    dashboard {
      panels: [
        if std.member(['CPU Usage', 'Memory Usage', 'Transmit/Receive Bandwidth', 'Transmit/Receive Drops'], panel.title) && panel.type == 'timeseries' then
          panel {
            targets: [
              target {
                expr: scopeResource(super.expr),
              } + (if std.member(['Transmit/Receive Bandwidth', 'Transmit/Receive Drops'], panel.title) then {
                     expr: std.strReplace(super.expr, ') by (pod)', ') by (namespace, pod)'),
                     legendFormat: std.strReplace(super.legendFormat, '{{pod}}', '{{namespace}}/{{pod}}'),
                   } else {})
              for target in panel.targets
            ],
          }
        else if panel.type == 'timeseries' && panel.title == 'Upstream Backend Response' then
          panel {
            targets: [
              std.objectRemoveKey(target, 'legendFormat') { expr: backendResponse(target.expr) }
              for target in super.targets
            ],
          }
        else panel
        for panel in super.panels
      ],
      templating+: {
        list: [
          if variable.name == 'host' then
            variable { query: std.strReplace(variable.query, '}, host)', ', host!="*"}, host)') }
          else variable
          for variable in dashboard.templating.list
        ],
      },
    },
    '  '
  ) + '\n'
  for name in std.objectFields(mixin.grafanaDashboards)
}
