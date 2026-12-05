package main

import (
	"os"
	"path/filepath"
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
    for: 5m
    labels: {owner: prometheus, severity: warning}
`
	const grafana = `groups:
- name: fixture
  interval: 1m
  rules:
  - title: Example
    for: 5m
    isPaused: true
    noDataState: OK
    execErrState: Error
    labels: {owner: grafana, prometheus_alertname: Example, severity: warning}
    data:
    - refId: A
      datasourceUid: prometheus
      model: {instant: true, range: false}
`

	for _, fixture := range []struct {
		name, original, replacement, diagnostic string
	}{
		{name: "paired defaults"},
		{name: "unpaused", original: "isPaused: true", replacement: "isPaused: false", diagnostic: "start paused"},
		{name: "no data alerts", original: "noDataState: OK", replacement: "noDataState: Alerting", diagnostic: "noDataState"},
		{name: "hidden execution errors", original: "execErrState: Error", replacement: "execErrState: OK", diagnostic: "execErrState"},
		{name: "misrouted owner", original: "owner: grafana", replacement: "owner: prometheus", diagnostic: "owner"},
		{name: "range query", original: "range: false", replacement: "range: true", diagnostic: "instant Prometheus query"},
		{name: "changed pending period", original: "for: 5m", replacement: "for: 4m", diagnostic: "pending=5m"},
		{name: "changed evaluation interval", original: "interval: 1m", replacement: "interval: 30s", diagnostic: "interval=1m"},
	} {
		t.Run(fixture.name, func(t *testing.T) {
			t.Parallel()

			directory := t.TempDir()
			rules := grafana
			if fixture.original != "" {
				rules = strings.Replace(grafana, fixture.original, fixture.replacement, 1)
			}
			for name, content := range map[string]string{
				"fixture-rules.yaml":          prometheus,
				"fixture-grafana-alerts.yaml": rules,
			} {
				if err := os.WriteFile(filepath.Join(directory, name), []byte(content), 0o600); err != nil {
					t.Fatal(err)
				}
			}
			err := check(directory)
			if fixture.diagnostic == "" {
				if err != nil {
					t.Fatal(err)
				}
			} else if err == nil || !strings.Contains(err.Error(), fixture.diagnostic) {
				t.Fatalf("wanted a diagnostic containing %q, got %v", fixture.diagnostic, err)
			}
		})
	}
}
