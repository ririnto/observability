#!/usr/bin/env bash
set -euo pipefail

output="$1"
mkdir -p "$output"
output="$(cd "$output" && pwd)"
directory="$(mktemp -d)"
trap 'rm -rf -- "$directory"' EXIT

install_tool() (
	local project="$1" version="$2" tool="$3"
	local name="${project##*/}"
	local release="https://github.com/$project/releases/download/v$version"
	local platform="$name-$version.linux-amd64"
	local archive="$platform.tar.gz"
	cd "$directory"
	curl --fail --silent --show-error --location --retry 3 "$release/sha256sums.txt" |
		awk -v archive="$archive" '$2 == archive { print }' >checksum
	curl --fail --silent --show-error --location --retry 3 --output "$archive" "$release/$archive"
	sha256sum --check --strict checksum
	tar -xzf "$archive" --strip-components=1 -C "$output" "$platform/$tool"
)

prometheus="$(go list -m -f '{{.Version}}' github.com/prometheus/prometheus)"
prometheus="${prometheus#v0.}"
prometheus_minor="${prometheus%%.*}"
alertmanager="$(go list -m -f '{{.Version}}' github.com/prometheus/alertmanager)"
install_tool prometheus/prometheus "$((prometheus_minor / 100)).$((prometheus_minor % 100)).${prometheus#*.}" promtool
install_tool prometheus/alertmanager "${alertmanager#v}" amtool
