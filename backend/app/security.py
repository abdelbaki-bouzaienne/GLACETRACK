"""Authentification JWT et hachage PBKDF2-SHA256 (compatible seed SQL)."""
from __future__ import annotations

import hashlib
import hmac
import os
from datetime import datetime, timedelta, timezone
from typing import Any
from uuid import UUID

from jose import JWTError, jwt

from .config import get_settings

PROFILS_SOCIETE = {"ADMIN_SOCIETE", "RESPONSABLE_SOCIETE", "AUDITEUR", "TECHNICIEN"}
PROFILS_GROS = {"RESPONSABLE_REVENDEUR_GROS"}


def hash_password(password: str, iterations: int = 600_000) -> str:
    salt = os.urandom(16).hex()
    dk = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), iterations).hex()
    return f"pbkdf2_sha256${iterations}${salt}${dk}"


def verify_password(password: str, stored: str) -> bool:
    try:
        algo, it_s, salt, digest = stored.split("$", 3)
    except ValueError:
        return False
    if algo != "pbkdf2_sha256":
        return False
    iterations = int(it_s)
    candidate = hashlib.pbkdf2_hmac(
        "sha256", password.encode(), bytes.fromhex(salt), iterations
    ).hex()
    return hmac.compare_digest(candidate, digest)


def create_access_token(
    *,
    user_id: UUID,
    identifiant: str,
    profil: str,
    revendeur_gros_id: UUID | None,
) -> str:
    settings = get_settings()
    now = datetime.now(timezone.utc)
    payload: dict[str, Any] = {
        "sub": str(user_id),
        "identifiant": identifiant,
        "profil": profil,
        "revendeur_gros_id": str(revendeur_gros_id) if revendeur_gros_id else None,
        "iat": now,
        "exp": now + timedelta(minutes=settings.jwt_expire_minutes),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_access_token(token: str) -> dict[str, Any]:
    settings = get_settings()
    try:
        return jwt.decode(token, settings.jwt_secret, algorithms=[settings.jwt_algorithm])
    except JWTError as exc:
        raise ValueError("Jeton invalide ou expiré") from exc


def is_profil_societe(profil: str) -> bool:
    return profil in PROFILS_SOCIETE


def is_profil_gros(profil: str) -> bool:
    return profil in PROFILS_GROS
