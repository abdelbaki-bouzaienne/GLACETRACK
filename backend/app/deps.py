from __future__ import annotations

from dataclasses import dataclass
from typing import Annotated
from uuid import UUID

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .db import pool_for_profil
from .security import decode_access_token, is_profil_gros, is_profil_societe

bearer = HTTPBearer(auto_error=True)


@dataclass
class CurrentUser:
    id: UUID
    identifiant: str
    profil: str
    revendeur_gros_id: UUID | None

    @property
    def est_societe(self) -> bool:
        return is_profil_societe(self.profil)

    @property
    def est_gros(self) -> bool:
        return is_profil_gros(self.profil)


async def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials, Depends(bearer)],
) -> CurrentUser:
    try:
        payload = decode_access_token(credentials.credentials)
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail=str(exc)) from exc

    gros_raw = payload.get("revendeur_gros_id")
    return CurrentUser(
        id=UUID(payload["sub"]),
        identifiant=payload["identifiant"],
        profil=payload["profil"],
        revendeur_gros_id=UUID(gros_raw) if gros_raw else None,
    )


def require_societe(user: Annotated[CurrentUser, Depends(get_current_user)]) -> CurrentUser:
    if not user.est_societe:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Accès réservé à la société")
    return user


def require_gros_or_societe(
    user: Annotated[CurrentUser, Depends(get_current_user)],
) -> CurrentUser:
    if not (user.est_societe or user.est_gros):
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


def user_pool(user: CurrentUser):
    return pool_for_profil(user.profil)
