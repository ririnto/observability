#!/usr/bin/env bash
set -euo pipefail

directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT

formatyaml="$1"
"$formatyaml" -check rendered/*.yaml
cat >"$directory/passing.yaml" <<'YAML'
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
sed 's/description: |-/description: |/' "$directory/passing.yaml" >"$directory/block.yaml"
sed 's/0 < requests_total/requests_total > 0/' "$directory/passing.yaml" >"$directory/comparison.yaml"
printf 'summary: &summary Requests detected\n' >"$directory/anchor.yaml"
sed "s/(-0.5 <= \${latency result})/(\${latency result} >= -0.5)/" "$directory/passing.yaml" >"$directory/math.yaml"

"$formatyaml" -check "$directory/passing.yaml"
for fixture in block comparison anchor math; do
	case "$fixture" in
	block) expected='use |- for a multiline scalar' ;;
	comparison | math) expected='put numeric literals on the left of ordering comparisons' ;;
	anchor) expected='use an anchor on a mapping with a merge key' ;;
	esac
	if diagnostic="$("$formatyaml" -check "$directory/$fixture.yaml" 2>&1)"; then
		printf 'Accepted invalid rule YAML: %s\n' "$fixture" >&2
		exit 1
	elif [[ $diagnostic != *"$expected"* ]]; then
		printf '%s\n' "$diagnostic" >&2
		exit 1
	fi
done

cat >"$directory/multiple.yaml" <<'YAML'
expr: 0 < up
---
expr: 0 < requests_total
YAML
printf 'expr: 0 < up\nexpr: 0 < requests_total\n' >"$directory/duplicate.yaml"
for fixture in multiple duplicate; do
	case "$fixture" in
	multiple) expected='expected one YAML mapping document' ;;
	duplicate) expected='mapping key "expr" already defined' ;;
	esac
	file="$directory/$fixture.yaml"
	cp "$file" "$directory/original.yaml"
	for mode in check rewrite; do
		args=("$file")
		if [[ $mode == check ]]; then
			args=(-check "$file")
		fi
		if diagnostic="$("$formatyaml" "${args[@]}" 2>&1)"; then
			printf 'Accepted invalid YAML fixture %s in %s mode.\n' "$fixture" "$mode" >&2
			exit 1
		elif [[ $diagnostic != *"$expected"* ]]; then
			printf '%s\n' "$diagnostic" >&2
			exit 1
		fi
	done
	cmp "$directory/original.yaml" "$file"
done

cat >"$directory/generate.yaml" <<'YAML'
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
"$formatyaml" "$directory/generate.yaml"
"$formatyaml" -check "$directory/generate.yaml"
cat >"$directory/expected.yaml" <<'YAML'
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
diff -u "$directory/expected.yaml" "$directory/generate.yaml"
