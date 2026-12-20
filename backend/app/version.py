"""Version produit : fichier VERSION à la racine du dépôt."""
from __future__ import annotations

from pathlib import Path

_FALLBACK = "0.0.0"


def read_app_version() -> str:
    here = Path(__file__).resolve()
    candidates = (
        here.parents[1] / "VERSION",  # backend/VERSION (contexte Docker ./backend)
        here.parents[2] / "VERSION",  # VERSION à la racine du dépôt
        Path("/app/VERSION"),
        here.parent / "VERSION",
    )
    for path in candidates:
        try:
            value = path.read_text(encoding="utf-8").strip()
        except OSError:
            continue
        if value:
            return value.splitlines()[0].strip()
    return _FALLBACK
