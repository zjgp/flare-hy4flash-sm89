#!/usr/bin/env bash
set -euo pipefail
export HF_HUB_OFFLINE=1
case ${1:-four} in
    four) slots=4; chunk=4096 ;;
    short8) slots=8; chunk=2048 ;;
    *) echo "Unknown Hy4.1 TP2 profile" >&2; exit 2 ;;
esac
slots=${HY41_MAX_CONCURRENCY:-$slots}
chunk=${HY41_PREFILL_CHUNK:-$chunk}
exec python -u -m hyperflare_recipes.cli export "${CKPT:?}" \
    --config "${CFG:?}" \
    --repo-id local/hy41-flash-sm89-mxfp4 \
    --gpus "${HY41_GPUS:-0,1}" \
    --max-concurrency "$slots" \
    --prefill-chunk-size "$chunk" \
    --image-concurrency "${HY41_IMAGE_CONCURRENCY:-1}" \
    --autotune-effort "${AUTOTUNE_EFFORT:-default}" \
    --online-mxfp8 --online-mxfp8-scope all \
    --mtp-only --mtp-draft-tokens "${HY41_MTP_DRAFT_TOKENS:-2}" \
    --speculative-token-capacity "${HY41_SPEC_CAPACITY:-48}" \
    --no-mtp-adaptive-verification \
    --compile-workers "${COMPILE_WORKERS:-4}" \
    --expert-scale-compression csf
