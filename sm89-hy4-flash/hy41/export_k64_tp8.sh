#!/usr/bin/env bash
# Export the K64 FP8 routed-expert / BF16 rest / BF16 Engram TP8 core.
set -euo pipefail

WORK_DIR="${WORK_DIR:?Set WORK_DIR to your private workspace}"
CKPT="${CKPT:?Set CKPT to your converted Hy4.1 K64 directory}"
CFG="${CFG:-$WORK_DIR/ignition.toml}"
IGNITION="${IGNITION:-}"

export CUDA_HOME="${CUDA_HOME:-/usr/local/cuda}"
export CUDA_DEVICE_ORDER=PCI_BUS_ID
export CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-0,1,2,3,4,5,6,7}"
export CUDA_DEVICE_MAX_CONNECTIONS=32
export NCCL_P2P_LEVEL="${NCCL_P2P_LEVEL:-SYS}"
export HF_HUB_OFFLINE=1

export B12X_PCIE_DMA_HIER4X2=0
export B12X_PCIE_DMA_FP8=i6_ring
export B12X_ONESHOT_HIER4X2_QUANT=0
export B12X_W4A16_SMALL_M_HOST_BARRIER_RESET=0

export HY4_SHARDED_EMBEDDING="${HY4_SHARDED_EMBEDDING:-1}"
export HY4_TUNING_HEADROOM_MB="${HY4_TUNING_HEADROOM_MB:-0}"
export TORCHINDUCTOR_MAX_AUTOTUNE_GEMM_BACKENDS=ATEN
export TORCHINDUCTOR_MAX_AUTOTUNE_CONV_BACKENDS=ATEN

# K64 experts use the direct SM89 FP8 kernels; dense/attention stay BF16.
export SM89_PREFILL_FP8_MOE=1
export SM89_PREFILL_FP8_DENSE=0
unset SM89_PREFILL_FP8_DENSE_MODE || true

# NOTE: Never set PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True during ignition export!
unset PYTORCH_CUDA_ALLOC_CONF || true

if [[ -d "$WORK_DIR/exporter-overlay/ignition" ]]; then
  export PYTHONPATH="$WORK_DIR/exporter-overlay${PYTHONPATH:+:$PYTHONPATH}"
fi

if [[ -n "$IGNITION" ]]; then runner=("$IGNITION"); else runner=(python -m hyperflare_recipes.cli); fi
exec "${runner[@]}" export "$CKPT" \
  --config "$CFG" \
  --repo-id local/hy41-flash-sm89-tp8-k64 \
  --gpus "${HY41_GPUS:-0,1,2,3,4,5,6,7}" \
  --max-concurrency "${HY41_MAX_CONCURRENCY:-8}" \
  --prefill-chunk-size "${HY41_PREFILL_CHUNK:-8192}" \
  --image-concurrency "${HY41_IMAGE_CONCURRENCY:-1}" \
  --autotune-effort "${AUTOTUNE_EFFORT:-default}" \
  --mtp-only \
  --mtp-draft-tokens "${HY41_MTP_DRAFT_TOKENS:-4}" \
  --speculative-token-capacity "${HY41_SPEC_CAPACITY:-48}" \
  --compile-workers "${COMPILE_WORKERS:-8}" \
  "$@"
