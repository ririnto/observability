local fixture = import 'fixture.libsonnet';
local ruleCase = fixture.buildRuleCase(['../../rendered/istio-alert-rules.yaml']);

ruleCase('high latency and HTTP and gRPC error rates fire after five minutes and clear', [
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend"}', '0+50000x8 401000+1000x4'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend"}', '0+10x13'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",request_protocol="http",response_code="400"}', '0+10x8 80x4'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",request_protocol="http",response_code="200"}', '0+90x13'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="14"}', '0+20x8 160x4'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="0"}', '0+80x13'],
], [
  fixture.alert('IstioHighRequestLatencyWarning', '5m'),
  fixture.alert('IstioHighHTTPRequestErrorsCritical', '5m'),
  fixture.alert('IstioHighGRPCRequestErrorsCritical', '5m'),
  fixture.alert('IstioHighRequestLatencyWarning', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', severity: 'warning' }, 'High request latency between pods can indicate that there are performance issues within the k8s environment.', 'Requests from Istio service client to service backend on cluster test has an average latency of 5000ms, which is above the threshold of 4000.')]),
  fixture.alert('IstioHighHTTPRequestErrorsCritical', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', severity: 'critical' }, 'There are a high number of HTTP request errors in the Istio system.', 'HTTP requests from Istio service client to service backend on cluster test have an error rate above 10%, which is above the threshold of 5%.')]),
  fixture.alert('IstioHighGRPCRequestErrorsCritical', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', severity: 'critical' }, 'There are a high number of GRPC request errors in the Istio system.', 'GRPC requests from Istio service client to service backend on cluster test have an error rate above 20%, which is above the threshold of 5%.')]),
  fixture.alert('IstioHighRequestLatencyWarning', '13m'),
  fixture.alert('IstioHighHTTPRequestErrorsCritical', '13m'),
  fixture.alert('IstioHighGRPCRequestErrorsCritical', '13m'),
]) +

ruleCase('healthy high-volume traffic in another source namespace does not mask traffic alerts', [
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends"}', '0+50000x6'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends"}', '0+10x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends",request_protocol="http",response_code="500"}', '0+10x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends",request_protocol="grpc",grpc_response_status="14"}', '0+10x6'],
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends"}', '0+1000000x6'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends"}', '0+1000x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends",request_protocol="http",response_code="200"}', '0+1000x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends",request_protocol="grpc",grpc_response_status="0"}', '0+1000x6'],
], [
  fixture.alert('IstioHighRequestLatencyWarning', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', source_workload_namespace: 'clients', destination_workload_namespace: 'backends', severity: 'warning' }, 'High request latency between pods can indicate that there are performance issues within the k8s environment.', 'Requests from Istio service client in namespace clients to service backend in namespace backends on cluster test has an average latency of 5000ms, which is above the threshold of 4000.')]),
  fixture.alert('IstioHighHTTPRequestErrorsCritical', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', source_workload_namespace: 'clients', destination_workload_namespace: 'backends', severity: 'critical' }, 'There are a high number of HTTP request errors in the Istio system.', 'HTTP requests from Istio service client in namespace clients to service backend in namespace backends on cluster test have an error rate above 100%, which is above the threshold of 5%.')]),
  fixture.alert('IstioHighGRPCRequestErrorsCritical', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', source_workload_namespace: 'clients', destination_workload_namespace: 'backends', severity: 'critical' }, 'There are a high number of GRPC request errors in the Istio system.', 'GRPC requests from Istio service client in namespace clients to service backend in namespace backends on cluster test have an error rate above 100%, which is above the threshold of 5%.')]),
]) +

ruleCase('healthy high-volume traffic in another destination namespace does not mask traffic alerts', [
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends"}', '0+50000x6'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends"}', '0+10x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends",request_protocol="http",response_code="500"}', '0+10x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="backends",request_protocol="grpc",grpc_response_status="14"}', '0+10x6'],
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="other"}', '0+1000000x6'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="other"}', '0+1000x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="other",request_protocol="http",response_code="200"}', '0+1000x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="clients",destination_workload_namespace="other",request_protocol="grpc",grpc_response_status="0"}', '0+1000x6'],
], [
  fixture.alert('IstioHighRequestLatencyWarning', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', source_workload_namespace: 'clients', destination_workload_namespace: 'backends', severity: 'warning' }, 'High request latency between pods can indicate that there are performance issues within the k8s environment.', 'Requests from Istio service client in namespace clients to service backend in namespace backends on cluster test has an average latency of 5000ms, which is above the threshold of 4000.')]),
  fixture.alert('IstioHighHTTPRequestErrorsCritical', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', source_workload_namespace: 'clients', destination_workload_namespace: 'backends', severity: 'critical' }, 'There are a high number of HTTP request errors in the Istio system.', 'HTTP requests from Istio service client in namespace clients to service backend in namespace backends on cluster test have an error rate above 100%, which is above the threshold of 5%.')]),
  fixture.alert('IstioHighGRPCRequestErrorsCritical', '6m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', source_canonical_service: 'client', destination_canonical_service: 'backend', source_workload_namespace: 'clients', destination_workload_namespace: 'backends', severity: 'critical' }, 'There are a high number of GRPC request errors in the Istio system.', 'GRPC requests from Istio service client in namespace clients to service backend in namespace backends on cluster test have an error rate above 100%, which is above the threshold of 5%.')]),
]) +

