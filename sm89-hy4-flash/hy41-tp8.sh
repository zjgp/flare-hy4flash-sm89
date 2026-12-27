#!/usr/bin/env bash
# Earlier compatibility entry retained for existing commands.
# Without --tp8 it uses the default TP4 MXFP4 workflow; --tp8 selects TP8 MXFP4.
# New deployments should use setup-tp4.sh/setup-tp8.sh and server-tp4.sh/server-tp8.sh.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
action=${1:-help}
shift || true
mode=()
if [[ ${1:-} == --tp8 ]]; then
    mode=(--tp8)
    shift
fi
case "$action" in
    up)
        bash "$pack/setup.sh" "${mode[@]}" "$@"
        exec bash "$pack/serverun.sh" "${mode[@]}" "${@:1:1}"
        ;;
    build|setup)
        exec bash "$pack/setup.sh" "${mode[@]}" "$@"
        ;;
    serve|server|serverun)
        exec bash "$pack/serverun.sh" "${mode[@]}" "$@"
        ;;
    *)
        echo "Usage: bash sm89-hy4-flash/hy41-tp8.sh {up|build|setup|serve} [--tp8] [WORK_DIR] [BF16_DIR]" >&2
        exit 2
        ;;
esac
