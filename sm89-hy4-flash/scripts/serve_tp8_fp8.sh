#!/usr/bin/env bash
# Serve a raw signed TP8 MXFP4 SM89 core on eight GPUs. The TP4 entry uses
# serve_tp4_fp8.sh; this script exists for the optional --tp8 setup/serverun mode.
set -euo pipefail

CORE="${1:?Usage: serve_tp8_fp8.sh CORE [--check] [extra flare args...]}"
shift

WORK_DIR="${WORK_DIR:?Set WORK_DIR to your Hy4.1 workspace}"
PREFIX_MEM="${PREFIX_CACHE_MEMORY:-${HOST_PREFIX_CACHE_LIMIT:-64G}}"
KV_LIMIT="${HY4_KV_CACHE_LIMIT:-524288}"
FLARE_BIN="${FLARE_BIN:-$WORK_DIR/bin/flare}"
CONFIG="${CONFIG:-$WORK_DIR/ignition.toml}"
PUBLISHER="${PUBLISHER:-$WORK_DIR/development-publisher.json}"
TRUST_STORE="${TRUST_STORE:-$WORK_DIR/trust.toml}"
GPUS="${FLARE_GPUS:-0,1,2,3,4,5,6,7}"
STORAGE="${HY4_EMBEDDING_STORAGE:-ram}"

check=false
if [[ ${1:-} == --check ]]; then
  check=true
  shift
fi

export CUDA_DEVICE_ORDER=PCI_BUS_ID
export CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-0,1,2,3,5,6,7,8}"
export CUDA_DEVICE_MAX_CONNECTIONS=32
export NCCL_P2P_LEVEL="${NCCL_P2P_LEVEL:-SYS}"
export B12X_PCIE_DMA_HIER4X2=0
export B12X_PCIE_DMA_FP8=i6_ring
export B12X_ONESHOT_HIER4X2_QUANT=0
export HF_HUB_OFFLINE=1

if [[ $check == true ]]; then
  [[ -x $FLARE_BIN && -s $CORE && -r $CONFIG && -r $PUBLISHER ]] || {
    echo "Check the engine, core, configuration and publisher paths" >&2
    exit 1
  }
fi

FINGERPRINT="$(python3 - "$PUBLISHER" << 'PY'
import base64, hashlib, json, sys
profile = json.load(open(sys.argv[1]))
entry = profile[0] if isinstance(profile, list) else profile
key = entry["public_key"]
raw = bytes(key) if isinstance(key, list) else base64.b64decode(key)
print(hashlib.sha256(raw).hexdigest())
PY
)"

if [[ $check == true ]]; then
  printf 'TP8 profile, engine %s, core %s, prefix_cache_memory %s, kv_cache_limit %s, embedding_storage %s\n' \
    "$FLARE_BIN" "$CORE" "$PREFIX_MEM" "$KV_LIMIT" "$STORAGE"
  exec "$FLARE_BIN" --version
fi

ulimit -Sn 65536

embedding_args=(--embedding-table-storage "$STORAGE")
if [[ $STORAGE == disk ]]; then
  embedding_args+=(
    --embedding-table-cache-size "${HY4_EMBEDDING_CACHE:-16G}"
    --embedding-table-workers "${HY4_EMBEDDING_WORKERS:-4}"
  )
  if [[ ${HY4_EMBEDDING_PREFETCH:-1} == 0 ]]; then
    embedding_args+=(--no-embedding-table-prefetch)
  fi
fi

api_key_args=()
API_KEY_FILE="${FLARE_API_KEY_FILE:-$WORK_DIR/api-key}"
if [[ -e $API_KEY_FILE ]]; then
  [[ -r $API_KEY_FILE ]] || {
    echo "API key file is not readable: $API_KEY_FILE" >&2
    exit 1
  }
  api_key_args=(--api-key-file "$(realpath -e -- "$API_KEY_FILE")")
  echo "API key authentication enabled from $API_KEY_FILE" >&2
elif [[ -n ${FLARE_API_KEY_FILE:-} ]]; then
  echo "API key file not found: $API_KEY_FILE" >&2
  exit 1
fi

exec "$FLARE_BIN" run "$CORE" \
  --config "$CONFIG" \
  "${api_key_args[@]}" \
  --publisher-keys "$PUBLISHER" \
  --trust-store "$TRUST_STORE" \
  --dangerously-accept-publisher local-development \
  --dangerously-approve-key "$FINGERPRINT" \
  --gpus "$GPUS" \
  --bypass-performance-check \
  "${embedding_args[@]}" \
  --kv-cache-limit "$KV_LIMIT" \
  --scheduler-policy "${HY4_SCHEDULER:-balanced}" \
  --prefix-cache-memory "$PREFIX_MEM" \
  --mtp-draft-tokens "${HY4_MTP_DRAFT_TOKENS:-2}" \
  --no-mtp-adaptive-verification \
  --host "${FLARE_HOST:-0.0.0.0}" \
  --port "${FLARE_PORT:-8075}" \
  "$@"
