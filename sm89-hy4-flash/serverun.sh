#!/usr/bin/env bash
# Hy4.1-Flash SM89 server launcher. Reuses the signed core produced by setup.sh.
# Canonical entrypoints: server-tp4.sh and server-tp8.sh.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
mode=--mxfp4
case "${1:-}" in
    --mxfp4) mode=--mxfp4; shift ;;
    --tp8) mode=--tp8; shift ;;
    --k64-tp8) mode=--k64-tp8; shift ;;
esac
if [[ $# -ne 1 ]]; then
    echo "Usage: bash sm89-hy4-flash/server-tp4.sh WORK_DIR" >&2
    echo "       bash sm89-hy4-flash/server-tp8.sh WORK_DIR" >&2
    echo "       bash sm89-hy4-flash/serverun.sh [--mxfp4|--tp8|--k64-tp8] WORK_DIR" >&2
    exit 2
fi
work=$1

# shellcheck source=scripts/hy41-env.sh
source "$pack/scripts/hy41-env.sh"

exec bash "$pack/hy41.sh" "$mode" serve "$work"
