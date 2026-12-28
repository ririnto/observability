local jobs = import 'jobs.libsonnet';
local scrapes = (import 'targets.libsonnet').scrapes + (import 'platform-jobs.libsonnet');
local scrapeInterval = '1m';
local inventory(job) = 'targets/' + job + '.json';
local haproxySelection(action) = [
  { source_labels: ['extra_counters'], regex: 'true', action: action },
  { regex: 'extra_counters', action: 'labeldrop' },
];
local publicNames = std.objectValues(jobs.names);
local haproxyExtra = [name for name in ['haproxy-extra'] + ['haproxy-extra-' + std.toString(i) for i in std.range(1, std.length(publicNames))] if !std.member(publicNames, name)][0];
local useAlertmanager = std.extVar('ENGINE') == 'prometheus';

{
  ['prometheus/' + inventory(job)]: '[]\n'
  for job in std.objectFields(scrapes)
} + {
  [if useAlertmanager then 'prometheus/alertmanagers.json']: '[]\n',
  'blackbox/blackbox.yml': std.manifestYamlDoc({
    modules: {
      dnsmasq_dns: {
        prober: 'dns',
        dns: { query_name: 'probe.example.invalid.', query_type: 'A', validate_answer_rrs: { fail_if_none_matches_regexp: ['[[:space:]]IN[[:space:]]+A[[:space:]]'] } },
      },
      monit_http: { prober: 'http', http: { fail_if_body_not_matches_regexp: ['<monit[[:space:]>]'] } },
    },
  }) + '\n',
  'prometheus/prometheus.yml': std.manifestYamlDoc({
    global: { scrape_interval: scrapeInterval },
    rule_files: ['rules/*.yaml'],
    scrape_configs: [
      scrapes[job] {
        job_name: jobs.name(job),
        file_sd_configs: [{ files: [inventory(job)] }],
      } + (if job == 'haproxy' then { relabel_configs: haproxySelection('drop') } else {})
      for job in std.objectFields(scrapes)
    ] + [{
      job_name: haproxyExtra,
      file_sd_configs: [{ files: [inventory('haproxy')] }],
      params: { 'extra-counters': [''] },
      relabel_configs: haproxySelection('keep') + [
        { source_labels: ['job'], regex: haproxyExtra, target_label: 'job', replacement: std.strReplace(jobs.name('haproxy'), '$', '$$') },
      ],
    }],
    [if useAlertmanager then 'alerting']: {
      alertmanagers: [{ file_sd_configs: [{ files: ['alertmanagers.json'] }] }],
    },
  }) + '\n',
  [if !useAlertmanager && std.extVar('NOTIFICATIONS') == 'webhook' then 'grafana/provisioning/alerting/contact-points.yaml']: std.manifestYamlDoc({
    apiVersion: 1,
    contactPoints: [{
      orgId: 1,
      name: 'observability-webhook',
      receivers: [{ uid: 'obs-webhook', type: 'webhook', settings: { url: '$OBSERVABILITY_WEBHOOK_URL' } }],
    }],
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
      jsonData: { timeInterval: scrapeInterval },
      editable: false,
    }],
  }) + '\n',
}
