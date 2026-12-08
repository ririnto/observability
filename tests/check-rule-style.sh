#!/usr/bin/env bash
set -euo pipefail

directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT

CGO_ENABLED=0 go build -o "$directory/formatyaml" ./cmd/formatyaml
"$directory/formatyaml" -check rendered/*.yaml
cd "$directory"
cat >passing.yaml <<'YAML'
rules:
  - expr: |-
      (0 < requests_total) and (errors_total <= requests_total)
      or (probe_success == 0)
    annotations:
      <<: &summary
        summary: Requests detected
      description: |-
        Requests detected
  - annotations:
      <<: *summary
  - type: math
    expression: (-0.5 <= ${latency result}) && ($A != 0)
YAML
sed 's/description: |-/description: |/' passing.yaml >block.yaml
sed 's/0 < requests_total/requests_total > 0/' passing.yaml >comparison.yaml
printf 'summary: &summary Requests detected\n' >anchor.yaml
sed "s/(-0.5 <= \${latency result})/(\${latency result} >= -0.5)/" passing.yaml >math.yaml

./formatyaml -check passing.yaml
for fixture in block comparison anchor math; do
	case "$fixture" in
	block) expected='use |- for a multiline scalar' ;;
	comparison | math) expected='put numeric literals on the left of ordering comparisons' ;;
	anchor) expected='use an anchor on a mapping with a merge key' ;;
	esac
	if diagnostic="$(./formatyaml -check "$fixture.yaml" 2>&1)"; then
		printf 'Accepted invalid rule YAML: %s\n' "$fixture" >&2
		exit 1
	elif [[ $diagnostic != *"$expected"* ]]; then
		printf '%s\n' "$diagnostic" >&2
		exit 1
	fi
done

cat >generate.yaml <<'YAML'
expr: |
  (up{path="a > 2"} > 0) and (errors_total <= requests_total)
  or (probe_success == 0)
rules:
  - expr: up > bool 1 > bool 2
  - expr: up < -1.5e-2
  - expr: |-
      sum(up)
      > 0
  - type: math
    expression: abs(${latency result}) ** 2 > 3
YAML
./formatyaml generate.yaml
./formatyaml -check generate.yaml
cat >expected.yaml <<'YAML'
expr: |-
    (0 < up{path="a > 2"}) and (errors_total <= requests_total)
    or (probe_success == 0)
rules:
    - expr: 2 < bool (1 < bool up)
    - expr: -1.5e-2 > up
    - expr: |-
        0
        < sum(up)
    - expression: 3 < abs(${latency result}) ** 2
      type: math
YAML
diff -u expected.yaml generate.yaml
