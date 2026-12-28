local jobs = import 'jobs.libsonnet';
local mixin = (import 'kubernetes-mixin/mixin.libsonnet') + {
  _config+:: {
    datasourceName: 'prometheus',
    cadvisorSelector: jobs.selector('cadvisor'),
    kubeletSelector: jobs.selector('kubelet'),
    kubeStateMetricsSelector: jobs.selector('kube-state-metrics'),
    nodeExporterSelector: jobs.selector('node-exporter'),
    kubeSchedulerSelector: jobs.selector('kube-scheduler'),
    kubeControllerManagerSelector: jobs.selector('kube-controller-manager'),
    kubeApiserverSelector: jobs.selector('kube-apiserver'),
    kubeProxySelector: jobs.selector('kube-proxy'),
    windowsExporterSelector: jobs.selector('kubernetes-windows-exporter'),
    notKubeDnsCoreDnsSelector: jobs.selectors(['kube-dns', 'coredns'], negative=true),
  },
};
local grafanaAlerts = import 'grafana-alerts.libsonnet';
local alertGroups = [
  group {
    interval: std.get(group, 'interval', '1m'),
    rules: [rule { labels+: { owner: 'prometheus' } } for rule in group.rules],
  }
  for group in mixin.prometheusAlerts.groups
];
local apiCodeRecord = 'code_verb:apiserver_request_total:increase1h';
local recordingGroups = [
  local adapted =
    if group.name == 'kube-apiserver-availability.rules' then
      local codeRules = [rule for rule in group.rules if rule.record == apiCodeRecord];
      group {
        rules: [rule for rule in group.rules if rule.record != apiCodeRecord] + [
          codeRules[0] {
            expr: std.join('\n  or ', ['(' + std.stripChars(rule.expr, '\n') + ')' for rule in codeRules]) + '\n',
          },
        ],
      }
    else group;
  adapted { interval: std.get(adapted, 'interval', '1m') }
  for group in mixin.prometheusRules.groups
];

{
  'kubernetes-recording-rules.yaml': std.manifestYamlDoc({ groups: recordingGroups }) + '\n',
  'kubernetes-alert-rules.yaml': std.manifestYamlDoc({ groups: alertGroups }) + '\n',
  'kubernetes-grafana-alerts.yaml': std.manifestYamlDoc(grafanaAlerts(alertGroups, 'Kubernetes', {
    KubePersistentVolumeInodesFillingUp: { uidStem: 'KubePVInodesFillingUp' },
    KubeletClientCertificateExpiration: { uidStem: 'KubeletClientCertExpiration' },
    KubeletServerCertificateExpiration: { uidStem: 'KubeletServerCertExpiration' },
  })) + '\n',
} + {
  local dashboard = mixin.grafanaDashboards[file],
  local panels = [
    if std.objectHasAll(panel, 'fieldConfig') && std.objectHas(std.get(panel.fieldConfig, 'defaults', {}), 'thresholds') then
      panel {
        fieldConfig+: {
          defaults+: {
            thresholds+: {
              steps: [std.objectRemoveKey(step, 'index') for step in super.steps],
            },
          },
        },
      }
    else panel
    for panel in dashboard.panels
  ],
  ['kubernetes-dashboards/' + file]: std.manifestJsonEx(dashboard { panels: panels }, '  ') + '\n'
  for file in std.objectFields(mixin.grafanaDashboards)
}
