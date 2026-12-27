#!/usr/bin/env bash
# Hy4.1-Flash SM89 TP4 entrypoint: 4 GPUs, MXFP4 routed experts.
# Builds/verifies the core (recipe hy41-tp4-mxfp4-8192); does not start the server.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
exec bash "$pack/setup.sh" --mxfp4 "$@"