ruleCase('a single healthy service pair leaves traffic alerts inactive', [
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends"}', '0+1000000x6'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends"}', '0+1000x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends",request_protocol="http",response_code="200"}', '0+1000x6'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="client",destination_canonical_service="backend",source_workload_namespace="other",destination_workload_namespace="backends",request_protocol="grpc",grpc_response_status="0"}', '0+1000x6'],
], [
  fixture.alert('IstioHighRequestLatencyWarning', '6m'),
  fixture.alert('IstioHighHTTPRequestErrorsCritical', '6m'),
  fixture.alert('IstioHighGRPCRequestErrorsCritical', '6m'),
]) +

ruleCase('Istiod validation failures and xDS rejections distinguish control-plane namespaces', [
  ['galley_validation_failed{' + fixture.job('integrations/istio') + ',cluster="test",namespace="istio-system",pod="istiod-1",group="networking.istio.io",version="v1",resource="virtualservices",reason="invalid"}', '0+2x4 8x4'],
  ['galley_validation_failed{' + fixture.job('integrations/istio') + ',cluster="test",namespace="mesh-preview",pod="istiod-1",group="networking.istio.io",version="v1",resource="virtualservices",reason="invalid"}', '0+3x4 12x4'],
  ['pilot_total_xds_rejects{' + fixture.job('integrations/istio') + ',cluster="test",namespace="istio-system",pod="istiod-1",type="cds"}', '0+4x4 16x4'],
  ['pilot_total_xds_rejects{' + fixture.job('integrations/istio') + ',cluster="test",namespace="mesh-preview",pod="istiod-1",type="lds"}', '0+5x4 20x4'],
], [
  fixture.alert('IstioGalleyValidationFailuresWarning', '1m'),
  fixture.alert('IstioXDSConfigRejectionsWarning', '1m'),
  fixture.alert('IstioGalleyValidationFailuresWarning', '2m', [
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', namespace: 'istio-system', pod: 'istiod-1', severity: 'warning' }, 'Istio Galley is reporting failures for a number of configurations.', 'istiod-1 on cluster test has had 4 Galley validation failures, which is above the thresold of 0.'),
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', namespace: 'mesh-preview', pod: 'istiod-1', severity: 'warning' }, 'Istio Galley is reporting failures for a number of configurations.', 'istiod-1 on cluster test has had 6 Galley validation failures, which is above the thresold of 0.'),
  ]),
  fixture.alert('IstioXDSConfigRejectionsWarning', '2m', [
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', namespace: 'istio-system', pod: 'istiod-1', severity: 'warning' }, 'Istio Pilot is seeing a number of xDS rejections from envoy proxies.', 'istiod-1 on cluster test has had 8 xDS rejections from envoy proxies, which is above the threshold of 0.'),
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', namespace: 'mesh-preview', pod: 'istiod-1', severity: 'warning' }, 'Istio Pilot is seeing a number of xDS rejections from envoy proxies.', 'istiod-1 on cluster test has had 10 xDS rejections from envoy proxies, which is above the threshold of 0.'),
  ]),
  fixture.alert('IstioGalleyValidationFailuresWarning', '9m'),
  fixture.alert('IstioXDSConfigRejectionsWarning', '9m'),
]) +

