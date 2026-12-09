local targets = import 'targets.libsonnet';
local inventory(job) = 'targets/' + job + '.json';
local useAlertmanager = std.extVar('engine') == 'prometheus';

{
  ['prometheus/' + inventory(job)]: '[]\n'
  for job in targets.jobs
} + {
  [if useAlertmanager then 'prometheus/alertmanagers.json']: '[]\n',
  'prometheus/prometheus.yml': std.manifestYamlDoc({
    rule_files: ['rules/*.yaml'],
    scrape_configs: [
      targets.scrapes[job] {
        job_name: job,
        file_sd_configs: [{ files: [inventory(job)] }],
      }
      for job in targets.jobs
    ],
    [if useAlertmanager then 'alerting']: {
      alertmanagers: [{ file_sd_configs: [{ files: ['alertmanagers.json'] }] }],
    },
  }) + '\n',
  'grafana/provisioning/dashboards/classic.yaml': std.manifestYamlDoc({
    apiVersion: 1,
    providers: [{
      name: 'observability-classic',
      type: 'file',
      disableDeletion: true,
      updateIntervalSeconds: 30,
      options: { path: '/var/lib/grafana/dashboards', foldersFromFilesStructure: true },
    }],
  }) + '\n',
  'grafana/provisioning/datasources/prometheus.yaml': std.manifestYamlDoc({
    apiVersion: 1,
    datasources: [{
      name: 'Prometheus',
      uid: 'prometheus',
      type: 'prometheus',
      access: 'proxy',
      url: '$PROMETHEUS_URL',
      editable: false,
    }],
  }) + '\n',
}
