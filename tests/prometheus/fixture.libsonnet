local jobs = import '../../mixins/jobs.libsonnet';
local names = std.objectValues(jobs.names);
{
  jobName(key)::
    if std.objectHas(jobs.names, key) then jobs.name(key)
    else [name for name in [key] + [key + '-fixture-decoy-' + std.toString(i) for i in std.range(1, std.length(names))] if !std.member(names, name)][0],

  job(key):: 'job=' + std.escapeStringJson(self.jobName(key)),

  jobRegex(key)::
    local quoted = std.escapeStringJson(if std.objectHas(jobs.names, key) then jobs.regex([key]) else self.jobName(key));
    std.substr(quoted, 1, std.length(quoted) - 2),

  buildRuleCase(ruleFiles)::
    function(name, series, evaluations, queries=[], interval='1m') {
      rule_files: ruleFiles,
      evaluation_interval: '1m',
      tests+: [{
        name: name,
        [if interval != null then 'interval']: interval,
        input_series: [{ series: sample[0], values: sample[1] } for sample in series],
        [if std.length(evaluations) > 0 then 'alert_rule_test']: evaluations,
        [if std.length(queries) > 0 then 'promql_expr_test']: queries,
      }],
    },

  alert(name, time, expected=null)::
    { alertname: name, eval_time: time, [if expected != null then 'exp_alerts']: expected },

  firing(labels, summary, description, annotations={})::
    { exp_labels: { owner: 'prometheus' } + labels, exp_annotations: { summary: summary, description: description } + annotations },

  query(expr, time, samples)::
    { expr: expr, eval_time: time, exp_samples: [{ labels: sample[0], value: sample[1] } for sample in samples] },
}
