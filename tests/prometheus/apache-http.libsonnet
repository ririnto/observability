local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/apache-http-alert-rules.yaml']);

ruleCase('restart fires immediately below one minute only for Apache exporter', [
  ['apache_uptime_seconds_total{' + fixture.job('apache-exporter') + ',instance="apache:9117"}', '300 0 60'],
  ['apache_uptime_seconds_total{' + fixture.job('other') + ',instance="apache:9117"}', '300 0 0'],
], [
  fixture.alert('ApacheRestart', '0m'),
  fixture.alert('ApacheRestart', '1m', [fixture.firing({ job: fixture.jobName('apache-exporter'), instance: 'apache:9117', severity: 'info' }, 'Apache restart.', 'Apache has just been restarted on apache:9117.')]),
  fixture.alert('ApacheRestart', '2m'),
]) +

ruleCase('worker load waits for sustained saturation and resolves at the threshold', [
  ['apache_workers{' + fixture.job('apache-exporter') + ',instance="apache:9117",cluster="west",state="busy"}', '90x15 80'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="apache:9117",cluster="west",state="reply"}', '90x15 80'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="apache:9117",cluster="west",state="open_slot"}', '10x15 20'],
  ['apache_workers{' + fixture.job('apache-exporter') + ',instance="apache:9117",cluster="east",state="busy"}', '50x16'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="apache:9117",cluster="east",state="idle"}', '100x16'],
  ['apache_workers{' + fixture.job('other') + ',instance="apache:9117",cluster="east",state="busy"}', '100x16'],
  ['apache_scoreboard{' + fixture.job('other') + ',instance="apache:9117",cluster="east",state="reply"}', '100x16'],
  ['apache_workers{' + fixture.job('apache-exporter') + ',instance="invalid-scoreboard:9117",state="busy"}', '1x16'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="invalid-scoreboard:9117",state="open_slot"}', '0x16'],
], [
  fixture.alert('ApacheWorkersLoad', '14m'),
  fixture.alert('ApacheWorkersLoad', '15m', [fixture.firing({ job: fixture.jobName('apache-exporter'), instance: 'apache:9117', cluster: 'west', severity: 'warning' }, 'Apache workers load is too high.', 'Apache workers in busy state approach the max workers count 80% workers busy on apache:9117.\nThe current value is 90%.')]),
  fixture.alert('ApacheWorkersLoad', '16m'),
]) +

ruleCase('response time waits for sustained slow requests and resolves after recovery', [
  ['apache_duration_ms_total{' + fixture.job('apache-exporter') + ',instance="apache:9117"}', '0+6000x16 96000x8'],
  ['apache_accesses_total{' + fixture.job('apache-exporter') + ',instance="apache:9117"}', '0+1x25'],
  ['apache_duration_ms_total{' + fixture.job('apache-exporter') + ',instance="at-threshold:9117"}', '0+5000x25'],
  ['apache_accesses_total{' + fixture.job('apache-exporter') + ',instance="at-threshold:9117"}', '0+1x25'],
  ['apache_duration_ms_total{' + fixture.job('apache-exporter') + ',instance="idle:9117"}', '0+6000x25'],
  ['apache_accesses_total{' + fixture.job('apache-exporter') + ',instance="idle:9117"}', '1x25'],
  ['apache_duration_ms_total{' + fixture.job('other') + ',instance="apache:9117"}', '0+6000x25'],
  ['apache_accesses_total{' + fixture.job('other') + ',instance="apache:9117"}', '0+1x25'],
], [
  fixture.alert('ApacheResponseTimeTooHigh', '15m'),
  fixture.alert('ApacheResponseTimeTooHigh', '16m', [fixture.firing({ job: fixture.jobName('apache-exporter'), instance: 'apache:9117', severity: 'warning' }, 'Apache response time is too high.', 'Apache average response time is above the threshold of 5000 ms on apache:9117.\nThe current value is 6000 ms.')]),
  fixture.alert('ApacheResponseTimeTooHigh', '21m'),
])
+

ruleCase('worker saturation in one namespace is not averaged with an idle server', [
  ['apache_workers{' + fixture.job('apache-exporter') + ',instance="shared:9117",cluster="east",namespace="north",state="busy"}', '90x16'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="shared:9117",cluster="east",namespace="north",state="reply"}', '90x16'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="shared:9117",cluster="east",namespace="north",state="open_slot"}', '10x16'],
  ['apache_workers{' + fixture.job('apache-exporter') + ',instance="shared:9117",cluster="east",namespace="south",state="busy"}', '10x16'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="shared:9117",cluster="east",namespace="south",state="reply"}', '10x16'],
  ['apache_scoreboard{' + fixture.job('apache-exporter') + ',instance="shared:9117",cluster="east",namespace="south",state="open_slot"}', '90x16'],
], [], [
  fixture.query('count by(namespace,instance) (ALERTS{alertname="ApacheWorkersLoad",alertstate="firing"})', '15m', [['{namespace="north",instance="shared:9117"}', 1]]),
])
