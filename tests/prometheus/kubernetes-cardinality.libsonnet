local jobs = import '../../mixins/jobs.libsonnet';
local fixture = import 'fixture.libsonnet';
local labels(fields) = '{' + std.join(',', [key + '=' + std.escapeStringJson(fields[key]) for key in std.objectFields(fields)]) + '}';
local series(metric, fields, values, job=jobs.names['kube-state-metrics']) = [metric + labels(fields { job: job }), values];
local statefulset(cluster, namespace, statefulset, instance, current='old', desired='3x24', updated='1x24') =
  local identity = { cluster: cluster, namespace: namespace, statefulset: statefulset, instance: instance };
  [
    series('kube_statefulset_status_current_revision', identity { revision: current }, '1x24'),
    series('kube_statefulset_status_update_revision', identity { revision: 'new' }, '1x24'),
    series('kube_statefulset_replicas', identity, desired),
    series('kube_statefulset_status_replicas_updated', identity, updated),
  ];
local replicas = ['ksm-a', 'ksm-b'];
local ownerRows(kind, key, controller, owner, namespace='edge', cluster='east') = [
  series('kube_' + kind + '_owner', { cluster: cluster, namespace: namespace, [key]: owner.object, owner_kind: owner.kind, owner_name: owner.name, [if controller != null then 'owner_is_controller']: controller, instance: instance }, '1x3')
  for instance in replicas
];
local pods(kind, name, namespace='edge', cluster='east') = [
  series('kube_pod_owner', { cluster: cluster, namespace: namespace, pod: name + '-pod', owner_kind: kind, owner_name: name, owner_is_controller: 'true', instance: instance }, '1x3')
  for instance in replicas
];
local owner(kind, object, name) = { kind: kind, object: object, name: name };
local result(namespace, cluster, pod, workload, kind) = [labels({ namespace: namespace, cluster: cluster, pod: pod + '-pod', workload: workload, workload_type: kind }), 1];
local ruleFiles = ['../../rendered/kubernetes-alert-rules.yaml', '../../rendered/kubernetes-recording-rules.yaml'];
fixture.buildRuleCase(ruleFiles)('StatefulSet rollout evaluation is stable across replicated exporters and omits discordance',
                                 std.flattenArrays([
                                   statefulset('east', 'edge', 'stuck', instance) +
                                   statefulset('west', 'edge', 'stuck', instance, current='new', updated='3x24') +
                                   statefulset('east', 'other', 'stuck', instance, current='new', updated='3x24') +
                                   statefulset('east', 'edge', 'progress', instance, updated='1x16 2x7') +
                                   statefulset('east', 'edge', 'discordant-revision', instance, current=if instance == 'ksm-a' then 'old' else 'new') +
                                   statefulset('east', 'edge', 'discordant-count', instance, updated=if instance == 'ksm-a' then '1x24' else '2x24')
                                   for instance in replicas
                                 ]),
                                 [],
                                 [
                                   fixture.query('count by (cluster, namespace, statefulset) (ALERTS{alertname="KubeStatefulSetUpdateNotRolledOut",alertstate="firing"})', '14m', []),
                                   fixture.query('count by (cluster, namespace, statefulset) (ALERTS{alertname="KubeStatefulSetUpdateNotRolledOut",alertstate="firing"})', '19m', [[labels({ cluster: 'east', namespace: 'edge', statefulset: 'stuck' }), 1]]),
                                 ])
+ fixture.buildRuleCase(ruleFiles)('generic workload ownership selects real controller or a single unambiguous fallback',
                                   pods('Job', 'job') +
                                   ownerRows('job', 'job_name', 'true', owner('JobSet', 'job', 'controller')) +
                                   ownerRows('job', 'job_name', 'false', owner('Workflow', 'job', 'reference')) +
                                   pods('Job', 'fallback') +
                                   ownerRows('job', 'job_name', 'false', owner('Workflow', 'fallback', 'singleton')) +
                                   pods('Job', 'legacy') +
                                   ownerRows('job', 'job_name', null, owner('Workflow', 'legacy', 'legacy-singleton')) +
                                   [series('kube_job_owner', { cluster: 'east', namespace: 'edge', job_name: 'legacy', owner_kind: 'JobSet', owner_name: 'decoy', owner_is_controller: 'true' }, '1x3', job=fixture.jobName('wrong-exporter'))] +
                                   pods('Job', 'fallback', namespace='other') +
                                   ownerRows('job', 'job_name', 'false', owner('Workflow', 'fallback', 'other-singleton'), namespace='other') +
                                   pods('Job', 'job', cluster='west') +
                                   ownerRows('job', 'job_name', 'true', owner('JobSet', 'job', 'west-controller'), cluster='west') +
                                   pods('Job', 'conflict') +
                                   ownerRows('job', 'job_name', 'true', owner('JobSet', 'conflict', 'controller-a')) +
                                   ownerRows('job', 'job_name', 'true', owner('JobSet', 'conflict', 'controller-b')) +
                                   pods('ReplicaSet', 'rs') +
                                   ownerRows('replicaset', 'replicaset', 'true', owner('Rollout', 'rs', 'rollout')) +
                                   ownerRows('replicaset', 'replicaset', 'false', owner('Workflow', 'rs', 'reference')) +
                                   pods('Job', 'ambiguous') +
                                   ownerRows('job', 'job_name', 'false', owner('Workflow', 'ambiguous', 'one')) +
                                   ownerRows('job', 'job_name', 'false', owner('Workflow', 'ambiguous', 'two')),
                                   [],
                                   [
                                     fixture.query('sum by (cluster, namespace, pod, workload, workload_type) (namespace_workload_pod:kube_pod_owner:relabel{workload_type=~"JobSet|Workflow|Rollout"})', '2m', [
                                       result('edge', 'east', 'job', 'controller', 'JobSet'),
                                       result('edge', 'east', 'fallback', 'singleton', 'Workflow'),
                                       result('edge', 'east', 'legacy', 'legacy-singleton', 'Workflow'),
                                       result('other', 'east', 'fallback', 'other-singleton', 'Workflow'),
                                       result('edge', 'west', 'job', 'west-controller', 'JobSet'),
                                       result('edge', 'east', 'rs', 'rollout', 'Rollout'),
                                     ]),
                                   ])
