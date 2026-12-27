from pathlib import Path
import os, json, hashlib, subprocess, sys

root = Path(__file__).resolve().parent
repo = Path(os.environ["WORK_DIR"]) / "src/hyperflare-recipes"
sums = json.loads((root / "files.json").read_text())


def match(idx):
    return all(
        hashlib.sha256((repo / name).read_bytes()).hexdigest() == pair[min(idx, len(pair) - 1)]
        for name, pair in sums.items()
    )


def apply(name):
    for extra in [["--check"], []]:
        subprocess.run(["git", "apply", *extra, str(root / name)], cwd=repo, check=True)


if os.environ.get("HY41_K64") == "1":
    if os.environ.get("HY41_TP") != "8":
        raise SystemExit("Hy4.1 K64 direct FP8 requires HY41_TP=8")
    if not match(3):
        if "apply" not in sys.argv:
            raise SystemExit(
                "Unknown recipe revision. Use an empty dedicated work directory with the pinned checkout."
            )
        if match(0):
            apply("hy41-k128-sync.patch")
            apply("hy41-tp8.patch")
            apply("hy41-k64-tp8.patch")
        elif match(1):
            apply("hy41-tp8.patch")
            apply("hy41-k64-tp8.patch")
        elif match(2):
            apply("hy41-k64-tp8.patch")
        else:
            raise SystemExit(
                "Unknown recipe revision. Use an empty dedicated work directory with the pinned checkout."
            )
    assert match(3)
    print("Hy4.1 TP8 K64 patch verified (eight recipe modules)")
elif os.environ.get("HY41_TP") == "8":
    if not match(2):
        if "apply" not in sys.argv:
            raise SystemExit(
                "Unknown recipe revision. Use an empty dedicated work directory with the pinned checkout."
            )
        if match(0):
            apply("hy41-k128-sync.patch")
        elif not match(1):
            raise SystemExit(
                "Unknown recipe revision. Use an empty dedicated work directory with the pinned checkout."
            )
        apply("hy41-tp8.patch")
    assert match(2)
    print("Hy4.1 TP8 patch verified (four recipe modules)")
else:
    if not match(1):
        if "apply" not in sys.argv or not match(0):
            raise SystemExit(
                "Unknown recipe revision. Use an empty dedicated work directory with the pinned checkout."
            )
        apply("hy41-k128-sync.patch")
    assert match(1)
    print("Hy4.1 patch verified (four recipe modules)")
