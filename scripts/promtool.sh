#!/bin/sh
set -eu

version=2.43.0
platform="$(go env GOHOSTOS)-$(go env GOHOSTARCH)"
release="prometheus-$version.$platform"
directory="${OBSERVABILITY_TOOL_DIR:-node_modules/.cache/observability}/$release"
binary="$directory/promtool"

if [ ! -x "$binary" ]; then
	mkdir -p "$directory"
	scratch=$(mktemp -d "$directory/download.XXXXXX")
	trap 'rm -rf -- "$scratch"' EXIT
	(
		cd "$scratch"
		url="https://github.com/prometheus/prometheus/releases/download/v$version"
		archive="$release.tar.gz"
		curl -fsSL "$url/$archive" -o "$archive"
		curl -fsSL "$url/sha256sums.txt" -o sha256sums.txt
		awk -v archive="$archive" '$2 == archive { print; found++ } END { exit found != 1 }' sha256sums.txt >checksum
		if command -v sha256sum >/dev/null 2>&1; then
			sha256sum -c checksum >&2
		else
			shasum -a 256 -c checksum >&2
		fi
		tar -xzf "$archive" "$release/promtool"
	)
	mv -- "$scratch/$release/promtool" "$binary"
	rm -rf -- "$scratch"
	trap - EXIT
fi

exec "$binary" "$@"
