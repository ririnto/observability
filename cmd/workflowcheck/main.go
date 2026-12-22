// Command workflowcheck checks workflow action refs and inputs without network access.
package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"go.yaml.in/yaml/v3"
)

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "Usage: workflowcheck WORKFLOWS_DIRECTORY | --list-metadata")
		os.Exit(2)
	}
	if os.Args[1] == "--list-metadata" {
		printMetadata()
		return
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
	var findings []error
	for file := range slices.Values(files) {
		ext := filepath.Ext(file.Name())
		if !file.IsDir() && (ext == ".yaml" || ext == ".yml") {
			findings = append(findings, checkWorkflow(filepath.Join(directory, file.Name())))
		}
	}
	return errors.Join(findings...)
}

type actionStep struct {
	ref      string
	inputs   yamlSource
	metadata actionMetadata
}

type WorkflowRef string

type ResolveLocal func(action string) (actionMetadata, string)

type Finding struct {
	Workflow                      WorkflowRef
	Line                          int
	Action, Input, Advice, Detail string
	Default, Revision             string
}

func (finding Finding) String() string {
	if finding.Advice == "" {
		return fmt.Sprintf("%s:%d: %s left to review: %s", finding.Workflow, finding.Line, finding.Action, finding.Detail)
	}
	return fmt.Sprintf("%s:%d: R35 %s %s [%s]: %s (documented default %q at %s)",
		finding.Workflow, finding.Line, finding.Action, finding.Input, finding.Advice, finding.Detail, finding.Default, finding.Revision)
}

func checkWorkflow(path string) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	var revision *workflowRevision
	findings, err := CheckWorkflow(file, WorkflowRef(path), func(action string) (actionMetadata, string) {
		if revision == nil {
			revision = readWorkflowRevision(path)
		}
		return revision.localMetadata(action)
	})
	closeErr := file.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	var redundant []error
	for finding := range slices.Values(findings) {
		if finding.Advice == "" {
			if _, err := fmt.Fprintln(os.Stdout, finding); err != nil {
				return fmt.Errorf("write local action review report: %w", err)
			}
		} else {
			redundant = append(redundant, errors.New(finding.String()))
		}
	}
	return errors.Join(redundant...)
}

func CheckWorkflow(input io.Reader, path WorkflowRef, resolveLocal ResolveLocal) ([]Finding, error) {
	data, err := io.ReadAll(input)
	if err != nil {
		return nil, err
	}
	var document yaml.Node
	if err := yaml.Unmarshal(data, &document); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	if len(document.Content) == 0 {
		return nil, nil
	}

	root := yamlSource{aliases: referencedAnchors(&document)}.child(document.Content[0])
	jobs := root.field("jobs")
	var actions []actionStep
	mappingUsers := make(map[*yaml.Node][]actionStep)
	var findings []Finding
	var invalidRefs []error
	for key, jobNode := range mappingPairs(jobs.node) {
		job := jobs.child(key).child(jobNode)
		if err := checkReleaseRef(path, job.field("uses")); err != nil {
			invalidRefs = append(invalidRefs, err)
		}
		steps := job.field("steps")
		workspaceMayDiffer := false
		if steps.node != nil && steps.node.Kind == yaml.SequenceNode {
			for node := range slices.Values(steps.node.Content) {
				step := steps.child(node)
				uses, inputs := step.field("uses"), step.field("with")
				if uses.node != nil {
					if err := checkReleaseRef(path, uses); err != nil {
						invalidRefs = append(invalidRefs, err)
					}
					ref := uses.node.Value
					metadata := actionDefaults[ref]
					if strings.HasPrefix(ref, "./") {
						var reason string
						if workspaceMayDiffer {
							reason = "an earlier step may replace the workspace"
						} else {
							metadata, reason = resolveLocal(ref)
						}
						if reason != "" {
							findings = append(findings, Finding{Workflow: path, Line: uses.line(), Action: ref, Detail: reason})
						}
					}
					if inputs.node != nil && inputs.node.Kind == yaml.MappingNode {
						inputs.anchors = slices.Concat(inputs.anchors, uses.anchors)
						action := actionStep{ref: ref, inputs: inputs, metadata: metadata}
						actions = append(actions, action)
						mappingUsers[inputs.node] = append(mappingUsers[inputs.node], action)
					}
				}
				workspaceMayDiffer = workspaceMayDiffer || mayReplaceWorkspace(uses.node, inputs, step.field("run").node)
			}
		}
	}
	for action := range slices.Values(actions) {
		findings = append(findings, checkInputs(path, action, mappingUsers[action.inputs.node])...)
	}
	return findings, errors.Join(invalidRefs...)
}

func (source yamlSource) line() int {
	if source.collection != nil {
		return source.collection.Line
	}
	return source.origin.Line
}

func checkInputs(path WorkflowRef, action actionStep, users []actionStep) []Finding {
	var findings []Finding
	for key, value := range mappingPairs(action.inputs.node) {
		name := resolveAlias(key).Value
		input := action.metadata.input(name)
		actual, known := runnerScalar(value)
		if known && !strings.Contains(actual, "${{") && input.kind == literalDefault && actual == input.value {
			source := action.inputs.child(key).child(value)
			line := key.Line
			var otherRefs []string
			sharedDefault := true
			for user := range slices.Values(users) {
				defaultForUser := user.metadata.input(name)
				sharedDefault = sharedDefault && defaultForUser.kind == literalDefault && defaultForUser.value == actual
				if !slices.Contains(otherRefs, user.ref) {
					otherRefs = append(otherRefs, user.ref)
				}
			}

			advice, fix := "omit-input", "omit this input"
			switch {
			case source.collection != nil:
				line = source.line()
				advice, fix = "detach-and-omit", "detach this step's mapping and omit this input from the detached mapping. Preserve the shared definition"
				if source.collection.Alias != action.inputs.node {
					fix = "expand the enclosing aliases for this step, then " + fix
				}
			case source.origin.Kind == yaml.AliasNode:
				line = source.line()
				advice, fix = "hand-edit", "hand edit this value alias and preserve its anchor and every use"
			case !sharedDefault:
				advice, fix = "shared-definition", "review this shared definition by hand"
			case len(source.anchors) != 0:
				advice, fix = "hand-edit", "hand edit this input and preserve the referenced anchors"
			default:
				for node := range slices.Values([]*yaml.Node{key, value}) {
					if node.Anchor != "" {
						fix += fmt.Sprintf(" together with its unused anchor &%s", node.Anchor)
					}
				}
			}
			if !sharedDefault {
				fix += ". Actions using this mapping: " + strings.Join(otherRefs, ", ")
			}
			seenAnchors := make(map[*yaml.Node]bool)
			for anchor := range slices.Values(source.anchors) {
				if !seenAnchors[anchor] {
					fix += fmt.Sprintf(". Anchor &%s defined at %s:%d", anchor.Anchor, path, anchor.Line)
					for alias := range slices.Values(source.aliases[anchor]) {
						fix += fmt.Sprintf(", alias %s:%d", path, alias.Line)
					}
					seenAnchors[anchor] = true
				}
			}
			findings = append(findings, Finding{
				Workflow: path, Line: line, Action: action.ref, Input: name, Advice: advice, Detail: fix,
				Default: input.value, Revision: action.metadata.revision,
			})
		}
	}
	return findings
}
