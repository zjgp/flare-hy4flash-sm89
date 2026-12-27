#!/usr/bin/env bash
# Keep the BF16 conversion, DFly2.1 recipe and publisher isolated from Hy4 workspaces.
set -euo pipefail
umask 077
pack=$(cd "$(dirname "$0")" && pwd -P)
kit="$pack/hy41"
tp=4
recipe=hy41-tp4-k128-8192
devices=0,1,2,3
fmt=k128
options=()
bench_chunk=8192
mxfp4=0
k64=0
if [[ ${1:-} == --tp4-tuned ]]; then
    recipe=hy41-tp4-k128-4096-tuned
    bench_chunk=4096
    shift
elif [[ ${1:-} == --tp2 || ${1:-} == --tp2-short || ${1:-} == --tp2-c ]]; then
    variant=$1
    shift
    tp=2
    recipe=hy41-tp2-mxfp4-4096
    devices=0,1
    fmt=mxfp4
    options=(--fp4)
    bench_chunk=4096
    mxfp4=1
    if [[ $variant == --tp2-c ]]; then
        recipe=hy41-tp2-mxfp4-short8c
        bench_chunk=2048
    elif [[ $variant == --tp2-short ]]; then
        recipe=hy41-tp2-mxfp4-short8
        bench_chunk=2048
    fi
    case "${1:-}" in
        up|build|setup|download|source|prepare|offline|gpu|check|serve|bench) ;;
        *) echo "Usage: bash sm89-hy4-flash/hy41-tp2[-short|-c].sh {up|build|setup|download|source|prepare|offline|gpu|check|serve|bench} WORK_DIR [BF16_DIR]" >&2; exit 2 ;;
    esac
fi
if [[ ${1:-} == --tp8 ]]; then
    shift
    tp=8
    recipe=hy41-tp8-mxfp4-8192
    devices=0,1,2,3,5,6,7,8
    fmt=mxfp4
    options=(--fp4 --tp8)
    bench_chunk=8192
    mxfp4=1
    case "${1:-}" in
        up|build|setup|download|source|prepare|offline|gpu|check|serve|bench) ;;
        *) echo "Usage: bash sm89-hy4-flash/setup.sh WORK_DIR [BF16_DIR]" >&2; exit 2 ;;
    esac
fi
if [[ ${1:-} == --mxfp4 ]]; then
    shift
    tp=4
    recipe=hy41-tp4-mxfp4-8192
    devices=5,6,7,8
    fmt=mxfp4
    options=(--fp4)
    bench_chunk=8192
    mxfp4=1
    case "${1:-}" in
        up|build|setup|download|source|prepare|offline|gpu|check|audit|serve|bench|mixed|long) ;;
        *) echo "Usage: bash sm89-hy4-flash/setup.sh WORK_DIR [BF16_DIR]" >&2; exit 2 ;;
    esac
fi
if [[ ${1:-} == --k64-tp8 ]]; then
    shift
    tp=8
    recipe=hy41-tp8-k64-8192
    devices=0,1,2,3,5,6,7,8
    fmt=k64
    options=(--k64 --tp8)
    bench_chunk=8192
    mxfp4=0
    k64=1
    case "${1:-}" in
        up|build|setup|download|source|prepare|offline|gpu|check|audit|serve|bench|mixed|long) ;;
        *) echo "Usage: bash sm89-hy4-flash/setup.sh [--k64-tp8] WORK_DIR [BF16_DIR]" >&2; exit 2 ;;
    esac
fi
action=${1:-help}
case "$action" in
    up|build|setup|download|source|prepare|offline|gpu|check|audit|serve|bench|mixed|long) ;;
    *) echo "Usage: bash sm89-hy4-flash/hy41.sh {up|build|setup|download|source|prepare|offline|gpu|check|audit|serve|bench|mixed|long} WORK_DIR [BF16_DIR]" >&2; exit 2 ;;
esac
work=$(realpath -m -- "${2:?Specify a dedicated workspace outside the checkout}")
src=$(realpath -m -- "${3:-$work.bf16}")
root=$(dirname "$pack")
if [[ $# -gt 3 || "$work" =~ [[:space:]:] || "$work" == / || "$src" == / ||
      "$work/" == "$root/"* || "$src/" == "$root/"* || "$work/" == "$src/"* ||
      "$src/" == "$work/"* || "$root/" == "$work/"* || "$root/" == "$src/"* ]]; then
    echo "Use separate workspace, model and checkout directories" >&2
    exit 2
fi
case "$action" in
    up|build|setup) mkdir -p -m 700 -- "$work" ;;
