package main

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func TestAlertProvisioning(t *testing.T) {
	t.Parallel()
	const prometheus = `groups:
- name: fixture
  interval: 1m
  rules:
  - alert: Example
    expr: 0 < up
    for: 5m
    annotations: {summary: 'Sample {{ $value }}', runbook_url: https://example.org/triage}
    labels: {owner: prometheus, severity: warning}
  - record: fixture:up
    expr: up
`
	const grafana = `apiVersion: 1
groups:
- name: fixture
  folder: example folder
  orgId: 1
  interval: 1m
  rules:
  - title: Example
    uid: obs-example
    for: 5m
    condition: B
    isPaused: true
    noDataState: OK
    execErrState: Error
    annotations: {summary: 'Sample {{ $values.A.Value }}', runbook_url: https://example.org/triage}
    labels: {owner: grafana, prometheus_alertname: Example, severity: warning}
    data:
    - refId: A
      datasourceUid: prometheus
      relativeTimeRange: {from: 300, to: 0}
      model: {refId: A, instant: true, range: false, expr: 0 < up}
    - refId: B
      datasourceUid: __expr__
      model: {refId: B, type: math, expression: is_null($A) == 0}
`
	for fixture := range slices.Values([]struct{ name, from, to, diagnostic string }{
		{name: "equivalent"},
		{"provisioning version", "apiVersion: 1", "apiVersion: 2", "apiVersion 1"},
		{"folder required", "folder: example folder", "folder: ''", "needs an organization, folder, name, and rules"},
		{"invalid UID", "uid: obs-example", "uid: contains spaces", "valid UID"},
		{"duplicate UID across files", "", "", "duplicate Grafana UID"},
		{"duplicate title across groups", "", "", "duplicate Grafana title"},
		{"same title in another folder", "folder: example folder", "folder: other folder", ""},
		{"same UID and title in another organization", "orgId: 1", "orgId: 2", ""},
		{"evaluation interval", "interval: 1m", "interval: 30s", "interval=1m"},
		{"pending period", "for: 5m", "for: 3m", "pending=5m"},
		{"keep firing", "condition: B", "keepFiringFor: 5m\n    condition: B", "keep-firing=5m"},
		{"changed threshold", "0 < up", "1 < up", `expr="0 < up"`},
		{"range query", "range: false", "range: true", "instant Prometheus query"},
		{"historical query", "from: 300, to: 0", "from: 300, to: 60", "evaluation time"},
		{"empty query window", "from: 300", "from: 0", "positive lookback"},
		{"missing runbook", ", runbook_url: https://example.org/triage", "", "missing Grafana alert"},
		{"wrong condition", "expression: is_null($A) == 0", "expression: 0 < $A", "unsupported math condition"},
		{"unpaused", "isPaused: true", "isPaused: false", "must start paused"},
		{"alert on no data", "noDataState: OK", "noDataState: Alerting", "noDataState"},
		{"hidden execution errors", "execErrState: Error", "execErrState: OK", "execErrState"},
		{"routing owner", "owner: grafana", "owner: prometheus", `must use owner "grafana"`},
	}) {
		t.Run(fixture.name, func(t *testing.T) {
			t.Parallel()
			directory := t.TempDir()
			rules := grafana
			if fixture.from != "" {
				rules = strings.Replace(grafana, fixture.from, fixture.to, 1)
			}
			files := map[string]string{"fixture-rules.yaml": prometheus, "fixture-grafana-alerts.yaml": rules}
			switch fixture.name {
			case "duplicate title across groups", "same title in another folder":
				rules = strings.Replace(rules, "uid: obs-example", "uid: second-example", 1)
				fallthrough
			case "duplicate UID across files", "same UID and title in another organization":
				files["fixture-grafana-alerts.yaml"] = grafana
				files["second-grafana-alerts.yaml"] = strings.Replace(rules, "name: fixture", "name: second", 1)
				files["second-rules.yaml"] = strings.Replace(prometheus, "name: fixture", "name: second", 1)
			}
			for file, content := range files {
				if err := os.WriteFile(filepath.Join(directory, file), []byte(content), 0o600); err != nil {
					t.Fatal(err)
				}
			}
			err := check(directory)
			if fixture.diagnostic == "" {
				if err != nil {
					t.Fatal(err)
				}
			} else if err == nil || !strings.Contains(err.Error(), fixture.diagnostic) {
				t.Fatalf("wanted %q, got %v", fixture.diagnostic, err)
			}
		})
	}
}

func TestNoAlerts(t *testing.T) {
	t.Parallel()
	if err := check(t.TempDir()); err == nil || !strings.Contains(err.Error(), "no alert rules") {
		t.Fatalf("expected a diagnostic for missing alerts, got %v", err)
	}
}
