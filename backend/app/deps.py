from __future__ import annotations

from dataclasses import dataclass
from typing import Annotated
from uuid import UUID

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .db import pool_for_profil
from .security import (
    decode_access_token,
    is_profil_admin,
    is_profil_auditeur,
    is_profil_detaille,
    is_profil_gros,
    is_profil_pilotage,
    is_profil_technicien,
)

bearer = HTTPBearer(auto_error=True)


@dataclass
class CurrentUser:
    id: UUID
    identifiant: str
    profil: str
    revendeur_gros_id: UUID | None
    revendeur_detaille_id: UUID | None = None

    @property
    def est_pilotage(self) -> bool:
        return is_profil_pilotage(self.profil)

    @property
    def est_admin(self) -> bool:
        return is_profil_admin(self.profil)

    @property
    def est_societe(self) -> bool:
        """Compat : vrai pour le pool société ; droits écriture → est_pilotage."""
        return not is_profil_gros(self.profil)

    @property
    def est_gros(self) -> bool:
        return is_profil_gros(self.profil)

    @property
    def est_detaille(self) -> bool:
        return is_profil_detaille(self.profil)

    @property
    def est_technicien(self) -> bool:
        return is_profil_technicien(self.profil)

    @property
    def est_auditeur(self) -> bool:
        return is_profil_auditeur(self.profil)


async def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials, Depends(bearer)],
) -> CurrentUser:
    try:
        payload = decode_access_token(credentials.credentials)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail=str(exc)) from exc

    gros_raw = payload.get("revendeur_gros_id")
    det_raw = payload.get("revendeur_detaille_id")
    return CurrentUser(
        id=UUID(payload["sub"]),
        identifiant=payload["identifiant"],
        profil=payload["profil"],
        revendeur_gros_id=UUID(gros_raw) if gros_raw else None,
        revendeur_detaille_id=UUID(det_raw) if det_raw else None,
    )


def require_societe(user: Annotated[CurrentUser, Depends(get_current_user)]) -> CurrentUser:
    """Écriture / pages réservées au pilotage société (admin, responsable)."""
    if not user.est_pilotage:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Accès réservé au pilotage société",
        )
    return user


def require_pilotage(user: Annotated[CurrentUser, Depends(get_current_user)]) -> CurrentUser:
    return require_societe(user)


def require_admin(user: Annotated[CurrentUser, Depends(get_current_user)]) -> CurrentUser:
    """Référentiels géo / config plateforme — admin société uniquement."""
    if not user.est_admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Accès réservé à l'admin société",
        )
    return user


def require_gros_or_societe(
    user: Annotated[CurrentUser, Depends(get_current_user)],
) -> CurrentUser:
    if not (user.est_pilotage or user.est_gros):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Accès réservé à la société ou au revendeur gros",
        )
    return user


def require_gros(user: Annotated[CurrentUser, Depends(get_current_user)]) -> CurrentUser:
    if not user.est_gros:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Accès réservé au revendeur gros",
        )
    return user


def require_write_reseau(
    user: Annotated[CurrentUser, Depends(get_current_user)],
) -> CurrentUser:
    """Écriture clients / PdV — gros uniquement (responsable société = lecture seule)."""
    return require_gros(user)


def require_write_parc(
    user: Annotated[CurrentUser, Depends(get_current_user)],
) -> CurrentUser:
    """Écriture frigos + affectations — société ou gros."""
    return require_gros_or_societe(user)


def user_pool(user: CurrentUser):
    return pool_for_profil(user.profil)
