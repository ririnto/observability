#!/usr/bin/env bash
set -eo pipefail
directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT
workflowcheck="$1"
"$workflowcheck" .github/workflows
git_variables="$(git rev-parse --local-env-vars)"
while IFS= read -r variable; do
	unset "$variable"
done <<<"$git_variables"
workflow="$directory/.github/workflows/sample.yaml"
action="$directory/.github/actions/sample/action.yaml"
mkdir -p "${workflow%/*}" "${action%/*}"
printf 'inputs: {empty: {default: null}}\n' >"$action"
printf "jobs: {sample: {steps: [{uses: ./.github/actions/sample, with: {empty: 'null'}}]}}\n" >"$workflow"
git -C "$directory" init --quiet
git -C "$directory" add .github
tree="$(git -C "$directory" write-tree)"
commit="$(git -C "$directory" -c user.name=Fixture -c user.email=fixture@example.invalid commit-tree "$tree" -m 'Record workflow fixture')"
git -C "$directory" update-ref HEAD "$commit"
echo 'workflowcheck CLI: HEAD metadata permits a distinct input'
"$workflowcheck" "${workflow%/*}" | cmp -s /dev/null -
echo 'workflowcheck CLI: staged workflow reports a redundant input'
printf 'jobs: {sample: {steps: [{uses: ./.github/actions/sample, with: {empty: null}}]}}\n' >"$workflow"
git -C "$directory" add -- "${workflow#"$directory"/}"
status=0
"$workflowcheck" "${workflow%/*}" >"$directory/review" 2>"$directory/diagnostics" || status=$?
test "$status" -eq 1
test ! -s "$directory/review"
test "$(<"$directory/diagnostics")" = "$workflow:1: R35 ./.github/actions/sample empty [omit-input]: omit this input (documented default \"\" at $commit:${action#"$directory"/})"
echo 'workflowcheck CLI: a worktree metadata change needs review'
printf 'name: Working copy only\n' >"$action"
"$workflowcheck" "${workflow%/*}" >"$directory/review"
test "$(<"$directory/review")" = "$workflow:1: ./.github/actions/sample left to review: local action metadata differs from the workflow revision in the worktree or cannot be verified"
echo 'workflowcheck CLI: an index metadata change needs review'
git -C "$directory" add -- "${action#"$directory"/}"
git -C "$directory" restore --source=HEAD --worktree -- "${action#"$directory"/}"
"$workflowcheck" "${workflow%/*}" >"$directory/review"
test "$(<"$directory/review")" = "$workflow:1: ./.github/actions/sample left to review: local action metadata differs from the workflow revision in the index or cannot be verified"
echo 'workflowcheck CLI: validates remote use sites, not provenance or image digests'
cat >"$workflow" <<'YAML'
# Metadata provenance: actions/checkout@0123456789abcdef0123456789abcdef01234567
jobs:
  reuse-local:
    uses: ./.github/workflows/local.yaml
  reuse-tag:
    uses: owner/project/.github/workflows/build.yml@v1.3.0
  reuse-branch:
    uses: owner/project/.github/workflows/build.yml@main
  sample:
    runs-on: ubuntu-latest
    env:
      SOURCE_REVISION: 0123456789abcdef0123456789abcdef01234567
    steps:
      - uses: actions/checkout@v6
      - uses: owner/project/subdir@v2.4.1-rc.1
      - uses: docker://alpine@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
      - uses: &pin actions/checkout@0123456789abcdef0123456789abcdef01234567
      - uses: *pin
YAML
status=0
"$workflowcheck" "${workflow%/*}" >"$directory/review" 2>"$directory/diagnostics" || status=$?
test "$status" -eq 1
test ! -s "$directory/review"
cat <<EOF_EXPECTED | cmp -s "$directory/diagnostics" -
$workflow:8: owner/project/.github/workflows/build.yml@main: use a versioned release tag such as @v6, not a commit SHA or branch
$workflow:17: actions/checkout@0123456789abcdef0123456789abcdef01234567: use a versioned release tag such as @v6, not a commit SHA or branch
$workflow:18: actions/checkout@0123456789abcdef0123456789abcdef01234567: use a versioned release tag such as @v6, not a commit SHA or branch
EOF_EXPECTED
