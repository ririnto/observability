package main

import (
	_ "embed"
	"encoding/json"
	"flag"
	"fmt"
	"os"

	"cuelang.org/go/cue"
	"cuelang.org/go/cue/cuecontext"
	cueerrors "cuelang.org/go/cue/errors"
)

//go:embed schema/dashboard_spec.cue
var dashboardSpecSchema string

//go:embed schema/dashboard_kind.cue
var classicDashboardSchema string

type dashboard struct {
	APIVersion string `json:"apiVersion"`
	Kind       string `json:"kind"`
	Metadata   struct {
		Name string `json:"name"`
	} `json:"metadata"`
	Spec json.RawMessage `json:"spec"`
}

func main() {
	classic := flag.Bool("classic", false, "validate Classic dashboards")
	flag.Parse()
	if flag.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "Usage: dashboardcheck [-classic] DASHBOARD.json [DASHBOARD.json ...]")
		os.Exit(2)
	}
	if err := check(flag.Args(), *classic); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func check(paths []string, classic bool) error {
	schema, specPath := dashboardSpecSchema, "DashboardSpec"
	if classic {
		schema, specPath = classicDashboardSchema, "lineage.schemas[0].schema.spec"
	}

	ctx := cuecontext.New()
	compiled := ctx.CompileString(schema)
	if err := compiled.Err(); err != nil {
		return fmt.Errorf("compile Grafana schema: %w", err)
	}
	spec := compiled.LookupPath(cue.ParsePath(specPath))
	if err := spec.Err(); err != nil {
		return fmt.Errorf("find Grafana dashboard schema: %w", err)
	}
	if classic {
		spec = spec.Unify(ctx.CompileString(`{uid!: !="", title!: !="", panels!: [_, ...]}`))
	}
	for _, path := range paths {
		data, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		if !classic {
			var resource dashboard
			if err := json.Unmarshal(data, &resource); err != nil {
				return fmt.Errorf("%s: %w", path, err)
			}
			if resource.APIVersion != "dashboard.grafana.app/v2" || resource.Kind != "Dashboard" || resource.Metadata.Name == "" {
				return fmt.Errorf("%s: expected a named dashboard.grafana.app/v2 Dashboard", path)
			}
			data = resource.Spec
		} else if !json.Valid(data) {
			return fmt.Errorf("%s: invalid JSON", path)
		}
		if err := spec.Unify(ctx.CompileBytes(data)).Validate(cue.Final(), cue.Concrete(!classic)); err != nil {
			return fmt.Errorf("%s: %s", path, cueerrors.Details(err, nil))
		}
		fmt.Println(path, "matches the Grafana dashboard schema")
	}
	return nil
}
