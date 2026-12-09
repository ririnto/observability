#!/usr/bin/env bash
set -euo pipefail

tool="$1"
shift
if [[ -n ${OBSERVABILITY_TOOL_DIR:-} ]]; then
	exec "$OBSERVABILITY_TOOL_DIR/$tool" "$@"
fi
exec go tool "$tool" "$@"
