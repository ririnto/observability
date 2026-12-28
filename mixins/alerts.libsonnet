local jobs = import 'jobs.libsonnet';
local rule = import 'rule.libsonnet';

function(targets) {
  static: {
    name: 'static-targets',
    interval: '1m',
    rules: [
      rule(
        'StaticTargetScrapeFailed',
        'up{%s} == 0' % jobs.selectors(targets.jobs),
        '5m',
        'Prometheus cannot scrape {{ $labels.job }} at {{ $labels.instance }}.',
        'Check the target process, listener, scrape path, and network reachability.'
      ),
      rule(
        'ApacheStatusScrapeFailed',
        'apache_up{' + jobs.selector('apache-exporter') + '} == 0',
        '5m',
        'The Apache exporter cannot read Apache status at {{ $labels.instance }}.',
        'Check the configured scrape URI, mod_status access rules, and the Apache service.'
      ),
      rule(
        'HAProxyBackendDown',
        'haproxy_backend_status{' + jobs.selector('haproxy') + ',state="DOWN"} == 1',
        '5m',
        'HAProxy backend {{ $labels.proxy }} is down at {{ $labels.instance }}.',
        'Check server health and connectivity in the affected backend. See Configured proxy connections (/d/obs-proxy-connections) for associated listeners.'
      ),
      rule(
        'NodeTextFileCollectorScrapeError',
        targets.nodeTextfileError,
        '5m',
        'Node Exporter could not read textfile metrics at {{ $labels.instance }}.',
        'Check the configured textfile directories, permissions, and Prometheus format of the metric files.'
      ),
    ],
  },
  vector: {
    name: 'Vector pipeline',
    interval: '1m',
    rules: [
      rule(
        'VectorComponentErrors',
        targets.vectorErrors + ' > 0',
        '10m',
        'Vector records sustained component errors.',
        'Inspect the error type, component logs, and pipeline inputs before enabling notifications.'
      ),
      rule(
        'VectorUnintentionalEventLoss',
        'sum by (job, instance, cluster, namespace, component_id) (increase(vector_component_discarded_events_total{' + jobs.selector('vector') + ',intentional="false"}[5m])) > 0',
        '0s',
        'Vector discarded events unexpectedly.',
        'Inspect the affected component, sink capacity and error logs to determine which events were lost.'
      ),
    ],
  },
}