+ fixture.buildRuleCase(ruleFiles)('pod capacity alerts survive overlapping kubelet node identities',
                                   [
                                     series('kubelet_running_pods', { cluster: 'east', instance: 'stable', replica: replica }, '96x36', job=jobs.name('kubelet'))
                                     for replica in ['a', 'b']
                                   ] + [
                                     series('kubelet_node_name', { cluster: 'east', instance: 'stable', node: 'node-a', replica: replica }, '1x36', job=jobs.name('kubelet'))
                                     for replica in ['a', 'b']
                                   ] + [
                                     series('kubelet_running_pods', { cluster: cluster, instance: 'reused' }, '96x36', job=jobs.name('kubelet'))
                                     for cluster in ['east', 'west']
                                   ] + [
                                     series('kubelet_node_name', { cluster: 'east', instance: 'reused', node: 'old' }, '1x19 stale', job=jobs.name('kubelet')),
                                     series('kubelet_node_name', { cluster: 'east', instance: 'reused', node: 'new' }, '1x36', job=jobs.name('kubelet')),
                                     series('kubelet_node_name', { cluster: 'west', instance: 'reused', node: 'west-node' }, '1x36', job=jobs.name('kubelet')),
                                     series('kubelet_running_pods', { cluster: 'west', instance: 'healthy' }, '95x36', job=jobs.name('kubelet')),
                                     series('kubelet_node_name', { cluster: 'west', instance: 'healthy', node: 'healthy' }, '1x36', job=jobs.name('kubelet')),
                                   ] + [
                                     series('kube_node_status_capacity', { cluster: node.cluster, node: node.name, resource: 'pods', instance: instance }, '100x36')
                                     for node in [
                                       { cluster: 'east', name: 'node-a' },
                                       { cluster: 'east', name: 'old' },
                                       { cluster: 'east', name: 'new' },
                                       { cluster: 'west', name: 'west-node' },
                                       { cluster: 'west', name: 'healthy' },
                                     ]
                                     for instance in replicas
                                   ],
                                   [],
                                   local firing = 'count by (cluster, instance, node) (ALERTS{alertname="KubeletTooManyPods",alertstate="firing"})';
                                   local stable = [
                                     [labels({ cluster: 'east', instance: 'stable', node: 'node-a' }), 1],
                                     [labels({ cluster: 'west', instance: 'reused', node: 'west-node' }), 1],
                                   ];
                                   [
                                     fixture.query(firing, '16m', stable),
                                     fixture.query(firing, '36m', stable + [[labels({ cluster: 'east', instance: 'reused', node: 'new' }), 1]]),
                                   ])
+ fixture.buildRuleCase(ruleFiles)('node eviction survives replicated scrapes and overlapping node identities',
                                   [
                                     ['kubelet_evictions{' + fixture.job('kubelet') + ',cluster="east",instance="stable",eviction_signal="memory.available",replica="a"}', '0+60x17'],
                                     ['kubelet_evictions{' + fixture.job('kubelet') + ',cluster="east",instance="stable",eviction_signal="memory.available",replica="b"}', '0+60x17'],
                                     ['kubelet_node_name{' + fixture.job('kubelet') + ',cluster="east",instance="stable",node="node-a",replica="a"}', '1x17'],
                                     ['kubelet_node_name{' + fixture.job('kubelet') + ',cluster="east",instance="stable",node="node-a",replica="b"}', '1x17'],
                                     ['kubelet_evictions{' + fixture.job('kubelet') + ',cluster="east",instance="reused",eviction_signal="memory.available"}', '0+60x17'],
                                     ['kubelet_node_name{' + fixture.job('kubelet') + ',cluster="east",instance="reused",node="old"}', '1x15 stale'],
                                     ['kubelet_node_name{' + fixture.job('kubelet') + ',cluster="east",instance="reused",node="new"}', '1x17'],
                                     ['kubelet_evictions{' + fixture.job('kubelet') + ',cluster="west",instance="reused",eviction_signal="memory.available"}', '0+60x17'],
                                     ['kubelet_node_name{' + fixture.job('kubelet') + ',cluster="west",instance="reused",node="other"}', '1x17'],
                                   ],
                                   [],
                                   [
                                     fixture.query('count by (cluster, node) (ALERTS{alertname="KubeNodeEviction",alertstate="firing"})', '15m', [[labels({ cluster: 'east', node: 'node-a' }), 1], [labels({ cluster: 'west', node: 'other' }), 1]]),
                                     fixture.query('count by (cluster, node) (ALERTS{alertname="KubeNodeEviction",alertstate="firing"})', '17m', [[labels({ cluster: 'east', node: 'node-a' }), 1], [labels({ cluster: 'east', node: 'new' }), 1], [labels({ cluster: 'west', node: 'other' }), 1]]),
                                   ])
