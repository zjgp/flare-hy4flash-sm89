#!/usr/bin/env bash
# Hy4.1-Flash SM89 TP8 server entrypoint: 8 GPUs, K64 FP8 routed experts with BF16 Engram.
# Reuses the signed core in WORK_DIR. Runs in the foreground; Ctrl+C stops it.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
exec bash "$pack/serverun.sh" --k64-tp8 "$@"
