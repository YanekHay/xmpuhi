"""Credentials and settings from the environment or the repo's .env (git-ignored)."""
from __future__ import annotations

import os
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def load_env(path: Path = REPO / ".env") -> None:
    """Fill os.environ from .env. Real environment variables win."""
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        key, val = key.strip(), val.strip()
        if len(val) >= 2 and val[0] == val[-1] and val[0] in "'\"":
            val = val[1:-1]
        os.environ.setdefault(key, val)


def host() -> str:
    return os.environ.get("XMPUHI_HOST", "localhost")


def account(name: str) -> tuple[str, str]:
    """(jid, password) of a local test account, e.g. account('thermo')."""
    load_env()
    pw = os.environ.get(f"XMPUHI_{name.upper()}_PASSWORD")
    if not pw:
        raise SystemExit(f"XMPUHI_{name.upper()}_PASSWORD is not set (.env or environment)")
    return f"{name}@{host()}", pw


def allow_list() -> set[str]:
    """Bare JIDs a provider serves without a mutual subscription (SPEC 10.1).
    XMPUHI_ALLOW=comma,separated; default: alice@<host>."""
    load_env()
    raw = os.environ.get("XMPUHI_ALLOW", f"alice@{host()}")
    return {j.strip().lower() for j in raw.split(",") if j.strip()}
