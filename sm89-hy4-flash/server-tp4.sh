#!/usr/bin/env bash
# Hy4.1-Flash SM89 TP4 server entrypoint: 4 GPUs, MXFP4 routed experts.
# Reuses the signed core in WORK_DIR. Runs in the foreground; Ctrl+C stops it.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
exec bash "$pack/serverun.sh" --mxfp4 "$@"
