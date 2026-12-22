package main

import (
	"go/ast"
	goparser "go/parser"
	"go/token"
	"regexp"
	"slices"
	"strings"

	"github.com/prometheus/prometheus/promql/parser"
)

type edit struct {
	start, end int
	text       string
}

func literalFirst(expr string, math bool) (string, error) {
	var edits []edit
	swap := func(start, leftEnd, opStart, rightStart, end int, op string, wrap bool) {
		prefix := expr[rightStart:end] + expr[leftEnd:opStart] + mirror(op) + expr[opStart+len(op):rightStart]
		suffix := ""
		if wrap {
			prefix += "("
			suffix = ")"
		}
		edits = append(edits, edit{start, start, prefix}, edit{leftEnd, end, suffix})
	}

	if math {
		exprForParser := grafanaReference.ReplaceAllStringFunc(expr, func(reference string) string {
			return strings.Repeat("_", len(reference))
		})
		exprForParser = strings.NewReplacer("\n", " ", "**", "^ ").Replace(exprForParser)
		tree, err := goparser.ParseExpr(exprForParser)
		if err != nil {
			return "", err
		}
		ast.Inspect(tree, func(node ast.Node) bool {
			binary, ok := node.(*ast.BinaryExpr)
			if ok && mirror(binary.Op.String()) != "" && !mathNumber(binary.X) && mathNumber(binary.Y) {
				left, binaryLeft := binary.X.(*ast.BinaryExpr)
				swap(int(binary.X.Pos())-1, int(binary.X.End())-1, int(binary.OpPos)-1,
					int(binary.Y.Pos())-1, int(binary.Y.End())-1, binary.Op.String(),
					binaryLeft && left.Op.Precedence() <= binary.Op.Precedence())
			}
			return true
		})
	} else {
		tree, err := parser.NewParser(parser.Options{}).ParseExpr(expr)
		if err != nil {
			return "", err
		}
		parser.Inspect(tree, func(node parser.Node, _ []parser.Node) error {
			binary, ok := node.(*parser.BinaryExpr)
			if ok && mirror(binary.Op.String()) != "" && !promNumber(binary.LHS) && promNumber(binary.RHS) {
				left, right := binary.LHS.PositionRange(), binary.RHS.PositionRange()
				gap := parser.Lex(expr[left.End:right.Start])
				var operator parser.Item
				for gap.NextItem(&operator); operator.Typ == parser.COMMENT; gap.NextItem(&operator) {
				}
				leftBinary, binaryLeft := binary.LHS.(*parser.BinaryExpr)
				swap(int(left.Start), int(left.End), int(left.End+operator.Pos),
					int(right.Start), int(right.End), binary.Op.String(),
					binaryLeft && (leftBinary.Op.IsComparisonOperator() ||
						leftBinary.Op == parser.TRIM_UPPER || leftBinary.Op == parser.TRIM_LOWER))
			}
			return nil
		})
	}

	if len(edits) == 0 {
		return expr, nil
	}
	slices.SortStableFunc(edits, func(a, b edit) int { return a.start - b.start })
	var result strings.Builder
	offset := 0
	for replacement := range slices.Values(edits) {
		result.WriteString(expr[offset:replacement.start])
		result.WriteString(replacement.text)
		offset = replacement.end
	}
	result.WriteString(expr[offset:])
	return result.String(), nil
}

var grafanaReference = regexp.MustCompile(`(?P<reference>\$[a-zA-Z0-9_]+|\$\{[^}]+\})`)

func mathNumber(expr ast.Expr) bool {
	switch value := expr.(type) {
	case *ast.BasicLit:
		return value.Kind == token.INT || value.Kind == token.FLOAT
	case *ast.ParenExpr:
		return mathNumber(value.X)
	case *ast.UnaryExpr:
		return (value.Op == token.ADD || value.Op == token.SUB) && mathNumber(value.X)
	default:
		return false
	}
}

func promNumber(expr parser.Expr) bool {
	switch value := expr.(type) {
	case *parser.NumberLiteral:
		return true
	case *parser.ParenExpr:
		return promNumber(value.Expr)
	default:
		return false
	}
}

func mirror(op string) string {
	switch op {
	case ">":
		return "<"
	case "<":
		return ">"
	case ">=":
		return "<="
	case "<=":
		return ">="
	default:
		return ""
	}
}
