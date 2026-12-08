#!/usr/bin/env bash
set -euo pipefail

directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT
go build -o "$directory/dashboardcheck" ./cmd/dashboardcheck
"$directory/dashboardcheck" rendered/static-targets.json
"$directory/dashboardcheck" -classic rendered/{kubernetes,node-exporter,istio,nginx-vts,apache-http,coredns}-dashboards/*.json
if result="$("$directory/dashboardcheck" tests/fixtures/invalid-dashboard.json 2>&1)"; then
	printf '%s\n' 'Invalid Grafana fixture passed.' >&2
	exit 1
fi
if [[ "$result" != *'DashboardSpec.title: conflicting values'* && "$result" != *'title: conflicting values'* ]]; then
	printf '%s\n' "$result" >&2
	exit 1
fi
printf '%s\n' 'Grafana schema rejected the numeric title in the negative fixture.'
