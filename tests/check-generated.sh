#!/usr/bin/env bash
set -euo pipefail

directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT

go tool task generate OUTPUT_DIR="$directory"
diff -ru rendered "$directory"
if [[ ${1:-} == --replay ]]; then
	pnpm --filter @observability/formal-verification check:node-textfile "$directory"
fi
