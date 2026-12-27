#!/usr/bin/env bash
set -euo pipefail
export HF_HUB_OFFLINE=1
exec python -u -m hyperflare_recipes.cli export "${CKPT:?}" \
    --config "${CFG:?}" \
    --repo-id local/hy41-flash-sm89-mxfp4 \
    --gpus "${HY41_GPUS:-0,1}" \
    --max-concurrency "${HY41_MAX_CONCURRENCY:-4}" \
    --prefill-chunk-size "${HY41_PREFILL_CHUNK:-4096}" \
    --image-concurrency "${HY41_IMAGE_CONCURRENCY:-1}" \
    --autotune-effort "${AUTOTUNE_EFFORT:-default}" \
    --online-mxfp8 --online-mxfp8-scope all \
    --mtp-only --mtp-draft-tokens "${HY41_MTP_DRAFT_TOKENS:-2}" \
    --speculative-token-capacity "${HY41_SPEC_CAPACITY:-48}" \
    --no-mtp-adaptive-verification \
    --compile-workers "${COMPILE_WORKERS:-4}" \
    --expert-scale-compression csf