esac
if [[ ! -d "$work" || ! -O "$work" || $(stat -c %a -- "$work") != 700 ]]; then
    echo "Use a private workspace owned by this user (0700)" >&2
    exit 1
fi
case "$action" in
    bench|mixed|long|check|audit) ;;
    *)
        exec 9>"$work/build.lock"
        flock -n 9 || { echo "Workspace in use" >&2; exit 1; } ;;
esac
if [[ ! -e "$work/tensor-parallel" ]]; then
    case "$action" in
        up|build|setup)
            [[ -z $(find "$work" -mindepth 1 -maxdepth 1 ! -name build.lock -print -quit) ]] ||
                { echo "Select an empty private workspace" >&2; exit 1; }
            echo "$recipe" > "$work/tensor-parallel" ;;
        *) echo "Run setup first" >&2; exit 1 ;;
    esac
fi
[[ $(cat "$work/tensor-parallel") == "$recipe" ]] ||
    { echo "Wrong recipe. Use a separate Hy4.1 workspace" >&2; exit 1; }
ulimit -Sn 65536
unset PYTHONHOME PYTHONOPTIMIZE PYTHONPATH IGNITION PYTORCH_CUDA_ALLOC_CONF PYTORCH_ALLOC_CONF
export WORK_DIR="$work" CUDA_DEVICE_ORDER=PCI_BUS_ID CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-$devices}"
export HY41_TP="$tp"
export HY41_MXFP4="$mxfp4"
export HY41_K64="$k64"
export CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}" PYTHONNOUSERSITE=1 PYTHONDONTWRITEBYTECODE=1
if [[ -n ${SM89_PYTHON:-} ]]; then
    py=$SM89_PYTHON
    [[ -x $py ]] || { echo "SM89_PYTHON is not executable: $py" >&2; exit 2; }
else
    py="$work/venv/bin/python"
fi
export PATH="$(dirname "$py"):$CUDA_HOME/bin:$PATH"
export LD_LIBRARY_PATH="$CUDA_HOME/lib64${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export LIBRARY_PATH="$CUDA_HOME/lib64${LIBRARY_PATH:+:$LIBRARY_PATH}"
cd "$work"
case "$action" in
    setup|up|build)
        CUDA_VISIBLE_DEVICES='' bash "$pack/scripts/setup_tp4.sh" "$recipe"
        "$py" "$kit/patch.py" apply ;;
    *) "$py" "$kit/patch.py" ;;
esac
export PYTHONPATH="$work/native:$work/src/ignition-python:$work/src/hyperflare-recipes:$work/src/flashinfer:$work/src/flashinfer/flashinfer/experimental/b12x/_compat:$pack/converters:$pack/scripts"
export TMPDIR="$work/tmp" HF_HUB_CACHE="$work/hub" CKPT="$work/$fmt/checkpoint"
export SM89_PREFILL_FP8_MOE=1 SM89_PREFILL_FP8_DENSE=1 SM89_PREFILL_FP8_DENSE_MODE=hybrid HY4_SHARDED_EMBEDDING=1
export CUDA_DEVICE_MAX_CONNECTIONS=32 OMP_NUM_THREADS="${OMP_NUM_THREADS:-10}"
export FLARE_HOST="${FLARE_HOST:-127.0.0.1}" FLARE_PORT="${FLARE_PORT:-8075}"
export NO_PROXY="127.0.0.1,localhost,${NO_PROXY:-}" no_proxy="127.0.0.1,localhost,${no_proxy:-}"
if [[ $mxfp4 == 1 ]]; then
    unset SM89_PREFILL_FP8_MOE HY41_DIRECT_K128
    export NCCL_P2P_LEVEL=SYS B12X_PCIE_DMA_HIER4X2=0 B12X_PCIE_DMA_FP8=i6_ring B12X_ONESHOT_HIER4X2_QUANT=0
    export B12X_W4A16_SMALL_M_HOST_BARRIER_RESET=0
    if [[ $tp == 2 ]]; then export B12X_PCIE_TP2_REMOTE_PUSH=1; fi
    export B12X_SM89_MOE_FC1_WARPS=8 B12X_SM89_MOE_ROUTE_GROUP_WIDE=1 B12X_SM89_W13C_FC2_BN256_MIN_M=6
    export HY4_TUNING_HEADROOM_MB=0
    export TORCHINDUCTOR_MAX_AUTOTUNE_GEMM_BACKENDS=ATEN TORCHINDUCTOR_MAX_AUTOTUNE_CONV_BACKENDS=ATEN
