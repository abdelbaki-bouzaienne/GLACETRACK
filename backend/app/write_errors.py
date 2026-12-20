"""Traduit les erreurs Postgres/RLS en HTTP 400/403 lisibles (évite Internal Server Error)."""

from __future__ import annotations

import asyncpg
from fastapi import HTTPException, status


def http_from_postgres(exc: BaseException, *, action: str = "Enregistrement") -> HTTPException:
    msg = str(exc)
    low = msg.lower()
    if isinstance(exc, asyncpg.UniqueViolationError) or "unique" in low:
        return HTTPException(400, f"{action} refusé : cette référence ou ce code existe déjà")
    if isinstance(exc, asyncpg.ForeignKeyViolationError) or "foreign key" in low:
        return HTTPException(
            400,
            f"{action} refusé : donnée liée invalide (ville, client, modèle ou périmètre)",
        )
    if isinstance(exc, asyncpg.CheckViolationError) or "check constraint" in low:
        return HTTPException(400, f"{action} refusé : valeur hors règles métier")
    if (
        isinstance(exc, asyncpg.InsufficientPrivilegeError)
        or "row-level security" in low
        or "42501" in low
    ):
        return HTTPException(
            status.HTTP_403_FORBIDDEN,
            f"{action} refusé : hors de votre périmètre réseau",
        )
    return HTTPException(400, f"{action} impossible : {exc}")
