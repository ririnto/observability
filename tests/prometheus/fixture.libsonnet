{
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
