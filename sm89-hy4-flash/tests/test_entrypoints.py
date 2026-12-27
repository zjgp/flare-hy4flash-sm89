"""Check the unified TP4/TP8 entrypoints and shared client API-key discovery."""
import os
import shutil
import subprocess
from pathlib import Path

KIT = Path(__file__).resolve().parents[1]
ENTRYPOINTS = ("setup-tp4.sh", "server-tp4.sh", "setup-tp8.sh", "server-tp8.sh")


def test_entrypoints_exist_executable_and_parse():
    for name in ENTRYPOINTS:
        path = KIT / name
        assert path.is_file()
        assert os.access(path, os.X_OK)
        subprocess.run(["bash", "-n", str(path)], check=True)


def _stub_pack(tmp_path):
    pack = tmp_path / "kit"
    (pack / "scripts").mkdir(parents=True)
    for name in ("setup.sh", "serverun.sh", *ENTRYPOINTS):
        shutil.copy2(KIT / name, pack / name)
    shutil.copy2(KIT / "scripts/hy41-env.sh", pack / "scripts/hy41-env.sh")
    (pack / "hy41.sh").write_text('#!/usr/bin/env bash\nprintf "%s\\n" "$*"\n')
    return pack


def test_setup_entrypoints_select_their_recipe(tmp_path):
    pack = _stub_pack(tmp_path)
    cases = (
        ("setup-tp4.sh", "hy41-tp4-mxfp4-8192", "--mxfp4"),
        ("setup-tp8.sh", "hy41-tp8-k64-8192", "--k64-tp8"),
    )
    for script, marker, mode in cases:
        work = tmp_path / f"work-{script}"
        work.mkdir(mode=0o700)
        (work / "tensor-parallel").write_text(marker)
        result = subprocess.run(
            ["bash", str(pack / script), str(work)],
            capture_output=True, text=True, check=True, timeout=15,
        )
        assert f"{mode} build {work}" in result.stdout.splitlines()
        assert f"{mode} check {work}" in result.stdout.splitlines()


def test_server_entrypoints_select_their_recipe(tmp_path):
    pack = _stub_pack(tmp_path)
    cases = (
        ("server-tp4.sh", "hy41-tp4-mxfp4-8192", "--mxfp4"),
        ("server-tp8.sh", "hy41-tp8-k64-8192", "--k64-tp8"),
    )
    for script, marker, mode in cases:
        work = tmp_path / f"work-{script}"
        work.mkdir(mode=0o700)
        (work / "tensor-parallel").write_text(marker)
        result = subprocess.run(
            ["bash", str(pack / script), str(work)],
            capture_output=True, text=True, check=True, timeout=15,
        )
        assert result.stdout.strip() == f"{mode} serve {work}"


def test_entrypoints_require_workspace_argument(tmp_path):
    pack = _stub_pack(tmp_path)
    for name in ENTRYPOINTS:
        result = subprocess.run(
            ["bash", str(pack / name)], capture_output=True, text=True, timeout=15
        )
        assert result.returncode == 2
        assert "Usage:" in result.stderr


def test_setup_entrypoints_reject_foreign_recipe(tmp_path):
    cases = (
        ("setup-tp4.sh", "hy41-tp8-k64-8192"),
        ("setup-tp8.sh", "hy41-tp4-mxfp4-8192"),
    )
    for script, marker in cases:
        work = tmp_path / f"foreign-{script}"
        work.mkdir(mode=0o700)
        (work / "tensor-parallel").write_text(marker)
        (work / "raw-core.txt").write_text("keep")
        result = subprocess.run(
            ["bash", str(KIT / script), str(work)],
            capture_output=True, text=True, timeout=15,
        )
        assert result.returncode != 0
        assert "use a fresh private directory" in result.stderr
        assert not (work / "venv").exists()


def test_client_api_key_discovery(tmp_path, monkeypatch):
    monkeypatch.syspath_prepend(str(KIT / "scripts"))
    import hy41_client

    for name in ("FLARE_API_KEY", "FLARE_API_KEY_FILE", "WORK_DIR"):
        monkeypatch.delenv(name, raising=False)
    assert hy41_client.auth_headers() == {"Content-Type": "application/json"}

    work = tmp_path / "workspace"
    work.mkdir()
    (work / "api-key").write_text("workspace-key\n")
    monkeypatch.setenv("WORK_DIR", str(work))
    assert hy41_client.auth_headers()["Authorization"] == "Bearer workspace-key"

    key_file = tmp_path / "explicit-key"
    key_file.write_text("explicit-key\n")
    monkeypatch.setenv("FLARE_API_KEY_FILE", str(key_file))
    assert hy41_client.auth_headers()["Authorization"] == "Bearer explicit-key"

    monkeypatch.setenv("FLARE_API_KEY", "environment-key\n")
    assert hy41_client.auth_headers()["Authorization"] == "Bearer environment-key"


def test_bench_client_uses_workspace_key(tmp_path, monkeypatch):
    monkeypatch.syspath_prepend(str(KIT / "scripts"))
    import bench_tp4

    (tmp_path / "api-key").write_text("bench-key\n")
    monkeypatch.setenv("WORK_DIR", str(tmp_path))
    for name in ("FLARE_API_KEY", "FLARE_API_KEY_FILE"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setattr(bench_tp4.urllib.request, "build_opener", lambda *a, **kw: _Opener())
    bench_tp4.open_local("/v1/models")
    assert _Opener.last_request.get_header("Authorization") == "Bearer bench-key"


class _Response:
    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class _Opener:
    last_request = None

    def open(self, request, timeout=None):
        type(self).last_request = request
        return _Response()
