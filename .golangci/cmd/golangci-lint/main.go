package main

import (
	"fmt"
	"os"
	"runtime"
	"runtime/debug"
	"slices"

	"github.com/golangci/golangci-lint/v2/pkg/commands"
	"github.com/golangci/golangci-lint/v2/pkg/exitcodes"
	_ "go.uber.org/nilaway/cmd/gclplugin"
)

func main() {
	info := commands.BuildInfo{GoVersion: runtime.Version()}
	if build, ok := debug.ReadBuildInfo(); ok {
		for dependency := range slices.Values(build.Deps) {
			if dependency.Path == "github.com/golangci/golangci-lint/v2" {
				info.Version = dependency.Version
				break
			}
		}
	}
	if err := commands.Execute(info); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(exitcodes.Failure)
	}
}