fi
if [[ $mxfp4 == 1 ]]; then
    case "$tp" in
        2)
            if [[ ${variant:-} == --tp2-short || ${variant:-} == --tp2-c ]]; then
                export HY41_GPUS=0,1 HY41_MAX_CONCURRENCY=8 HY41_PREFILL_CHUNK=2048 HY41_MTP_DRAFT_TOKENS=2
            else
                export HY41_GPUS=0,1 HY41_MAX_CONCURRENCY=4 HY41_PREFILL_CHUNK=4096 HY41_MTP_DRAFT_TOKENS=2
            fi ;;
        4) export HY41_GPUS=0,1,2,3 HY41_MAX_CONCURRENCY=8 HY41_PREFILL_CHUNK=8192 HY41_MTP_DRAFT_TOKENS=4 ;;
        8) export HY41_GPUS=0,1,2,3,4,5,6,7 HY41_MAX_CONCURRENCY=8 HY41_PREFILL_CHUNK=8192 HY41_MTP_DRAFT_TOKENS=4 ;;
    esac
    export HY41_SPEC_CAPACITY=48 HY4_MTP_DRAFT_TOKENS="${HY4_MTP_DRAFT_TOKENS:-$HY41_MTP_DRAFT_TOKENS}"
fi
if [[ $k64 == 1 ]]; then
    export SM89_PREFILL_FP8_MOE=1 SM89_PREFILL_FP8_DENSE=0
    unset SM89_PREFILL_FP8_DENSE_MODE
    export HY41_GPUS=0,1,2,3,4,5,6,7 HY41_MAX_CONCURRENCY=8 HY41_PREFILL_CHUNK=8192
    export HY41_MTP_DRAFT_TOKENS=4 HY41_SPEC_CAPACITY=48 HY4_MTP_DRAFT_TOKENS="${HY4_MTP_DRAFT_TOKENS:-2}"
    export HY4_EMBEDDING_STORAGE="${HY4_EMBEDDING_STORAGE:-disk}"
    export HY4_EMBEDDING_CACHE="${HY4_EMBEDDING_CACHE:-16G}"
    export HY4_EMBEDDING_WORKERS="${HY4_EMBEDDING_WORKERS:-4}"
fi
offline() (
    export CUDA_VISIBLE_DEVICES=''
    pkg-config --exists liburing
    "$py" -c 'import subprocess; from b12x.loader import _native; out=subprocess.check_output(["ldd",_native.load().__file__],text=True); assert "liburing.so" in out and "not found" not in out'
    "$py" "$kit/verify_input.py" "${options[@]}"
    if [[ "$tp" == 4 && "$fmt" == k128 ]]; then "$py" "$kit/check_loader.py"; fi
    if [[ "$fmt" == k64 ]]; then "$py" "$kit/check_loader.py" --k64; fi
    "$py" "$kit/check_dfly.py"
)
case "$action" in
    setup|up|build)
        CUDA_VISIBLE_DEVICES='' "$py" "$pack/scripts/tp4.py" setup '' "$tp"
        if [[ "$action" == setup ]]; then exit 0; fi
        if [[ ! -d "$work/cores/optimized" ]]; then
            if [[ ! -f "$work/$fmt/ready.json" ]]; then
                if [[ $# == 2 ]]; then "$py" -u "$kit/source.py" "$src" download; fi
                CUDA_VISIBLE_DEVICES='' "$py" -u "$kit/convert.py" "$src" "${options[@]}"
            fi
            offline
        fi
        exec "$py" -u "$kit/deploy.py" "$action" "${options[@]}" ;;
    download|source) exec "$py" -u "$kit/source.py" "$src" "$action" ;;
    prepare) export CUDA_VISIBLE_DEVICES=''; "$py" -u "$kit/convert.py" "$src" "${options[@]}"; exec "$py" "$kit/verify_input.py" "${options[@]}" ;;
    offline) offline ;;
    audit)
        export CUDA_VISIBLE_DEVICES=''
        "$py" "$kit/deploy.py" check
        exec "$py" "$kit/graph_audit.py" "$work/cores/optimized" ;;
    check|gpu|serve) exec "$py" -u "$kit/deploy.py" "$action" "${options[@]}" ;;
    bench) export TP4_BENCH_LONG=1; exec "$py" -u "$pack/scripts/bench_tp4.py" "$tp" "$bench_chunk" ;;
    mixed) exec "$py" -u "$kit/mixed.py" 48 ;;
    long) exec "$py" -u "$kit/long_context.py" ;;
esac
