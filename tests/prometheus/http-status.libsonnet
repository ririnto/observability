local dashboard = import '../../rendered/platform-dashboards/http-responses.json';
local fixture = import 'fixture.libsonnet';
local cases = fixture.buildRuleCase(['../../rendered/http-status-recording-rules.yaml', '../../rendered/http-status-alert-rules.yaml']);
local client = 'HttpClientErrorRatioHigh';
local server = 'HttpServerErrorRatioHigh';
local firing(name, time, observers) = fixture.query('count by (observer) (ALERTS{alertname="%s",alertstate="firing"})' % name, time, [
  ['{observer="%s"}' % obs, 1]
  for obs in observers
]);
{
  group_eval_order: ['http-response-counts', 'http-status'],
} + cases('normalize native class and exact-code series without mixing layers or spring server alerts', [
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',host="web",code="4xx"}', '0+10x15'],
  ['nginx_vts_server_requests_total{' + fixture.job('nginx') + ',host="*",code="5xx"}', '0+1000x15'],
  ['haproxy_frontend_http_responses_total{' + fixture.job('haproxy') + ',proxy="web",code="5xx"}', '0+10x15'],
  ['envoy_http_downstream_rq_xx{' + fixture.job('envoy') + ',envoy_http_conn_manager_prefix="router",envoy_response_code_class="4"}', '0+10x15'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',reporter="source",request_protocol="http2",response_code="503"}', '0+10x15'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',reporter="destination",request_protocol="http2",response_code="400"}', '0+1000x15'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',reporter="source",request_protocol="grpc",response_code="400"}', '0+1000x15'],
  ['apiserver_request_total{' + fixture.job('kube-apiserver') + ',code="429"}', '0+10x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',status="400"}', '0+10x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',status="503"}', '0+10x15'],
  ['http_requests_total{' + fixture.job('nodejs') + ',status_code="401"}', '0+10x15'],
  ['apache_http_responses_total{' + fixture.job('apache-access') + ',status="503"}', '0+10x15'],
  ['prometheus_http_requests_total{' + fixture.job('prometheus') + ',code="422"}', '0+10x15'],
  ['alertmanager_http_request_duration_seconds_count{' + fixture.job('alertmanager') + ',code="502"}', '0+10x15'],
  ['grafana_http_request_duration_seconds_count{' + fixture.job('grafana') + ',status_code="403"}', '0+10x15'],
], [], [
  firing(client, '4m', []),
  firing(server, '4m', []),
  firing(client, '10m', ['nginx', 'envoy', 'kubernetes', 'nodejs', 'spring', 'prometheus', 'grafana']),
  firing(server, '10m', ['istio', 'haproxy', 'apache', 'alertmanager']),
]) + cases('separate instances, ignore sparse or idle traffic and clear on recovery after a reset', [
  ['http_requests_total{' + fixture.job('nodejs') + ',instance="quiet",status_code="500"}', '0+1x20'],
  ['http_requests_total{' + fixture.job('nodejs') + ',instance="idle",status_code="500"}', '100x20'],
  ['http_requests_total{' + fixture.job('nodejs') + ',instance="busy",cluster="east",status_code="503"}', '1000+10x7 0+10x4 40x10'],
  ['http_requests_total{' + fixture.job('nodejs') + ',instance="busy",cluster="west",status_code="200"}', '0+1000x22'],
  ['http_requests_total{' + fixture.job('nodejs') + ',instance="busy",cluster="east",status_code="200"}', '0x12 0+100x9'],
], [], [
  fixture.query('count by (cluster, instance) (ALERTS{alertname="HttpServerErrorRatioHigh",alertstate="firing"})', '10m', [['{cluster="east",instance="busy"}', 1]]),
  firing(server, '20m', []),
]) + cases('Spring application tags reach the response dashboard and client-error alert without excluding untagged targets', [
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',cluster="east",instance="worker:8081",application_group="file-exchange",application_name="worker",status="400"}', '0+30x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',cluster="east",instance="worker:8081",application_group="file-exchange",application_name="worker",status="503"}', '0+10x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',cluster="east",instance="worker:8081",application_group="file-exchange",application_name="worker",status="200"}', '0+60x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',cluster="east",instance="untagged:8081",status="400"}', '0+25x15'],
  ['http_server_requests_seconds_count{' + fixture.job('spring-actuator') + ',cluster="east",instance="untagged:8081",status="200"}', '0+75x15'],
], [], [
  fixture.query([p.targets[0].expr for p in dashboard.panels if p.id == 3][0], '10m', [
    ['{application_group="file-exchange",application_name="worker",cluster="east",instance="worker:8081",' + fixture.job('spring-actuator') + ',observer="spring"}', 0.3],
    ['{cluster="east",instance="untagged:8081",' + fixture.job('spring-actuator') + ',observer="spring"}', 0.25],
  ]),
  fixture.query([p.targets[0].expr for p in dashboard.panels if p.id == 4][0], '10m', [
    ['{application_group="file-exchange",application_name="worker",cluster="east",instance="worker:8081",' + fixture.job('spring-actuator') + ',observer="spring"}', 0.1],
    ['{cluster="east",instance="untagged:8081",' + fixture.job('spring-actuator') + ',observer="spring"}', 0],
  ]),
  fixture.query('count by (application_group, application_name, cluster, instance, job) (ALERTS{alertname="HttpClientErrorRatioHigh",alertstate="firing"})', '10m', [
    ['{application_group="file-exchange",application_name="worker",cluster="east",instance="worker:8081",' + fixture.job('spring-actuator') + '}', 1],
    ['{cluster="east",instance="untagged:8081",' + fixture.job('spring-actuator') + '}', 1],
  ]),
])
+

