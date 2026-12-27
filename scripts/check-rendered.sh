#!/usr/bin/env sh
set -e
directory="$(mktemp -d "${TMPDIR:-/tmp}/observability-rendered.XXXXXX")"
trap 'rm -rf -- "$directory"' EXIT
touch "$directory/obsolete.yaml"
go tool task generate:artifacts OUTPUT_DIR="$directory" REPLACE=true
if ! diff -qr rendered "$directory"; then
	echo 'rendered/ differs from a fresh generation. Run go tool task generate and commit the output.' >&2
	exit 1
fi
