"""Shared API-key discovery for the local benchmark and verification clients."""
from __future__ import annotations

import os
from pathlib import Path


def api_key() -> str:
    """Read FLARE_API_KEY, then FLARE_API_KEY_FILE, then WORK_DIR/api-key."""
    value = os.environ.get("FLARE_API_KEY")
    if value is not None:
        return value.strip()
    explicit = os.environ.get("FLARE_API_KEY_FILE")
    if explicit:
        path = Path(explicit)
        try:
            return path.read_text().strip()
        except OSError as error:
            raise SystemExit(f"cannot read API key file {path}: {error}") from error
    work = os.environ.get("WORK_DIR")
    if work:
        path = Path(work) / "api-key"
        if path.is_file():
            try:
                return path.read_text().strip()
            except OSError as error:
                raise SystemExit(f"cannot read API key file {path}: {error}") from error
    return ""


def auth_headers() -> dict[str, str]:
    """JSON headers plus a Bearer token when a serving key is configured."""
    headers = {"Content-Type": "application/json"}
    key = api_key()
    if key:
        headers["Authorization"] = f"Bearer {key}"
    return headers
