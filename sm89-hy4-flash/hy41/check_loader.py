"""Run actual TP4 K128 or TP8 K64 slice logic on CPU. Replace CUDA allocation and b12x preparation, not the slice math."""

import contextlib
import os, sys
from pathlib import Path
from types import SimpleNamespace as NS
from unittest.mock import patch
import torch
from safetensors import safe_open
import hyperflare_recipes.components.weights as loader
from hyperflare_recipes.components import sm89_fp8_moe as fast
from b12x.moe import fused_moe as moe

torch.set_num_threads(5)
K64 = "--k64" in sys.argv[1:]
TP = 8 if K64 else 4
WIDTH = 192 if K64 else 384
FACTOR = 64 if K64 else 128
p = Path(os.environ["CKPT"]) / "model-experts-L36.safetensors"
from b12x._lib.intrinsics.reference import validate_e8m0_scale_grid

# Scales are interpreted as raw bytes during b12x planning on SM89.
# Prove absmax(BF16) / 448 can't contain a sentinel from its UE8M0 validator.
scale_table = (torch.arange(0x7F80).short().view(torch.bfloat16).float() / 448.0).clamp_min(1e-12)
assert torch.isfinite(scale_table).all() and not (scale_table.view(torch.uint8) == 255).any()


def prep(**kw):
    w = kw["weights"]
    for v, s in ((w.w13, w.w13_block_scales), (w.w2, w.w2_block_scales)):
        assert (
            validate_e8m0_scale_grid(
                s, name="raw bytes", num_experts=v.shape[0], rows=v.shape[1], k=v.shape[2]
            ).data_ptr()
            == s.data_ptr()
        )
        assert (s.view(torch.float32) > 0).all() and torch.isfinite(s.view(torch.float32)).all()
    return NS(
        _impl=NS(w1_fp4=w.w13, w2_fp4=w.w2, w1_blockscale=w.w13_block_scales, w2_blockscale=w.w2_block_scales)
    )


def empty(shape, *, dtype, device):
    return torch.empty(shape, dtype=dtype)


def transfer(dest, src):
    assert dest.dtype == src.dtype and src.dtype in (torch.float8_e4m3fn, torch.float32)
    assert dest.shape == src.shape and dest.is_contiguous()
    dest.copy_(src)


def run():
    with safe_open(p, framework="pt", device="cpu") as f:
        obj = NS(
            device=torch.device("cuda:0"),
            _require_open=lambda: None,
            _session=NS(flush=lambda: None),
            _sources={k: f.get_tensor(k) for k in f.keys()},
            _copy=transfer,
        )
        prefixes = [f"model.layers.36.mlp.experts._e{i}" for i in range(512)]

        def get(a, b):
            return loader.DirectWeightLoader.load_mxfp8_experts(
                obj, prefixes, hidden_size=1536, intermediate_size=1536, intermediate_range=(a, b)
            )._impl

        for rank in range(TP):
            a = rank * WIDTH
            b = a + WIDTH
            w = get(a, b)
            for i, pr in enumerate(prefixes):
                for label, values, sc in [
                    ("up", w.w1_fp4[i, :WIDTH], w.w1_blockscale[i, :WIDTH]),
                    ("gate", w.w1_fp4[i, WIDTH:], w.w1_blockscale[i, WIDTH:]),
                    ("down", w.w2_fp4[i], w.w2_blockscale[i]),
                ]:
                    key = f"{pr}.{label}_proj.weight"
                    for t, suffix, factor in [(values, "", 1), (sc.view(torch.float32), "_scale", FACTOR)]:
                        ref = obj._sources[key + suffix]
                        ref = ref[:, a // factor : b // factor] if label == "down" else ref[a:b]
                        assert torch.equal(t.view(torch.uint8), ref.view(torch.uint8)), (rank, key, suffix)
            print("rank", rank, "checked all 512 experts, values & scales")
            del w
        for flag in ["SM89_PREFILL_FP8_MOE"]:
            with patch.dict(os.environ, {flag: "0"}):
                try:
                    get(0, WIDTH)
                except ValueError as e:
                    print("rejected", flag, "off:", e)
                else:
                    raise AssertionError(flag)
        key = prefixes[0] + ".up_proj.weight_scale"
        obj._sources[key] = obj._sources[key].view(torch.uint8)
        try:
            get(0, WIDTH)
        except ValueError as e:
            print("rejected wrong scales:", e)
        else:
            raise AssertionError(key)


with contextlib.ExitStack() as stack:
    stack.enter_context(patch.object(torch.cuda, "get_device_capability", return_value=(8, 9)))
    stack.enter_context(patch.object(loader, "persistent_empty", empty))
    stack.enter_context(patch.object(loader, "persistent_copy", lambda x: x))
    stack.enter_context(patch.object(torch, "ones", lambda n, **kw: torch.full((n,), 1.0)))
    stack.enter_context(
        patch.object(fast, "repack_mxfp8_experts_to_k128_inplace", side_effect=AssertionError("unexpected requantization"))
    )
    if not K64:
        stack.enter_context(patch.object(moe, "plan_weights", return_value=None))
        stack.enter_context(patch.object(moe, "prepare_weights", prep))
    run()
