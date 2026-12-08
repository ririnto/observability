local apacheHttp = import 'apache-http.libsonnet';
local coredns = import 'coredns.libsonnet';
local istio = import 'istio.libsonnet';
local kubernetes = (import 'kubernetes.libsonnet');
local nodeExporter = import 'node-exporter.libsonnet';

(import 'static-targets.libsonnet') + kubernetes + nodeExporter + istio + apacheHttp + coredns
