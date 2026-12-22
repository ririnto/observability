package main

import (
	"bytes"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"

	"github.com/prometheus/prometheus/promql/parser"
	"go.yaml.in/yaml/v3"
)

func main() {
	stripComments := flag.Bool("strip-promql-comments", false, "strip comments from rule expressions")
	check := flag.Bool("check", false, "check rule YAML style without rewriting files")
	flag.Parse()
	if flag.NArg() == 0 {
		fmt.Fprintln(os.Stderr, "Usage: formatyaml [-check] [-strip-promql-comments] FILE.yaml [FILE.yaml ...]")
		os.Exit(2)
	}
	failed := false
	for path := range slices.Values(flag.Args()) {
		if err := format(path, *stripComments, *check); err != nil {
			fmt.Fprintf(os.Stderr, "%s: %v\n", path, err)
			failed = true
		}
	}
	if failed {
		os.Exit(1)
	}
}

func format(path string, stripComments, check bool) error {
	input, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	var document, extra yaml.Node
	decoder := yaml.NewDecoder(bytes.NewReader(input))
	if err := decoder.Decode(&document); err != nil {
		return err
	}
	if len(document.Content) != 1 || document.Content[0].Kind != yaml.MappingNode {
		return errors.New("expected one YAML mapping document")
	}
	if err := decoder.Decode(&extra); err == nil {
		return errors.New("expected one YAML mapping document")
	} else if !errors.Is(err, io.EOF) {
		return err
	}
	var mapping map[string]any
	if err := document.Decode(&mapping); err != nil {
		return err
	}
	if check {
		return applyStyle(&document, strings.Split(string(input), "\n"), false)
	}
	if err := document.Encode(mapping); err != nil {
		return err
	}
	if err := applyStyle(&document, nil, stripComments); err != nil {
		return err
	}
	output, err := yaml.Marshal(&document)
	if err != nil {
		return err
	}
	return os.WriteFile(path, output, 0o644)
}

func applyStyle(node *yaml.Node, lines []string, stripComments bool) error {
	var findings []error
	if node.Kind == yaml.ScalarNode {
		block := node.Style&(yaml.LiteralStyle|yaml.FoldedStyle) != 0 || strings.Contains(node.Value, "\n")
		if lines == nil && block {
			node.Value = strings.TrimRight(node.Value, "\n")
			node.Style = yaml.LiteralStyle
		}
		if lines != nil {
			if node.Anchor != "" {
				findings = append(findings, fmt.Errorf("line %d: use an anchor on a mapping with a merge key", node.Line))
			}
			if block && (node.Style&yaml.LiteralStyle == 0 ||
				!slices.Contains(strings.Fields(strings.SplitN(lines[node.Line-1], "#", 2)[0]), "|-")) {
				findings = append(findings, fmt.Errorf("line %d: use |- for a multiline scalar", node.Line))
			}
		}
	}
	if node.Kind == yaml.MappingNode {
		math := false
		for i := 0; i < len(node.Content); i += 2 {
			if node.Content[i].Value == "type" && node.Content[i+1].Value == "math" {
				math = true
			}
		}
		for i := 0; i < len(node.Content); i += 2 {
			key, value := node.Content[i].Value, node.Content[i+1]
			if value.Kind == yaml.ScalarNode && (key == "expr" || math && key == "expression") {
				if stripComments && key == "expr" {
					findings = append(findings, stripExpressionComments(value))
				}
				normalized, err := literalFirst(value.Value, key == "expression")
				if err != nil {
					findings = append(findings, fmt.Errorf("line %d: parse %s: %w", value.Line, key, err))
				} else if lines == nil {
					value.Value = normalized
				} else if normalized != value.Value {
					findings = append(findings, fmt.Errorf("line %d: put numeric literals on the left of ordering comparisons", value.Line))
				}
			}
		}
	}
	for child := range slices.Values(node.Content) {
		findings = append(findings, applyStyle(child, lines, stripComments))
	}
	return errors.Join(findings...)
}

func stripExpressionComments(node *yaml.Node) error {
	expr := node.Value
	if !strings.Contains(expr, "#") {
		return nil
	}
	lexer := parser.Lex(expr)
	var stripped strings.Builder
	from := 0
	for {
		var token parser.Item
		lexer.NextItem(&token)
		switch token.Typ {
		case parser.EOF:
			if from > 0 {
				stripped.WriteString(expr[from:])
				node.Value = stripped.String()
			}
			return nil
		case parser.ERROR:
			return fmt.Errorf("lex PromQL at byte %d: %s", token.Pos, token.Val)
		case parser.COMMENT:
			start := int(token.Pos)
			end := start + len(token.Val)
			lineStart := strings.LastIndexAny(expr[:start], "\r\n") + 1
			start = lineStart + len(strings.TrimRight(expr[lineStart:start], " \t"))
			if start == lineStart {
				if end < len(expr) && expr[end] == '\r' {
					end++
				}
				if end < len(expr) && expr[end] == '\n' {
					end++
				}
			}
			stripped.WriteString(expr[from:start])
			from = end
		}
	}
}
