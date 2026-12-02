#!/usr/bin/env bash
set -eo pipefail

git_variables="$(git rev-parse --local-env-vars)"
while IFS= read -r variable; do
	unset "$variable"
done <<<"$git_variables"

directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT
go build -o "$directory/workflowcheck" ./cmd/workflowcheck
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

"$directory/workflowcheck" --list-metadata >"$directory/metadata"
grep -Eq '^actions/setup-node@v6 [^ ]+ architecture context-dependent:' "$directory/metadata"
grep -Eq '^actions/setup-node@v6 [^ ]+ package-manager-cache literal: "true"$' "$directory/metadata"
"$directory/workflowcheck" "${workflow%/*}" >"$directory/review"
test ! -s "$directory/review"

printf 'jobs: {sample: {steps: [{uses: ./.github/actions/sample, with: {empty: null}}]}}\n' >"$workflow"
git -C "$directory" add -- "${workflow#"$directory"/}"
status=0
"$directory/workflowcheck" "${workflow%/*}" >"$directory/review" 2>"$directory/diagnostics" || status=$?
test "$status" -eq 1
test ! -s "$directory/review"
test "$(cat "$directory/diagnostics")" = "$workflow:1: R35 ./.github/actions/sample empty [omit-input]: omit this input (documented default \"\" at $commit:${action#"$directory"/})"

printf 'name: Working copy only\n' >"$action"
"$directory/workflowcheck" "${workflow%/*}" >"$directory/review"
test "$(cat "$directory/review")" = "$workflow:1: ./.github/actions/sample left to review: local action metadata differs from the workflow revision in the worktree or cannot be verified"
git -C "$directory" add -- "${action#"$directory"/}"
git -C "$directory" restore --source=HEAD --worktree -- "${action#"$directory"/}"
"$directory/workflowcheck" "${workflow%/*}" >"$directory/review"
test "$(cat "$directory/review")" = "$workflow:1: ./.github/actions/sample left to review: local action metadata differs from the workflow revision in the index or cannot be verified"
