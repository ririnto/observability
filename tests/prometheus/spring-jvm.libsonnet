local dashboard = import '../../rendered/platform-dashboards/spring-jvm-memory.json';
local fixture = import 'fixture.libsonnet';
local expression(panel, target, pool, id, group='operations', application='worker', instance='worker:8080') =
  std.foldl(
    function(expr, replacement) std.strReplace(expr, replacement[0], replacement[1]),
    [
      ['$application_group', group],
      ['$application_name', application],
      ['$instance', instance],
      ['$' + pool, id],
    ],
    dashboard.panels[panel].targets[target].expr
  );
local labels(cluster, pool) = '{application_group="operations",application_name="worker",instance="worker:8080",cluster="%s",namespace="edge",id="%s"}' % [cluster, pool];
local query(panel, target, pool, id, time, metric, samples) = fixture.query(expression(panel, target, pool, id), time, [
  [metric + labels(sample[0], id), sample[1]]
  for sample in samples
]);
fixture.buildRuleCase(['../../rendered/jvm-pool-recording-rules.yaml'])('pool metrics prefer present Spring values and fall back per exact JVM and metric', [
  ['jvm_memory_used_bytes{' + fixture.job('spring-actuator') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",area="heap",id="G1 Eden Space"}', '0x3 stale'],
  ['jvm_memory_max_bytes{' + fixture.job('spring-actuator') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",area="heap",id="G1 Eden Space"}', '-1x5'],
  ['jvm_memory_pool_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="G1 Eden Space"}', '99x5'],
  ['jvm_memory_pool_bytes_used{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="G1 Eden Space"}', '98x5'],
  ['jvm_memory_pool_committed_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="G1 Eden Space"}', '40x5'],
  ['jvm_memory_pool_bytes_committed{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="G1 Eden Space"}', '39x5'],
  ['jvm_memory_pool_max_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="G1 Eden Space"}', '100x5'],
  ['jvm_memory_used_bytes{' + fixture.job('spring-actuator') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",area="heap",id="ZHeap"}', '30x5'],
  ['jvm_memory_pool_bytes_used{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="Tenured Gen"}', '50x5'],
  ['jvm_memory_pool_bytes_max{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="Tenured Gen"}', '200x5'],
  ['jvm_memory_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",area="nonheap",id="Metaspace"}', '60x5'],
  ['jvm_memory_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",area="heap"}', '999x5'],
  ['jvm_memory_pool_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="west",namespace="edge",pool="G1 Eden Space"}', '77x5'],
  ['jvm_memory_pool_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="other",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="G1 Eden Space"}', '88x5'],
  ['jvm_memory_pool_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8081",cluster="east",namespace="edge",pool="G1 Eden Space"}', '89x5'],
  ['jvm_buffer_memory_used_bytes{' + fixture.job('spring-actuator') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",id="direct"}', '0x5'],
  ['jvm_buffer_pool_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="direct"}', '99x5'],
  ['jvm_buffer_pool_capacity_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="direct"}', '80x5'],
  ['jvm_buffer_pool_used_bytes{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="mapped"}', '10x5'],
  ['jvm_memory_pool_bytes_used{' + fixture.job('jvm-exporter') + ',instance="legacy:9404",pool="LegacyPool"}', '70x5'],
  ['jvm_memory_pool_bytes_committed{' + fixture.job('jvm-exporter') + ',application_group="operations",application_name="worker",instance="worker:8080",cluster="east",namespace="edge",pool="CommittedOnly"}', '25x5'],
], [], [
  query(0, 0, 'memory_pool', 'G1 Eden Space', '3m', 'target_jvm_memory_pool:used_bytes', [['east', 0], ['west', 77]]),
  query(0, 0, 'memory_pool', 'G1 Eden Space', '5m', 'target_jvm_memory_pool:used_bytes', [['east', 99], ['west', 77]]),
  query(0, 1, 'memory_pool', 'G1 Eden Space', '5m', 'target_jvm_memory_pool:committed_bytes', [['east', 40]]),
  query(0, 2, 'memory_pool', 'G1 Eden Space', '5m', 'target_jvm_memory_pool:max_bytes', []),
  query(0, 0, 'memory_pool', 'ZHeap', '5m', 'target_jvm_memory_pool:used_bytes', [['east', 30]]),
  query(0, 0, 'memory_pool', 'Tenured Gen', '5m', 'target_jvm_memory_pool:used_bytes', [['east', 50]]),
  query(0, 2, 'memory_pool', 'Tenured Gen', '5m', 'target_jvm_memory_pool:max_bytes', [['east', 200]]),
  query(0, 0, 'memory_pool', 'Metaspace', '5m', 'target_jvm_memory_pool:used_bytes', [['east', 60]]),
  query(0, 0, 'memory_pool', 'Unknown', '5m', 'target_jvm_memory_pool:used_bytes', []),
  query(0, 0, 'memory_pool', 'CommittedOnly', '5m', 'target_jvm_memory_pool:used_bytes', []),
  query(0, 1, 'memory_pool', 'CommittedOnly', '5m', 'target_jvm_memory_pool:committed_bytes', [['east', 25]]),
  query(1, 0, 'buffer_pool', 'direct', '5m', 'target_jvm_buffer_pool:used_bytes', [['east', 0]]),
  query(1, 1, 'buffer_pool', 'direct', '5m', 'target_jvm_buffer_pool:capacity_bytes', [['east', 80]]),
  query(1, 0, 'buffer_pool', 'mapped', '5m', 'target_jvm_buffer_pool:used_bytes', [['east', 10]]),
  fixture.query(expression(0, 0, 'memory_pool', 'LegacyPool', '.*', '.*', 'legacy:9404'), '5m', [
    ['target_jvm_memory_pool:used_bytes{instance="legacy:9404",id="LegacyPool"}', 70],
  ]),
])
