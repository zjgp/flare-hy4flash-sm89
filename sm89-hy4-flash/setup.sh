#!/usr/bin/env bash
# Hy4.1-Flash SM89 setup: install dependencies, convert BF16, export and locally
# sign the TP4 MXFP4 / TP8 K64 core. It does not start the server.
# Canonical entrypoints: setup-tp4.sh and setup-tp8.sh.
set -euo pipefail
pack=$(cd "$(dirname "$0")" && pwd -P)
mode=--mxfp4
case "${1:-}" in
    --mxfp4) mode=--mxfp4; shift ;;
    --tp8) mode=--tp8; shift ;;
    --k64-tp8) mode=--k64-tp8; shift ;;
esac
if [[ $# -lt 1 || $# -gt 2 ]]; then
    echo "Usage: bash sm89-hy4-flash/setup-tp4.sh WORK_DIR [BF16_DIR]" >&2
    echo "       bash sm89-hy4-flash/setup-tp8.sh WORK_DIR [BF16_DIR]" >&2
    echo "       bash sm89-hy4-flash/setup.sh [--mxfp4|--tp8|--k64-tp8] WORK_DIR [BF16_DIR]" >&2
    exit 2
fi
work=$1
src=${2:-}

# shellcheck source=scripts/hy41-env.sh
source "$pack/scripts/hy41-env.sh"
if [[ -z ${SM89_PYTHON:-} ]]; then
    echo "Note: the hyflare conda environment was not found; setup will create a private venv under WORK_DIR." >&2
fi

expected=hy41-tp4-mxfp4-8192
if [[ $mode == --tp8 ]]; then expected=hy41-tp8-mxfp4-8192; fi
if [[ $mode == --k64-tp8 ]]; then expected=hy41-tp8-k64-8192; fi
if [[ -d "$work" && -f "$work/tensor-parallel" ]]; then
    current=$(cat "$work/tensor-parallel")
    if [[ $current != "$expected" ]]; then
        reusable=true
        for path in "$work/raw-core.txt" "$work/k128" "$work/mxfp4" "$work/cores/optimized"; do
            [[ -e $path ]] && reusable=false
        done
        if [[ -d "$work/cores/models" ]] &&
           find "$work/cores/models" -name model.safetensors -print -quit 2>/dev/null | grep -q .; then
            reusable=false
        fi
        if [[ $reusable == true ]]; then
            echo "$expected" > "$work/tensor-parallel"
            echo "Workspace recipe updated: $current -> $expected"
        else
            echo "Workspace belongs to recipe $current; use a fresh private directory for $expected" >&2
            exit 1
        fi
    fi
fi

args=("$work")
if [[ -n $src ]]; then args+=("$src"); fi
if [[ $mode == --mxfp4 ]]; then
    echo "== Install, convert BF16 to MXFP4, export and sign the TP4 core =="
elif [[ $mode == --tp8 ]]; then
    echo "== Install, convert BF16 to MXFP4, export and sign the TP8 core =="
else
    echo "== Install, convert BF16 to K64 FP8 + BF16 Engram, export and sign the TP8 core =="
fi
bash "$pack/hy41.sh" "$mode" build "${args[@]}"
echo "== Verify the signed core =="
bash "$pack/hy41.sh" "$mode" check "$work"
echo
echo "Setup finished. Start the server with:"
case "$mode" in
    --tp8) echo "  bash $pack/serverun.sh --tp8 $work" ;;
    --k64-tp8) echo "  bash $pack/server-tp8.sh $work" ;;
    *) echo "  bash $pack/server-tp4.sh $work" ;;
esac
