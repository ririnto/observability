#!/usr/bin/env bash
set -euo pipefail

tool="$1"
shift
if [[ -n ${OBSERVABILITY_TOOL_DIR:-} ]]; then
	exec "$OBSERVABILITY_TOOL_DIR/$tool" "$@"
fi
case "$tool" in
alertparity | dashboardcheck | formatyaml) exec go run "./cmd/$tool" "$@" ;;
*) exec go tool "$tool" "$@" ;;
esac
