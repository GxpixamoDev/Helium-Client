#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$(realpath "$0")")"
export RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C target-cpu=native"
echo 'Building Horizon with host-CPU tuning and fat LTO (first build may take a while)...'
cargo build --profile maxperf -p horizon-client
BIN="target/maxperf/horizon-client"
if [[ ! -x "$BIN" ]]; then
  echo "Build completed, but expected executable was not found: $BIN" >&2
  exit 1
fi
printf '\nBuild succeeded: %s\n' "$BIN"
printf 'Launch with: ./run-maxperf.sh\n'
