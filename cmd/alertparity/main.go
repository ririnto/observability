package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"go.yaml.in/yaml/v3"
)

type query struct {
	RefID             string                 `yaml:"refId"`
	DatasourceUID     string                 `yaml:"datasourceUid"`
	RelativeTimeRange struct{ From, To int } `yaml:"relativeTimeRange"`
	Model             struct {
		RefID                  string `yaml:"refId"`
		Expr, Type, Expression string
		Instant, Range         bool
	}
}

type rule struct {
	Alert, Title, Expr, Condition, UID string
	Record                             yaml.Node
	Labels, Annotations                map[string]string
	Pending                            string `yaml:"for"`
	KeepFiringPrometheus               string `yaml:"keep_firing_for"`
	KeepFiringGrafana                  string `yaml:"keepFiringFor"`
	Paused                             bool   `yaml:"isPaused"`
	NoData                             string `yaml:"noDataState"`
	ExecError                          string `yaml:"execErrState"`
	Data                               []query
}

type ruleFile struct {
	APIVersion int `yaml:"apiVersion"`
	Groups     []struct {
		Name, Interval, Folder string
		OrgID                  int `yaml:"orgId"`
		Rules                  []rule
	}
}

var grafanaUID = regexp.MustCompile(`^[A-Za-z0-9_-]{1,40}$`)

func (r rule) grafanaExpression(name string) (string, error) {
	if !r.Paused || r.NoData != "OK" || r.ExecError != "Error" {
		return "", errors.New("must start paused and use noDataState: OK and execErrState: Error")
	}
	var source, condition query
	for item := range slices.Values(r.Data) {
		switch item.RefID {
		case "A":
			source = item
		case "B":
			condition = item
		}
	}
	if len(r.Data) != 2 || source.DatasourceUID != "prometheus" || source.Model.RefID != "A" || !source.Model.Instant || source.Model.Range || source.RelativeTimeRange.From <= 0 || source.RelativeTimeRange.To != 0 || strings.TrimSpace(source.Model.Expr) == "" {
		return "", errors.New("query A must be an instant Prometheus query with a positive lookback ending at the evaluation time")
	}
	if r.Condition != "B" || condition.DatasourceUID != "__expr__" || condition.Model.RefID != "B" || condition.Model.Type != "math" {
		return "", errors.New("query B must be the math condition")
	}
	expr := strings.TrimSpace(source.Model.Expr)
	switch strings.TrimSpace(condition.Model.Expression) {
	case "is_null($A) == 0":
		return expr, nil
	case "0 < $A":
		if name == "VectorComponentErrors" {
			return "0 < " + expr, nil
		}
	}
	return "", fmt.Errorf("unsupported math condition %q", condition.Model.Expression)
}

func zeroIfMissing(duration string) string {
	if duration == "" {
		return "0s"
	}
	return duration
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "Usage: alertparity RENDERED_DIRECTORY")
		os.Exit(2)
	}
	if err := check(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func check(directory string) error {
	files, err := os.ReadDir(directory)
	if err != nil {
		return err
	}
	prometheus := make(map[string]int)
	grafana := make(map[string]int)
	uids := make(map[struct {
		org int
		id  string
	}]string)
	type folderTitle struct {
		org           int
		folder, title string
	}
	titles := make(map[folderTitle]string)
	for file := range slices.Values(files) {
		isGrafana := strings.HasSuffix(file.Name(), "grafana-alerts.yaml")
		if isGrafana || strings.HasSuffix(file.Name(), "-rules.yaml") {
			path := filepath.Join(directory, file.Name())
			data, err := os.ReadFile(path)
			if err != nil {
				return err
			}
			var rules ruleFile
			if err := yaml.Unmarshal(data, &rules); err != nil {
				return fmt.Errorf("%s: %w", path, err)
			}
			if isGrafana && (rules.APIVersion != 1 || len(rules.Groups) == 0) {
				return fmt.Errorf("%s: expected Grafana provisioning apiVersion 1 with rule groups", path)
			}
			for group := range slices.Values(rules.Groups) {
				if isGrafana && (group.OrgID < 1 || strings.TrimSpace(group.Folder) == "" || strings.TrimSpace(group.Name) == "" || len(group.Rules) == 0) {
					return fmt.Errorf("%s: Grafana group %q needs an organization, folder, name, and rules", path, group.Name)
				}
				for rule := range slices.Values(group.Rules) {
					if isGrafana || rule.Record.Kind == 0 {
						name, owner, counts := rule.Alert, "prometheus", prometheus
						expr, keepFiring := strings.TrimSpace(rule.Expr), rule.KeepFiringPrometheus
						if isGrafana {
							if strings.TrimSpace(rule.Title) == "" || !grafanaUID.MatchString(rule.UID) {
								return fmt.Errorf("%s: Grafana rule %q needs a title and a valid UID, got %q", path, rule.Title, rule.UID)
							}
							key := struct {
								org int
								id  string
							}{group.OrgID, rule.UID}
							if prior, ok := uids[key]; ok {
								return fmt.Errorf("%s: duplicate Grafana UID %q in organization %d, previously in %s", path, rule.UID, group.OrgID, prior)
							}
							uids[key] = path
							title := folderTitle{group.OrgID, group.Folder, rule.Title}
							if prior, ok := titles[title]; ok {
								return fmt.Errorf("%s: duplicate Grafana title %q in organization %d folder %q, previously in %s", path, rule.Title, group.OrgID, group.Folder, prior)
							}
							titles[title] = path
							name, owner, counts = rule.Labels["prometheus_alertname"], "grafana", grafana
							if name == "" {
								return fmt.Errorf("%s: Grafana alert %q is missing the prometheus_alertname label", path, rule.Title)
							}
							expr, err = rule.grafanaExpression(name)
							if err != nil {
								return fmt.Errorf("%s: Grafana alert %q: %w", path, rule.Title, err)
							}
							keepFiring = rule.KeepFiringGrafana
							delete(rule.Labels, "prometheus_alertname")
						}
						if rule.Labels["owner"] != owner {
							return fmt.Errorf("%s: alert %q must use owner %q", path, name, owner)
						}
						delete(rule.Labels, "owner")
						if !isGrafana {
							for key, value := range rule.Annotations {
								rule.Annotations[key] = strings.ReplaceAll(value, "$value", "$values.A.Value")
							}
						}
						labels, err := json.Marshal(rule.Labels)
						if err != nil {
							return err
						}
						annotations, err := json.Marshal(rule.Annotations)
						if err != nil {
							return err
						}
						counts[fmt.Sprintf("%s/%s %s interval=%s pending=%s keep-firing=%s expr=%q annotations=%s", group.Name, name, labels, group.Interval, zeroIfMissing(rule.Pending), zeroIfMissing(keepFiring), expr, annotations)]++
					}
				}
			}
		}
	}
	if len(prometheus) == 0 && len(grafana) == 0 {
		return fmt.Errorf("%s: no alert rules to compare", directory)
	}
	var missing []string
	for alert := range slices.Values(slices.Sorted(maps.Keys(prometheus))) {
		if prometheus[alert] > grafana[alert] {
			missing = append(missing, "missing Grafana alert "+alert)
		}
	}
	for alert := range slices.Values(slices.Sorted(maps.Keys(grafana))) {
		if grafana[alert] > prometheus[alert] {
			missing = append(missing, "missing Prometheus alert "+alert)
		}
	}
	if len(missing) != 0 {
		return errors.New(strings.Join(missing, "\n"))
	}
	return nil
}
