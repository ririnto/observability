local jobs = import 'jobs.libsonnet';
local identity = 'cluster, namespace, instance, application_group, application_name, id';
local spring(metric, job='spring-actuator') =
  'max by (%s) (%s{%s,instance!="",id!=""})' % [identity, metric, jobs.selector(job)];
local exporter(metric) =
  'max by (%s) (label_replace(%s{%s,instance!="",pool!=""}, "id", "$1", "pool", "(.+)"))' % [identity, metric, jobs.selector('jvm-exporter')];
local prefer(metric, alternatives) =
  std.join(' or on (%s) ' % identity, [spring(metric)] + [exporter(name) for name in alternatives] + [spring(metric, 'jvm-exporter')]);
local memory = [
  {
    record: 'target_jvm_memory_pool:used_bytes',
    expr: prefer('jvm_memory_used_bytes', ['jvm_memory_pool_used_bytes', 'jvm_memory_pool_bytes_used']),
  },
  {
    record: 'target_jvm_memory_pool:committed_bytes',
    expr: prefer('jvm_memory_committed_bytes', ['jvm_memory_pool_committed_bytes', 'jvm_memory_pool_bytes_committed']),
  },
  {
    record: 'target_jvm_memory_pool:max_bytes',
    expr: prefer('jvm_memory_max_bytes', ['jvm_memory_pool_max_bytes', 'jvm_memory_pool_bytes_max']),
  },
];
local buffer = [
  {
    record: 'target_jvm_buffer_pool:used_bytes',
    expr: prefer('jvm_buffer_memory_used_bytes', ['jvm_buffer_pool_used_bytes']),
  },
  {
    record: 'target_jvm_buffer_pool:capacity_bytes',
    expr: prefer('jvm_buffer_total_capacity_bytes', ['jvm_buffer_pool_capacity_bytes']),
  },
];
local discovery(rules) = '__name__=~"%s"' % std.join('|', [rule.record for rule in rules]);
local datasource = { type: 'prometheus', uid: 'prometheus' };
local group = 'application_group=~"$application_group"';
local application = group + ',application_name=~"$application_name"';
local instance = application + ',instance=~"$instance"';
local variable(name, label, metric, selector, values, hidden=false) = {
  name: name,
  label: label,
  type: 'query',
  datasource: datasource,
  query: 'label_values(%s{%s}, %s)' % [metric, selector, values],
  refresh: 2,
  hide: if hidden then 2 else 0,
  multi: true,
  includeAll: true,
  [if !hidden then 'allValue']: '.*',
  current: { text: 'All', value: '$__all' },
  sort: 1,
};
local poolPanel(id, title, pool, rules) =
  local selector = instance + ',id=~"$%s"' % pool;
  {
    id: id,
    type: 'timeseries',
    title: title + ': $' + pool,
    datasource: datasource,
    gridPos: { x: 0, y: (id - 1) * 8, w: 12, h: 8 },
    repeat: pool,
    repeatDirection: 'h',
    description: 'Spring metrics take precedence for the same target and pool. Missing data does not imply health.',
    fieldConfig: { defaults: { unit: 'bytes', min: 0 }, overrides: [] },
    options: { legend: { showLegend: true, displayMode: 'list', placement: 'bottom' } },
    targets: std.mapWithIndex(function(i, rule) {
      refId: ['A', 'B', 'C'][i],
      datasource: datasource,
      expr: '%s{%s}%s' % [rule.record, selector, if rule.record == 'target_jvm_memory_pool:max_bytes' then ' > 0' else ''],
      range: true,
    }, rules),
  };
{
  'jvm-pool-recording-rules.yaml': std.manifestYamlDoc({
    groups: [{ name: 'jvm-pools', interval: '1m', rules: memory + buffer }],
  }) + '\n',
  'platform-dashboards/spring-jvm-memory.json': std.manifestJsonEx({
    uid: 'obs-spring-jvm-memory',
    title: 'JVM memory pools',
    description: 'Pools are discovered from Spring Actuator and JMX Exporter metrics, with Spring preferred for the same JVM. Pool names are shown without guessing a memory area.',
    schemaVersion: 38,
    tags: ['observability'],
    time: { from: 'now-6h', to: 'now' },
    refresh: '1m',
    templating: {
      list: [
        variable('application_group', 'Application group', '', discovery(memory + buffer), 'application_group'),
        variable('application_name', 'Application', '', discovery(memory + buffer) + ',' + group, 'application_name'),
        variable('instance', 'Instance', '', discovery(memory + buffer) + ',' + application, 'instance'),
        variable('memory_pool', 'Memory pool', '', discovery(memory) + ',' + instance, 'id', true),
        variable('buffer_pool', 'Buffer pool', '', discovery(buffer) + ',' + instance, 'id', true),
      ],
    },
    panels: [
      poolPanel(1, 'Memory', 'memory_pool', memory),
      poolPanel(2, 'Buffer memory', 'buffer_pool', buffer),
    ],
  }, '  ') + '\n',
}
