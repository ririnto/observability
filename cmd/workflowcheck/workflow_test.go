package main

import (
	"fmt"
	"os"
	"strings"
	"testing"
)

func readFixture(t *testing.T, name string) string {
	t.Helper()
	data, err := os.ReadFile("testdata/" + name)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func assertFindings(t *testing.T, input string, path WorkflowRef, resolve ResolveLocal) {
	t.Helper()
	findings, err := CheckWorkflow(strings.NewReader(input), path, resolve)
	if err != nil {
		t.Fatal(err)
	}
	index := 0
	for line, source := range strings.Split(input, "\n") {
		if _, want, ok := strings.Cut(source, " # want: "); ok {
			for record := range strings.SplitSeq(want, " ; ") {
				if index >= len(findings) {
					t.Fatalf("missing %s:%d: %s", path, line+1, record)
				}
				finding := findings[index]
				header, detail, _ := strings.Cut(record, " | ")
				got := strings.TrimSpace(fmt.Sprintf("%s %s %s", finding.Action, finding.Input, finding.Advice))
				if finding.Workflow != path || finding.Line != line+1 || got != header {
					t.Errorf("got %s, want %s:%d: %s", finding, path, line+1, header)
				}
				for token := range strings.FieldsSeq(detail) {
					if !strings.Contains(finding.Detail, token) {
						t.Errorf("missing %q in %s", token, finding)
					}
				}
				index++
			}
		}
	}
	if index < len(findings) {
		t.Errorf("unexpected findings: %v", findings[index:])
	}
}

func TestWorkflow(t *testing.T) {
	var manifest, workflow strings.Builder
	manifest.WriteString("inputs:\n  missing: {description: Omitted default}\n")
	workflow.WriteString("name: Local action\non: push\njobs:\n  validate:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@d23441a48e516b6c34aea4fa41551a30e30af803\n      - uses: ./.github/actions/sample\n        with:\n")
	for row := range strings.Lines(readFixture(t, "scalars.tsv")) {
		fields := strings.Split(strings.TrimSuffix(row, "\n"), "\t")
		name, defaultValue, actual, redundant := fields[0], fields[1], fields[2], fields[3]
		fmt.Fprintf(&manifest, "  %s: {default: %s}\n", name, defaultValue)
		fmt.Fprintf(&workflow, "          %s: %s", name, actual)
		if redundant == "1" {
			fmt.Fprintf(&workflow, " # want: ./.github/actions/sample %s omit-input", name)
		}
		workflow.WriteByte('\n')
	}
	metadata, reason := parseActionMetadata([]byte(manifest.String()), "scalar fixture")
	if reason != "" {
		t.Fatal(reason)
	}
	resolve := func(action string) (actionMetadata, string) {
		if action == "./.github/actions/sample" {
			return metadata, ""
		}
		return actionMetadata{}, "local action metadata is unavailable"
	}
	for _, name := range []string{"controls", "findings", "jobs-alias", "nested", "sequence"} {
		t.Run(name, func(t *testing.T) {
			path := name + ".yaml"
			assertFindings(t, readFixture(t, path+".txt"), WorkflowRef(path), resolve)
		})
	}
	t.Run("local-scalars", func(t *testing.T) {
		assertFindings(t, workflow.String(), "local.yaml", resolve)
	})
}

func TestEmptyWorkflow(t *testing.T) {
	for _, input := range []string{"", "# Empty workflow\n", "name: No jobs\n", "jobs: {check: {runs-on: ubuntu-latest}}\n"} {
		assertFindings(t, input, "empty.yaml", nil)
	}
}

func TestRemoteReferences(t *testing.T) {
	for _, row := range []struct{ entry, diagnostic string }{
		{"steps: [{uses: actions/checkout@v6}]", "full commit SHA"},
		{"uses: example/shared/.github/workflows/test.yml@main", "full commit SHA"},
		{"steps: [{uses: actions/setup-go@" + strings.Repeat("a", 40) + "}]", "review the input defaults"},
		{"steps: [{uses: 'docker://example/image:latest'}]", "SHA-256 digest"},
		{"steps: [{uses: 'docker://example/image@sha256:" + strings.Repeat("b", 64) + "'}]", ""},
		{"uses: example/shared/.github/workflows/test.yml@" + strings.Repeat("a", 40), ""},
	} {
		_, err := CheckWorkflow(strings.NewReader("jobs: {example: {"+row.entry+"}}"), "workflow.yml", nil)
		if row.diagnostic == "" {
			if err != nil {
				t.Fatal(err)
			}
		} else if err == nil || !strings.Contains(err.Error(), row.diagnostic) {
			t.Errorf("%s: want %q, got %v", row.entry, row.diagnostic, err)
		}
	}
}
