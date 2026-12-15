"""Credentials and settings from the environment or the repo's .env (git-ignored)."""
from __future__ import annotations

import os
from pathlib import Path

def _find_repo() -> Path:
    """The checkout (where .env, client/ and tests/ are)."""
    here = Path(__file__).resolve().parents[2]
    if (here / "pyproject.toml").is_file():
        return here                     # imported from the checkout: editable install, PYTHONPATH, cwd
    # installed as a copy (`pip install .` instead of `pip install -e .`):
    # use the checkout we are run from
    cwd = Path.cwd().resolve()
    for d in (cwd, *cwd.parents):
        if (d / "bots" / "common" / "config.py").is_file():
            return d
    return here


REPO = _find_repo()


def load_env(path: Path = REPO / ".env") -> None:
    """Fill os.environ from .env. Real environment variables win."""
    if not path.is_file():
        return
    # utf-8-sig: a .env saved by a Windows editor may start with a BOM
    for line in path.read_text(encoding="utf-8-sig").splitlines():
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
        raise SystemExit(f"XMPUHI_{name.upper()}_PASSWORD is not set (looked in {REPO / '.env'} "
                         "and the environment). Run: bash scripts/setup.sh")
    return f"{name}@{host()}", pw


def allow_list() -> set[str]:
    """Bare JIDs a provider serves without a mutual subscription (SPEC 10.1).
    XMPUHI_ALLOW=comma,separated; default: alice@<host>."""
    load_env()
    raw = os.environ.get("XMPUHI_ALLOW", f"alice@{host()}")
    return {j.strip().lower() for j in raw.split(",") if j.strip()}