ruleCase('listener conflicts distinguish namespaces with either or both gauges and clear at zero', [
  ['pilot_conflict_inbound_listener{' + fixture.job('integrations/istio') + ',cluster="test",namespace="istio-system",pod="istiod-1"}', '3x6 0'],
  ['pilot_conflict_outbound_listener_tcp_over_current_tcp{' + fixture.job('integrations/istio') + ',cluster="test",namespace="istio-system",pod="istiod-1"}', '2x6 0'],
  ['pilot_conflict_inbound_listener{' + fixture.job('integrations/istio') + ',cluster="test",namespace="mesh-preview",pod="istiod-1"}', '4x6 0'],
  ['pilot_conflict_inbound_listener{' + fixture.job('integrations/istio') + ',cluster="other",pod="istiod-1"}', '10x6 0'],
  ['pilot_conflict_outbound_listener_tcp_over_current_tcp{' + fixture.job('integrations/istio') + ',cluster="test",pod="istiod-2"}', '7x6 0'],
  ['pilot_conflict_inbound_listener{' + fixture.job('other') + ',cluster="test",pod="istiod-1"}', '11x7'],
  ['pilot_conflict_inbound_listener{' + fixture.job('integrations/istio') + ',cluster="test",pod="envoy-1"}', '9x7'],
  ['pilot_conflict_outbound_listener_tcp_over_current_tcp{' + fixture.job('integrations/istio') + ',cluster="test",pod="envoy-1"}', '9x7'],
], [
  fixture.alert('IstioListenerConfigConflictsCritical', '0m'),
  fixture.alert('IstioListenerConfigConflictsCritical', '1m', [
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', namespace: 'istio-system', pod: 'istiod-1', severity: 'critical' }, 'Istio Pilot is seeing a number of inbound and or outbound listener conflicts by envoy proxies.', 'istiod-1 on cluster test reports 5 inbound and or outbound listener conflict entries in the current push, which is above the threshold of 0.'),
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', namespace: 'mesh-preview', pod: 'istiod-1', severity: 'critical' }, 'Istio Pilot is seeing a number of inbound and or outbound listener conflicts by envoy proxies.', 'istiod-1 on cluster test reports 4 inbound and or outbound listener conflict entries in the current push, which is above the threshold of 0.'),
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'other', pod: 'istiod-1', severity: 'critical' }, 'Istio Pilot is seeing a number of inbound and or outbound listener conflicts by envoy proxies.', 'istiod-1 on cluster other reports 10 inbound and or outbound listener conflict entries in the current push, which is above the threshold of 0.'),
    fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', pod: 'istiod-2', severity: 'critical' }, 'Istio Pilot is seeing a number of inbound and or outbound listener conflicts by envoy proxies.', 'istiod-2 on cluster test reports 7 inbound and or outbound listener conflict entries in the current push, which is above the threshold of 0.'),
  ]),
  fixture.alert('IstioListenerConfigConflictsCritical', '7m'),
]) +

ruleCase('a zero-valued Istio scrape fires after five minutes and clears after a successful scrape', [
  ['up{' + fixture.job('integrations/istio') + ',cluster="test",pod="istiod-1",instance="istiod-1:15014"}', '0x5 1'],
  ['up{' + fixture.job('other') + ',cluster="test",pod="other-1",instance="other-1:8080"}', '0x6'],
], [
  fixture.alert('IstioMetricsDown', '4m'),
  fixture.alert('IstioMetricsDown', '5m', [fixture.firing({ job: fixture.jobName('integrations/istio'), cluster: 'test', pod: 'istiod-1', instance: 'istiod-1:15014', severity: 'critical' }, 'Istio metrics are down.', 'There are no available metrics for Istio integration from pod istiod-1 in cluster test.')]),
  fixture.alert('IstioMetricsDown', '6m'),
]) +

