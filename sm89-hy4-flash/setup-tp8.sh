#!/usr/bin/env bash
# Hy4.1-Flash SM89 TP8 entrypoint: 8 GPUs, K64 FP8 routed experts with BF16 Engram.
# Builds/verifies the core (recipe hy41-tp8-k64-8192); does not start the server.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
exec bash "$pack/setup.sh" --k64-tp8 "$@"
