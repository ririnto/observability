local config = import 'dnation-kubernetes-monitoring/jsonnet/config.libsonnet';
local rule = import 'rule.libsonnet';
local discovery = '__name__=~"nginx_vts_main_connections|nginx_up"';
local dashboardScope = 'cluster=~"$cluster", job=~"$job", namespace=~"$namespace", pod=~"$pod"';
local identity = 'cluster, namespace, instance';
local selector(matchers) = '{' + std.join(', ', matchers) + '}';
local metric(name, matchers, scope='') =
  name + selector(matchers + (if scope == '' then [] else [scope]));
local vts(status, scope) = metric('nginx_vts_main_connections', ['status="' + status + '"'], scope);

// Keep the process port. The exporter listener address can differ from nginx_instance.
local process(expr) = 'label_replace(%s, "instance", "$1", "nginx_instance", "(.+)")' % expr;
local perProcess(expr, dimensions=identity, keepHost=false) =
  local grouped = 'max by (%s) (%s)' % [dimensions + (if keepHost then ', nginx_target_host' else ''), process(expr)];
  if keepHost then 'topk by (%s) (1, %s)' % [dimensions, grouped] else grouped;
local prefer(vtsExpr, exporterExpr, dimensions=identity, keepHost=false) =
  '%s or on (%s) %s' % [perProcess(vtsExpr, dimensions, keepHost), dimensions, perProcess(exporterExpr, dimensions, keepHost)];
local available(scope='') = prefer(
  '0 * %s + 1' % vts('active', scope),
  metric('nginx_up', [], scope)
);
local requests(scope, keepHost=false) =
  local rate(expr) = 'rate(%s[5m]) and %s' % [expr, expr];
  prefer(rate(vts('requests', scope)), rate(metric('nginx_http_requests_total', [], scope)), keepHost=keepHost);
local connections(scope) =
  local statuses = 'active|writing|reading|waiting';
  local exporter = metric('', ['__name__=~"nginx_connections_(' + statuses + ')"'], scope);
  prefer(
    metric('nginx_vts_main_connections', ['status=~"' + statuses + '"'], scope),
    'label_replace(%s, "status", "${status}", "__name__", "nginx_connections_(?P<status>%s)")' % [exporter, statuses],
    identity + ', status'
  );
local rejectedConnections =
  local difference(accepted, handled) =
    '(increase(%s[5m]) - ignoring (status) increase(%s[5m])) and ignoring (status) %s and ignoring (status) %s' %
    [accepted, handled, accepted, handled];
  '(' + prefer(
    difference(vts('accepted', ''), vts('handled', '')),
    difference('nginx_connections_accepted', 'nginx_connections_handled')
  ) + ') > 0';

// VTS uses host for the virtual host. Derive the machine name from the
// normalized process address, then prefer the discovery label nginx_target_host.
local machine(expr) =
  local address = @'\[(?P<ipv6>[^]]+)\](:[0-9]+)?|(?P<name>[^]:]+)(:[0-9]+)?|(?P<bare_ipv6>[0-9a-fA-F:]*:[0-9a-fA-F:]+)';
  'label_replace(label_replace(%s, "nginx_host", "${ipv6}${name}${bare_ipv6}", "instance", %s), "nginx_host", "$1", "nginx_target_host", "(.+)")' % [expr, std.manifestJsonMinified(address)];
local trafficRatio(metricName, detail, dimensions, extra, byHost=false) =
  local count(codeMatcher) = 'sum by (%s) (%s)' % [
    dimensions,
    local count = perProcess('increase(%s[5m])' % metric(metricName, [extra, codeMatcher]), identity + ', code, ' + detail, byHost);
    if byHost then machine(count) else count,
  ];
  '%s / (%s >= 20) > 0.05' % [count('code="5xx"'), count('code=~"[1-5]xx"')];

local allValues = { allValue: '.*', current: { text: 'All', value: '$__all' } };
local mixin =
  (import 'dnation-kubernetes-monitoring/jsonnet/dashboards/apps/nginx-vts.libsonnet') +
  (import 'dnation-kubernetes-monitoring/jsonnet/dashboards/apps/nginx-vts-enhanced.libsonnet') +
  (import 'dnation-kubernetes-monitoring/jsonnet/dashboards/grafana-templates.libsonnet') +
  config.mergeConfig(config.defaultConfig, { grafanaDashboards: { isLoki: false } }) + {
    grafanaTemplates+: {
      datasourceTemplate():: super.datasourceTemplate() {
        current+: { text: 'Prometheus', value: 'prometheus' },
      },
      clusterTemplate(query):: super.clusterTemplate(query) + allValues { includeAll: true, multi: true },
      namespaceTemplate(query):: super.namespaceTemplate(query) + allValues,
      podTemplate(query):: super.podTemplate(query) + allValues,
    },
  };
