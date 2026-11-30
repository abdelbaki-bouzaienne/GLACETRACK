"""Stockage fichiers local (pilote) — empreinte SHA-256, chemins UUID."""

from __future__ import annotations

import hashlib
import os
from pathlib import Path
from uuid import uuid4

from ..config import get_settings


def upload_root() -> Path:
    root = Path(get_settings().upload_dir)
    if not root.is_absolute():
        # Relatif au package backend/ (cwd souvent backend/)
        root = Path.cwd() / root
    root.mkdir(parents=True, exist_ok=True)
    return root


def save_bytes(data: bytes, original_name: str, content_type: str) -> tuple[str, str, int]:
    """Retourne (chemin_relatif, sha256_hex, taille)."""
    digest = hashlib.sha256(data).hexdigest()
    ext = Path(original_name).suffix[:20] or _ext_from_mime(content_type)
    rel = f"{digest[:2]}/{uuid4().hex}{ext}"
    dest = upload_root() / rel
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)
    return rel, digest, len(data)


def resolve_path(chemin_stockage: str) -> Path:
    """Résout un chemin relatif ou absolu sous upload_root."""
    p = Path(chemin_stockage)
    if p.is_absolute():
        return p
    return upload_root() / chemin_stockage


def _ext_from_mime(mime: str) -> str:
    mapping = {
        "image/jpeg": ".jpg",
        "image/png": ".png",
        "image/webp": ".webp",
        "application/pdf": ".pdf",
        "image/gif": ".gif",
    }
    return mapping.get(mime, "")


def abs_path_for_db(rel: str) -> str:
    """Chemin stocké en base : relatif au root uploads (portable)."""
    return rel.replace("\\", "/")
