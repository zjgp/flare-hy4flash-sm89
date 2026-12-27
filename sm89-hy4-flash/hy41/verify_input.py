import os, json, sys
from pathlib import Path
from safetensors import safe_open


def check_ready(ckpt, fp4=False, k64=False):
    if fp4 and k64:
        raise ValueError("Choose either MXFP4 or K64 experts")
    ckpt = Path(ckpt).resolve()
    if not __debug__:
        raise RuntimeError("Input checks require Python assertions")
    assert os.getenv("SM89_PREFILL_FP8_MOE") == (None if fp4 else "1")
    ready = json.loads((ckpt.parent / "ready.json").read_text())
    assert Path(ready["checkpoint"]) == ckpt and ready["source"] == "8e12b6e426a4f7218dedde0b1669415dffda4445"
    idx = json.loads((ckpt / "model.safetensors.index.json").read_text())
    wm = idx["weight_map"]
    mode = "fp4_e8m0_k32" if fp4 else ("sm89_fp8_e4m3_k64_f32" if k64 else "sm89_fp8_e4m3_k128_f32")
    assert len(wm) == (2136 if fp4 else (127838 if k64 else 127842))
    assert ready["mode"] == mode
    if fp4:
        from fp4.experts import signature
        from convert import validate

        assert any("logit_correction" in k for k in wm)
        for layer in range(1, 42):
            validate(
                ckpt / f"model-experts-L{layer:02}.safetensors",
                signature(layer),
                {"format": "pt", "expert_format": ready["mode"], "source": ready["source"]},
            )
            scores = json.loads((ckpt.parent / f"L{layer:02}.json").read_text())
            assert set(scores) == {f"{n}.{i}" for n in ("gate", "up", "down") for i in (0, 256, 511)}
            assert all(0.98 < v <= 1.00001 for v in scores.values())
    names = set(wm.values())
    assert len(names) == 91 and all(Path(n).name == n for n in names)
    assert ready["bytes"] == sum((ckpt / n).stat().st_size for n in names) == idx["metadata"]["total_size"]
    seen = set()
    for n in names:
        with safe_open(ckpt / n, framework="pt", device="cpu") as f:
            keys = f.keys()
            assert all(wm[k] == n for k in keys)
            if not fp4 and n.startswith("model-experts"):
                assert len(keys) == 3072 and f.metadata()["expert_format"] == mode
                for k in keys:
                    x = f.get_slice(k)
                    d, sh = ("F32", [1536, 24 if k64 else 12]) if k.endswith("_scale") else ("F8_E4M3", [1536, 1536])
                    assert x.get_dtype() == d and x.get_shape() == sh
            if not fp4 and n.startswith("model-engram"):
                prefix = "model.layers."
                key = keys[0]
                layer = int(key[len(prefix):].split(".", 1)[0])
                base = f"model.layers.{layer}.engram_layer.multi_head_embedding."
                if k64:
                    assert set(keys) == {base + "weight"}, keys
                    x = f.get_slice(base + "weight")
                    assert x.get_dtype() == "BF16" and x.get_shape()[1] == 96
                else:
                    assert set(keys) == {base + "weight", base + "scale"}, keys
                    assert f.get_slice(base + "weight").get_dtype() == "F8_E4M3"
                    assert f.get_slice(base + "scale").get_dtype() == "F8_E8M0"
            seen.update(keys)
    assert seen == set(wm)
    from hyperflare_recipes.recipes.hy4_flash.config import ModelConfig

    config = ModelConfig.load(ckpt)
    assert config.layers == 42
    print(f"Checked {ready['mode']}, 41 MoE layers, {len(wm)} tensors, 91 shards", flush=True)


if __name__ == "__main__":
    check_ready(Path(os.environ["CKPT"]), "--fp4" in sys.argv[1:], "--k64" in sys.argv[1:])