// Restrict the upstream sum's input, before it drops the pod identity.
local scopeResource(expr) =
  assert std.startsWith(expr, 'sum(') && std.endsWith(expr, ')') : 'Unrecognized VTS resource query: ' + expr;
  local parts = std.splitLimit(expr, ') by (', 1);
  local podFilter = ' and on (cluster, namespace, pod) (%s or %s)' % [
    vts('active', dashboardScope + ', namespace!="", pod!=""'),
    metric('nginx_up', ['namespace!=""', 'pod!=""'], dashboardScope),
  ];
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
  ] + [
    rule('NginxStubStatusScrapeFailed',
         '(' + available() + ') == 0',
         '5m',
         'The NGINX exporter cannot read status for {{ $labels.instance }}.',
         'Check the stub_status endpoint, the exporter scrape URI and access rules.'),
    rule('NginxConnectionsDropped',
         rejectedConnections,
         '5m',
         'NGINX is dropping accepted connections at {{ $labels.instance }}.',
         'Check worker_connections, open-file limits and NGINX error logs.'),
    rule('NginxVTSHostErrorsHigh',
         trafficRatio('nginx_vts_server_requests_total', 'host', 'cluster, namespace, nginx_host, host', 'host!="*", host!=""', byHost=true),
         '5m',
         'NGINX is returning sustained 5xx responses for {{ $labels.host }} on {{ $labels.nginx_host }}.',
         'Inspect the virtual host error logs and compare the NGINX processes serving it.'),
    rule('NginxVTSUpstreamBackendErrorsHigh',
         trafficRatio('nginx_vts_upstream_requests_total', 'upstream, backend', identity + ', upstream, backend', 'upstream!="", backend!=""'),
         '5m',
         'NGINX is observing sustained 5xx responses for {{ $labels.upstream }} backend {{ $labels.backend }}.',
         'Inspect backend errors and upstream retry behavior at {{ $labels.instance }}.'),
  ],
}];

local overviewPanel(panel, id, title, description, expr, unit, legend) = panel {
  id: id,
  title: title,
  description: description,
  gridPos+: { y: 0, h: 7, w: 8, x: (id - 100) * 8 },
  fieldConfig+: { defaults+: { unit: unit, min: 0 } },
  targets: [panel.targets[0] { expr: expr, legendFormat: legend }],
};
local dashboardExpr(expr) = std.strReplace(expr, 'cluster="$cluster"', 'cluster=~"$cluster"');
{
  'nginx-vts-alert-rules.yaml': std.manifestYamlDoc({ groups: alertGroups }) + '\n',
  'nginx-vts-grafana-alerts.yaml': std.manifestYamlDoc(grafanaAlerts(alertGroups, 'NGINX VTS')) + '\n',
} + {
  local dashboard = mixin.grafanaDashboards[name],
  ['nginx-vts-dashboards/' + name + '.json']: std.manifestJsonEx(
    dashboard {
      local connectionPanel = [panel for panel in dashboard.panels if panel.title == 'Server Connections'][0],
      panels: [
        overviewPanel(connectionPanel,
                      100,
                      'NGINX status',
                      '1 indicates a VTS response or a successful stub_status scrape. Missing samples indicate unknown status.',
                      available(dashboardScope),
                      'short',
                      '{{cluster}} {{namespace}} {{instance}}'),
        overviewPanel(connectionPanel,
                      101,
                      'Total requests',
                      'Process-wide HTTP request rate. Use the VTS status-class panel to inspect selected virtual hosts.',
                      requests(dashboardScope),
                      'reqps',
                      '{{cluster}} {{namespace}} {{instance}}'),
        overviewPanel(connectionPanel,
                      102,
                      'Requests by host',
                      'Total HTTP request rate across NGINX processes on each machine.',
                      'sum by (cluster, namespace, nginx_host) (%s)' % machine(requests(dashboardScope, keepHost=true)),
                      'reqps',
                      '{{cluster}} {{namespace}} {{nginx_host}}'),
      ] + [
        (if std.member(['CPU Usage', 'Memory Usage', 'Transmit/Receive Bandwidth', 'Transmit/Receive Drops'], panel.title) && panel.type == 'timeseries' then
           panel {
             targets: [
               target {
                 expr: scopeResource(super.expr),
               } + (if std.member(['Transmit/Receive Bandwidth', 'Transmit/Receive Drops'], panel.title) then {
                      expr: std.strReplace(super.expr, ') by (pod)', ') by (cluster, namespace, pod)'),
                      legendFormat: std.strReplace(super.legendFormat, '{{pod}}', '{{cluster}} {{namespace}}/{{pod}}'),
                    } else {})
               for target in panel.targets
             ],
           }
         else if panel.title == 'Server Connections' then
           panel {
             targets: [super.targets[0] { expr: connections(dashboardScope), legendFormat: '{{cluster}} {{namespace}} {{instance}} {{status}}' }],
           }
         else if panel.type == 'timeseries' && panel.title == 'Upstream Backend Response' then
           panel {
             targets: [
               std.objectRemoveKey(target, 'legendFormat') { expr: backendResponse(target.expr) }
               for target in super.targets
             ],
           }
         else panel) {
          gridPos+: { y: panel.gridPos.y + 7 },
          [if std.objectHas(panel, 'targets') then 'targets']: [
            target {
              expr: dashboardExpr(
                if std.member(['Server Cache', 'Server Requests', 'Server Bytes'], panel.title) then
                  std.strReplace(target.expr, 'host=~"^$host$"', 'host=~"^$host$", host!="*"')
                else target.expr
              ),
            }
            for target in super.targets
          ],
        }
        for panel in super.panels
      ],
      templating+: {
        list: [
          if std.member(['cluster', 'job', 'namespace', 'pod'], variable.name) then
            variable + allValues {
              query: if variable.name == 'cluster' then 'label_values({%s}, cluster)' % discovery
              else dashboardExpr(std.strReplace(variable.query, 'nginx_vts_server_bytes_total{', '{' + discovery + ', ')),
            }
          else if variable.name == 'host' then
            variable + allValues { query: dashboardExpr(std.strReplace(variable.query, '}, host)', ', host!="*"}, host)')) }
          else if variable.name == 'upstream' then
            variable + allValues { query: dashboardExpr(variable.query) }
          else variable
          for variable in dashboard.templating.list
        ],
      },
    },
    '  '
  ) + '\n'
  for name in std.objectFields(mixin.grafanaDashboards)
}
