#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$(realpath "$0")")"
BIN="target/maxperf/horizon-client"
if [[ ! -x "$BIN" ]]; then
  echo 'Run ./build-maxperf.sh first.' >&2
  exit 1
fi
RESOURCES="${HORIZON_RESOURCES:-.local/horizon-client/26.3}"
if [[ ! -d "$RESOURCES" ]]; then
  echo "Horizon resources not found: $RESOURCES" >&2
  echo 'Set HORIZON_RESOURCES to the prepared resource directory.' >&2
  exit 1
fi
exec "$BIN" --resources "$RESOURCES" "$@"
