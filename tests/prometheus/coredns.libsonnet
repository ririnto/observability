local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/coredns-alert-rules.yaml']);
local dashboard = import '../../rendered/coredns-dashboards/coredns.json';
local forwardingLatency =
  local panel = [p for p in dashboard.panels if p.title == 'Request duration 99th quantile'][0];
  std.strReplace(panel.targets[1].expr, '${instance:regex}', '.+');

ruleCase('forwarding latency groups replicas only within the same cluster and namespace',
         local label(name, value) = name + '=' + std.escapeStringJson(value);
         local scope = [
           { cluster: 'west', namespace: 'dns', instance: 'dns-a:9153', rate: '100', fast: true },
           { cluster: 'west', namespace: 'dns', instance: 'dns-b:9153', rate: '100', fast: true },
           { cluster: 'east', namespace: 'dns', instance: 'dns-a:9153', rate: '1', fast: false },
           { cluster: 'west', namespace: 'other', instance: 'dns-a:9153', rate: '1', fast: false },
         ];
         [
           [
             'coredns_proxy_request_duration_seconds_bucket{' + std.join(',', [
               fixture.job('coredns'),
               label('cluster', target.cluster),
               label('namespace', target.namespace),
               label('instance', target.instance),
               'proxy_name="forward"',
               'to="10.0.0.2:53"',
               'rcode="NOERROR"',
               label('le', bucket),
             ]) + '}',
             if bucket == '0.512' && !target.fast then '0x6' else '0+' + target.rate + 'x6',
           ]
           for target in scope
           for bucket in ['0.512', '8.192', '+Inf']
         ],
         [],
         [
           fixture.query(forwardingLatency, '6m', [
             ['{cluster="west",namespace="dns",to="10.0.0.2:53"}', 0.50688],
             ['{cluster="east",namespace="dns",to="10.0.0.2:53"}', 8.1152],
             ['{cluster="west",namespace="other",to="10.0.0.2:53"}', 8.1152],
           ]),
         ]) +

ruleCase('sustained DNS latency fires for the affected zone and view', [
  ['coredns_dns_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",server="dns://:53",zone="example.org.",view="internal",le="4.096"}', '0x15'],
  ['coredns_dns_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",server="dns://:53",zone="example.org.",view="internal",le="8.192"}', '0+100x15'],
  ['coredns_dns_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",server="dns://:53",zone="example.org.",view="internal",le="+Inf"}', '0+100x15'],
], [
  fixture.alert('CoreDNSLatencyHigh', '10m'),
  fixture.alert('CoreDNSLatencyHigh', '11m', [fixture.firing({ job: fixture.jobName('coredns'), server: 'dns://:53', zone: 'example.org.', view: 'internal', severity: 'critical' }, 'CoreDNS is experiencing high 99th percentile latency.', 'CoreDNS 99th percentile latency is 8.151s for server dns://:53 in zone "example.org.".')]),
]) +

ruleCase('DNS SERVFAIL alerts use job-scoped responses and preserve both severities', [
  ['coredns_dns_responses_total{' + fixture.job('coredns') + ',instance="dns:9153",cluster="west",server="dns://:53",zone=".",view="",rcode="SERVFAIL",plugin="forward"}', '0+4x15 60x8'],
  ['coredns_dns_responses_total{' + fixture.job('coredns') + ',instance="dns:9153",cluster="west",server="dns://:53",zone=".",view="",rcode="NOERROR",plugin="cache"}', '0+96x24'],
  ['coredns_dns_responses_total{' + fixture.job('coredns') + ',instance="dns:9153",cluster="east",server="dns://:53",zone=".",view="",rcode="SERVFAIL",plugin="forward"}', '0+2x15 30x8'],
  ['coredns_dns_responses_total{' + fixture.job('coredns') + ',instance="dns:9153",cluster="east",server="dns://:53",zone=".",view="",rcode="NOERROR",plugin="cache"}', '0+98x24'],
  ['coredns_dns_responses_total{' + fixture.job('other') + ',instance="dns:9153",cluster="west",rcode="SERVFAIL"}', '0+100x24'],
], [
  fixture.alert('CoreDNSErrorsHigh', '10m'),
  fixture.alert('CoreDNSErrorsHigh', '11m', [
    fixture.firing({ job: fixture.jobName('coredns'), cluster: 'west', severity: 'critical' }, 'CoreDNS is returning SERVFAIL.', 'CoreDNS is returning SERVFAIL for 4% of requests.'),
    fixture.firing({ job: fixture.jobName('coredns'), cluster: 'west', severity: 'warning' }, 'CoreDNS is returning SERVFAIL.', 'CoreDNS is returning SERVFAIL for 4% of requests.'),
    fixture.firing({ job: fixture.jobName('coredns'), cluster: 'east', severity: 'warning' }, 'CoreDNS is returning SERVFAIL.', 'CoreDNS is returning SERVFAIL for 2% of requests.'),
  ]),
  fixture.alert('CoreDNSErrorsHigh', '20m'),
]) +