+ fixture.buildRuleCase(ruleFiles)('pod startup latency alerts survive overlapping kubelet node identities',
                                   local kubelet = jobs.name('kubelet');
                                   local buckets(cluster, instance, replica, fast=false) = [
                                     series('kubelet_pod_worker_duration_seconds_bucket',
                                            { cluster: cluster, instance: instance, replica: replica, operation_type: 'create', le: bound },
                                            if bound == '60' && !fast then '0x36' else '0+60x36',
                                            job=kubelet)
                                     for bound in ['60', '100', '+Inf']
                                   ];
                                   local node(cluster, instance, name, replica, values='1x36') =
                                     series('kubelet_node_name', { cluster: cluster, instance: instance, node: name, replica: replica }, values, job=kubelet);
                                   std.flattenArrays([buckets('east', 'stable', replica) + [node('east', 'stable', 'node-a', replica)] for replica in ['a', 'b']]) +
                                   buckets('east', 'reused', 'a') +
                                   buckets('west', 'reused', 'a') +
                                   buckets('west', 'fast', 'a', fast=true) + [
                                     node('east', 'reused', 'old', 'a', '1x19 stale'),
                                     node('east', 'reused', 'new', 'b'),
                                     node('west', 'reused', 'other', 'a'),
                                     node('west', 'fast', 'fast', 'a'),
                                   ],
                                   [],
                                   local firing = 'count by (cluster, instance, node) (ALERTS{alertname="KubeletPodStartUpLatencyHigh",alertstate="firing"})';
                                   local stable = [
                                     [labels({ cluster: 'east', instance: 'stable', node: 'node-a' }), 1],
                                     [labels({ cluster: 'west', instance: 'reused', node: 'other' }), 1],
                                   ];
                                   [
                                     fixture.query(firing, '16m', stable),
                                     fixture.query(firing, '36m', stable + [[labels({ cluster: 'east', instance: 'reused', node: 'new' }), 1]]),
                                   ])
+ fixture.buildRuleCase(ruleFiles)('PLEG quantiles survive overlapping node identities',
                                   local kubelet = jobs.name('kubelet');
                                   local buckets(cluster, instance, replica) = [
                                     series('kubelet_pleg_relist_duration_seconds_bucket',
                                            { cluster: cluster, instance: instance, replica: replica, le: bound },
                                            if bound == '10' then '0x15' else '0+60x15',
                                            job=kubelet)
                                     for bound in ['10', '20', '+Inf']
                                   ];
                                   local node(cluster, instance, name, replica, values='1x15') =
                                     series('kubelet_node_name', { cluster: cluster, instance: instance, node: name, replica: replica }, values, job=kubelet);
                                   std.flattenArrays([buckets('east', 'stable', replica) + [node('east', 'stable', 'node-a', replica)] for replica in ['a', 'b']]) +
                                   buckets('east', 'reused', 'a') +
                                   buckets('west', 'reused', 'a') + [
                                     node('east', 'reused', 'old', 'a', '1x7 stale'),
                                     node('east', 'reused', 'new', 'b'),
                                     node('west', 'reused', 'other', 'a'),
                                   ],
                                   [],
                                   local record = 'node_quantile:kubelet_pleg_relist_duration_seconds:histogram_quantile';
                                   local firing = 'count by (cluster, instance, node) (ALERTS{alertname="KubeletPlegDurationHigh",alertstate="firing"})';
                                   local stable = [
                                     { cluster: 'east', instance: 'stable', node: 'node-a' },
                                     { cluster: 'west', instance: 'reused', node: 'other' },
                                   ];
                                   local recovered = stable + [{ cluster: 'east', instance: 'reused', node: 'new' }];
                                   local values(nodes) = [
                                     [record + labels(identity { quantile: quantile.label }), quantile.value]
                                     for identity in nodes
                                     for quantile in [{ label: '0.99', value: 19.9 }, { label: '0.9', value: 19 }, { label: '0.5', value: 15 }]
                                   ];
                                   [
                                     fixture.query(record, '7m', values(stable)),
                                     fixture.query(record, '15m', values(recovered)),
                                     fixture.query(firing, '7m', [[labels(identity), 1] for identity in stable]),
                                     fixture.query(firing, '15m', [[labels(identity), 1] for identity in recovered]),
                                   ])
