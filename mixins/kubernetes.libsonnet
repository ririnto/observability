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
local ksm = jobs.selector('kube-state-metrics');
local statefulset = 'namespace, statefulset, job, cluster';
local stateMetric(metric, aggregation, identity=statefulset) = '%s by (%s) (%s{%s})' % [aggregation, identity, metric, ksm];
local agreed(metric) = '(%s == %s)' % [stateMetric(metric, 'max'), stateMetric(metric, 'min')];
local current = stateMetric('kube_statefulset_status_current_revision', 'max', statefulset + ', revision');
local update = stateMetric('kube_statefulset_status_update_revision', 'max', statefulset + ', revision');
local block(lines) = '(\n' + std.join('\n', ['  ' + line for line in std.split(std.join('\n', lines), '\n')]) + '\n)';
local singleton(expr, identity) = block([expr, 'and on (%s) (count by (%s) (%s) == 1)' % [identity, identity, expr]]);
local revisionMismatch = 'max by (%s) (%s unless %s)' % [statefulset, singleton(current, statefulset), update];
local rolloutStuck = block([
  revisionMismatch,
  'and on (%s) (count by (%s) (%s) == 1)' % [statefulset, statefulset, update],
]) + '\n* on (%s) ' % statefulset + block([
  agreed('kube_statefulset_replicas'),
  '!= ' + agreed('kube_statefulset_status_replicas_updated'),
]) + '\nand on (%s) (max by (%s) (changes(kube_statefulset_status_replicas_updated{%s}[5m])) == 0)\n' % [statefulset, statefulset, ksm];
local kubelet = jobs.selector('kubelet');
local nodeIdentity = singleton('max by (cluster, instance, node) (kubelet_node_name{%s})' % kubelet, 'cluster, instance');
local nodeEviction = '0 < sum by (cluster, eviction_signal, instance) (rate(kubelet_evictions{%s}[15m]))\n* on (cluster, instance) group_left(node) ' % kubelet + nodeIdentity + '\n';
local nodePodCapacity = '0.95 < ' + block([
  'max by (cluster, instance) (1 < kubelet_running_pods{%s})' % kubelet,
  '* on (cluster, instance) group_left(node) ' + nodeIdentity,
]) + '\n/ on (cluster, node) group_left()\nmax by (cluster, node) (kube_node_status_capacity{%s, resource="pods"} != 1)\n' % ksm;
local podStartupLatency = |||
  60
  < histogram_quantile(0.99,
    sum by (cluster, instance, le) (
      topk by (cluster, instance, le, operation_type) (1,
        rate(kubelet_pod_worker_duration_seconds_bucket{%s}[5m])
      )
    )
  )
||| % kubelet + '* on (cluster, instance) group_left(node) ' + nodeIdentity + '\n';
local ownerIdentity(key) = 'cluster, namespace, ' + key;
local groupedOwners(metric, key, filter='') = 'group by (%s, owner_kind, owner_name) (%s{%s%s})' % [ownerIdentity(key), metric, ksm, filter];
// Deduplicate exporter replicas, prefer a unique controller, and keep singleton owner references from older exports.
local selectedOwners(metric, key) =
  local identity = ownerIdentity(key);
  local all = groupedOwners(metric, key);
  local controller = groupedOwners(metric, key, ',owner_is_controller="true"');
  block([singleton(controller, identity), 'or ' + block([singleton(all, identity), 'unless on (%s) %s' % [identity, controller]])]);
local eligibleOwners(metric, key, filter) = block([groupedOwners(metric, key, filter), 'and ' + selectedOwners(metric, key)]);
local parentOwner(kind, key, filter) =
  local pod = eligibleOwners('kube_pod_owner', 'pod', ',owner_kind="%s"' % kind);
  local parents = eligibleOwners('kube_' + std.asciiLower(kind) + '_owner', key, filter);
  local assigned = 'group by (cluster, namespace, pod, %s) (label_join(%s, "%s", "", "owner_name"))' % [key, pod, key];
  local joined = block([assigned, '* on (%s) group_left(owner_kind, owner_name)' % ownerIdentity(key), parents]);
  'label_join(label_join(%s, "workload", "", "owner_name"), "workload_type", "", "owner_kind")' % joined;
local genericOwner =
  local direct = eligibleOwners('kube_pod_owner', 'pod', ',owner_kind!="ReplicaSet",owner_kind!="DaemonSet",owner_kind!="StatefulSet",owner_kind!="Job",owner_kind!="Node",owner_kind!=""');
  'group by (cluster, namespace, workload, workload_type, pod) ' + block([
    parentOwner('Job', 'job_name', ',owner_kind!="Pod",owner_kind!=""'),
    'or ' + parentOwner('ReplicaSet', 'replicaset', ',owner_kind!="Deployment",owner_kind!=""'),
    'or label_join(label_join(%s, "workload", "", "owner_name"), "workload_type", "", "owner_kind")' % direct,
  ]) + '\n';
local grafanaAlerts = import 'grafana-alerts.libsonnet';
local alertGroups = [
  group {
    interval: std.get(group, 'interval', '1m'),
    rules: [
      rule { labels+: { owner: 'prometheus' } } +
      (if rule.alert == 'KubeStatefulSetUpdateNotRolledOut' then { expr: rolloutStuck }
       else if rule.alert == 'KubeNodeEviction' then { expr: nodeEviction }
       else if rule.alert == 'KubeletTooManyPods' then { expr: nodePodCapacity }
       else if rule.alert == 'KubeletPodStartUpLatencyHigh' then { expr: podStartupLatency }
       else {})
      for rule in group.rules
    ],
  }
  for group in mixin.prometheusAlerts.groups
];
local apiCodeRecord = 'code_verb:apiserver_request_total:increase1h';
local plegRecord = 'node_quantile:kubelet_pleg_relist_duration_seconds:histogram_quantile';
local plegLatency(quantile) = 'histogram_quantile' + block([
  quantile + ',',
  'sum(rate(kubelet_pleg_relist_duration_seconds_bucket{%s}[5m])) by (cluster, instance, le)' % kubelet,
  '* on (cluster, instance) group_left(node) ' + nodeIdentity,
]) + '\n';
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
    else if group.name == 'k8s.rules.pod_owner' then group {
      rules: [
        if rule.record == 'namespace_workload_pod:kube_pod_owner:relabel' && !std.objectHas(rule, 'labels') then rule { expr: genericOwner } else rule
        for rule in group.rules
      ],
    }
    else if group.name == 'kubelet.rules' then group {
      rules: [
        if rule.record == plegRecord then rule { expr: plegLatency(rule.labels.quantile) } else rule
        for rule in group.rules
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