std.foldl(function(acc, adapter)
  local series(namespace, instance, status, count, extra=adapter.extra) = [
    '%s{%s,cluster="east",namespace="%s",instance="%s",%s="%s"%s}' % [adapter.metric, fixture.job(adapter.job), namespace, instance, adapter.label, status, extra],
    '0+%dx16' % count,
  ];
  local observer = adapter.observer;
  acc + cases(observer + ' preserves namespace and instance identity', [
    series('north', 'shared:8080', adapter.failure, 10),
    series('north', 'shared:8080', adapter.success, 90),
    series('south', 'shared:8080', adapter.success, 1000),
    series('north', 'replica:8080', adapter.success, 1000),
  ] + (if observer == 'nginx' then [series('north', 'shared:8080', adapter.success, 5000, ',host="*"')] else []), [], [
    fixture.query('count by(namespace,instance) (target_status_class:http_responses:increase5m{observer="%s",status_class="2xx"})' % observer, '10m', [
      ['{namespace="north",instance="shared:8080"}', 1],
      ['{namespace="south",instance="shared:8080"}', 1],
      ['{namespace="north",instance="replica:8080"}', 1],
    ]),
    fixture.query('count by(namespace,instance) (ALERTS{alertname="HttpServerErrorRatioHigh",alertstate="firing",observer="%s"})' % observer, '10m', [
      ['{namespace="north",instance="shared:8080"}', 1],
    ]),
  ]), [
  { observer: 'nginx', job: 'nginx', metric: 'nginx_vts_server_requests_total', label: 'code', failure: '5xx', success: '2xx', extra: ',host="site"' },
  { observer: 'haproxy', job: 'haproxy', metric: 'haproxy_frontend_http_responses_total', label: 'code', failure: '5xx', success: '2xx', extra: ',proxy="api"' },
  { observer: 'envoy', job: 'envoy', metric: 'envoy_http_downstream_rq_xx', label: 'envoy_response_code_class', failure: '5', success: '2', extra: ',envoy_http_conn_manager_prefix="router"' },
  { observer: 'kubernetes', job: 'kube-apiserver', metric: 'apiserver_request_total', label: 'code', failure: '503', success: '200', extra: '' },
  { observer: 'nodejs', job: 'nodejs', metric: 'http_requests_total', label: 'status_code', failure: '503', success: '200', extra: '' },
  { observer: 'apache', job: 'apache-access', metric: 'apache_http_responses_total', label: 'status', failure: '503', success: '200', extra: '' },
  { observer: 'prometheus', job: 'prometheus', metric: 'prometheus_http_requests_total', label: 'code', failure: '503', success: '200', extra: '' },
  { observer: 'alertmanager', job: 'alertmanager', metric: 'alertmanager_http_request_duration_seconds_count', label: 'code', failure: '503', success: '200', extra: '' },
  { observer: 'grafana', job: 'grafana', metric: 'grafana_http_request_duration_seconds_count', label: 'status_code', failure: '503', success: '200', extra: '' },
], { tests: [] })