ruleCase('forwarding alerts select the forward proxy and retain the upstream', [
  ['coredns_proxy_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="forward",to="192.0.2.53:53",rcode="NOERROR",le="4.096"}', '0x15'],
  ['coredns_proxy_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="forward",to="192.0.2.53:53",rcode="NOERROR",le="8.192"}', '0+96x15'],
  ['coredns_proxy_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="forward",to="192.0.2.53:53",rcode="NOERROR",le="+Inf"}', '0+96x15'],
  ['coredns_proxy_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="grpc",to="192.0.2.54:53",rcode="NOERROR",le="4.096"}', '0x15'],
  ['coredns_proxy_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="grpc",to="192.0.2.54:53",rcode="NOERROR",le="8.192"}', '0+96x15'],
  ['coredns_proxy_request_duration_seconds_bucket{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="grpc",to="192.0.2.54:53",rcode="NOERROR",le="+Inf"}', '0+96x15'],
  ['coredns_proxy_request_duration_seconds_count{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="forward",to="192.0.2.53:53",rcode="NOERROR"}', '0+96x15'],
  ['coredns_proxy_request_duration_seconds_count{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="forward",to="192.0.2.53:53",rcode="SERVFAIL"}', '0+4x15'],
  ['coredns_proxy_request_duration_seconds_count{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="grpc",to="192.0.2.54:53",rcode="SERVFAIL"}', '0+100x15'],
  ['coredns_proxy_healthcheck_failures_total{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="forward",to="192.0.2.53:53"}', '0+1x15'],
  ['coredns_proxy_healthcheck_failures_total{' + fixture.job('coredns') + ',instance="dns:9153",proxy_name="grpc",to="192.0.2.54:53"}', '0+1x15'],
  ['coredns_forward_healthcheck_broken_total{' + fixture.job('coredns') + ',instance="dns:9153"}', '0+1x15'],
  ['coredns_forward_healthcheck_broken_total{' + fixture.job('other') + ',instance="dns:9153"}', '0+1x15'],
], [
  fixture.alert('CoreDNSForwardLatencyHigh', '10m'),
  fixture.alert('CoreDNSForwardErrorsHigh', '10m'),
  fixture.alert('CoreDNSForwardHealthcheckFailureCount', '10m'),
  fixture.alert('CoreDNSForwardHealthcheckBrokenCount', '10m'),
  fixture.alert('CoreDNSForwardLatencyHigh', '11m', [fixture.firing({ job: fixture.jobName('coredns'), proxy_name: 'forward', to: '192.0.2.53:53', severity: 'critical' }, 'CoreDNS is experiencing high latency forwarding requests.', 'CoreDNS has 99th percentile latency of 8.151s forwarding requests to 192.0.2.53:53.')]),
  fixture.alert('CoreDNSForwardErrorsHigh', '11m', [
    fixture.firing({ job: fixture.jobName('coredns'), proxy_name: 'forward', to: '192.0.2.53:53', severity: 'critical' }, 'CoreDNS is returning SERVFAIL for forward requests.', 'CoreDNS is returning SERVFAIL for 4% of forward requests to 192.0.2.53:53.'),
    fixture.firing({ job: fixture.jobName('coredns'), proxy_name: 'forward', to: '192.0.2.53:53', severity: 'warning' }, 'CoreDNS is returning SERVFAIL for forward requests.', 'CoreDNS is returning SERVFAIL for 4% of forward requests to 192.0.2.53:53.'),
  ]),
  fixture.alert('CoreDNSForwardHealthcheckFailureCount', '11m', [fixture.firing({ job: fixture.jobName('coredns'), proxy_name: 'forward', to: '192.0.2.53:53', severity: 'warning' }, 'CoreDNS health checks have failed to upstream server.', 'CoreDNS health checks have failed to upstream server 192.0.2.53:53.')]),
  fixture.alert('CoreDNSForwardHealthcheckBrokenCount', '11m', [fixture.firing({ job: fixture.jobName('coredns'), severity: 'warning' }, 'CoreDNS health checks have failed for all upstream servers.', 'CoreDNS received requests while all forwarding upstreams were unhealthy.')]),
])
