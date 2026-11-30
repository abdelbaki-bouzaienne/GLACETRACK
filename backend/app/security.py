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

# Pilotage société (écriture maître)
PROFILS_ADMIN = {"ADMIN_SOCIETE"}
PROFILS_PILOTAGE = {"ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"}
PROFILS_GROS = {"RESPONSABLE_REVENDEUR_GROS"}
PROFILS_DETAILLE = {"RESPONSABLE_REVENDEUR_DETAILLE"}
PROFILS_TECH = {"TECHNICIEN"}
PROFILS_AUDIT = {"AUDITEUR"}
# Pool SQL app_societe (tout sauf gros)
PROFILS_POOL_SOCIETE = PROFILS_PILOTAGE | PROFILS_TECH | PROFILS_AUDIT | PROFILS_DETAILLE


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
    revendeur_detaille_id: UUID | None = None,
) -> str:
    settings = get_settings()
    now = datetime.now(timezone.utc)
    payload: dict[str, Any] = {
        "sub": str(user_id),
        "identifiant": identifiant,
        "profil": profil,
        "revendeur_gros_id": str(revendeur_gros_id) if revendeur_gros_id else None,
        "revendeur_detaille_id": str(revendeur_detaille_id) if revendeur_detaille_id else None,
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
    """Pool société (compat) — préférer is_profil_pilotage pour les droits d'écriture."""
    return profil in PROFILS_POOL_SOCIETE


def is_profil_pilotage(profil: str) -> bool:
    return profil in PROFILS_PILOTAGE


def is_profil_admin(profil: str) -> bool:
    return profil in PROFILS_ADMIN


def is_profil_gros(profil: str) -> bool:
    return profil in PROFILS_GROS


def is_profil_detaille(profil: str) -> bool:
    return profil in PROFILS_DETAILLE


def is_profil_technicien(profil: str) -> bool:
    return profil in PROFILS_TECH


def is_profil_auditeur(profil: str) -> bool:
    return profil in PROFILS_AUDIT
