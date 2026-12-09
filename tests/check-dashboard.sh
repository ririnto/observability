#!/usr/bin/env bash
set -euo pipefail

bash scripts/go-tool.sh dashboardcheck rendered/*.json
bash scripts/go-tool.sh dashboardcheck -classic rendered/*-dashboards/*.json
if result="$(bash scripts/go-tool.sh dashboardcheck tests/fixtures/invalid-dashboard.json 2>&1)"; then
	printf '%s\n' 'Invalid Grafana fixture passed.' >&2
	exit 1
fi
if [[ "$result" != *'DashboardSpec.title: conflicting values'* && "$result" != *'title: conflicting values'* ]]; then
	printf '%s\n' "$result" >&2
	exit 1
fi
printf '%s\n' 'Grafana schema rejected the numeric title in the negative fixture.'