ruleCase('HTTP alerts include HTTP/2 and compare failures only with classified responses', [
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="http2-client",destination_canonical_service="backend",request_protocol="http2",response_code="503"}', '0+10x8 80x8'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="http2-client",destination_canonical_service="backend",request_protocol="http2",response_code="200"}', '0+90x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unclassified-client",destination_canonical_service="backend",request_protocol="http",response_code="503"}', '0+10x8 80x8'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unclassified-client",destination_canonical_service="backend",request_protocol="http",response_code="200"}', '0+90x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unclassified-client",destination_canonical_service="backend",request_protocol="http",response_code="0"}', '0+1000x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unclassified-client",destination_canonical_service="backend",request_protocol="http",response_code="600"}', '0+1000x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unknown-only-client",destination_canonical_service="backend",request_protocol="http2",response_code="0"}', '0+1000x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="healthy-client",destination_canonical_service="backend",request_protocol="http2",response_code="200"}', '0+100x16'],
], [], [
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighHTTPRequestErrorsCritical",alertstate="firing"})', '5m', []),
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighHTTPRequestErrorsCritical",alertstate="firing"})', '6m', [
    ['{source_canonical_service="http2-client"}', 1],
    ['{source_canonical_service="unclassified-client"}', 1],
  ]),
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighHTTPRequestErrorsCritical",alertstate="firing"})', '16m', []),
]) +

ruleCase('gRPC alerts use only classified status codes and clear after valid errors recover', [
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="rpc-client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="1"}', '0+5x8 40x8'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="rpc-client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="16"}', '0+5x8 40x8'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="rpc-client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="0"}', '0+90x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="rpc-client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="99"}', '0+1000x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unknown-client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="99"}', '0+1000x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="healthy-client",destination_canonical_service="backend",request_protocol="grpc",grpc_response_status="0"}', '0+100x16'],
  ['istio_requests_total{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="healthy-client",destination_canonical_service="backend",request_protocol="http",response_code="500"}', '0+100x16'],
], [], [
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighGRPCRequestErrorsCritical",alertstate="firing"})', '5m', []),
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighGRPCRequestErrorsCritical",alertstate="firing"})', '6m', [['{source_canonical_service="rpc-client"}', 1]]),
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighGRPCRequestErrorsCritical",alertstate="firing"})', '16m', []),
]) +

ruleCase('latency alerts combine only matched duration sum and count series before aggregation', [
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="slow-client",destination_canonical_service="backend",pod="paired"}', '0+50000x8 400000+1000x8'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="slow-client",destination_canonical_service="backend",pod="paired"}', '0+10x16'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="slow-client",destination_canonical_service="backend",pod="missing-sum"}', '0+1000x16'],
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="healthy-client",destination_canonical_service="backend",pod="paired"}', '0+1000x16'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="healthy-client",destination_canonical_service="backend",pod="paired"}', '0+10x16'],
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="healthy-client",destination_canonical_service="backend",pod="missing-count"}', '0+100000x16'],
  ['istio_request_duration_milliseconds_sum{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unmatched-client",destination_canonical_service="backend",pod="missing-count"}', '0+100000x16'],
  ['istio_request_duration_milliseconds_count{' + fixture.job('integrations/istio') + ',cluster="test",reporter="source",source_canonical_service="unmatched-client",destination_canonical_service="backend",pod="missing-sum"}', '0+10x16'],
], [], [
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighRequestLatencyWarning",alertstate="firing"})', '5m', []),
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighRequestLatencyWarning",alertstate="firing"})', '6m', [['{source_canonical_service="slow-client"}', 1]]),
  fixture.query('count by (source_canonical_service) (ALERTS{alertname="IstioHighRequestLatencyWarning",alertstate="firing"})', '16m', []),
])
