local probe(module) = {
  metrics_path: '/probe',
  params: { module: [module] },
  relabel_configs: [
    { source_labels: ['prober'], regex: '.+', action: 'keep' },
    { source_labels: ['__address__'], target_label: '__param_target' },
    { source_labels: ['__param_target'], target_label: 'instance' },
    { source_labels: ['prober'], target_label: '__address__' },
    { regex: 'prober', action: 'labeldrop' },
  ],
};
{
  'apache-access': {},
  grafana: {},
  prometheus: {},
  alertmanager: {},
  dnsmasq: probe('dnsmasq_dns'),
  monit: probe('monit_http'),
  envoy: { metrics_path: '/stats/prometheus' },
  nodejs: {},
  'jvm-exporter': {},
  'spring-actuator': { metrics_path: '/actuator/prometheus' },
}
