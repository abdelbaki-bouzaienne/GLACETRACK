from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Depends, HTTPException, status

from ..db import acquire_with_context, pool_for_profil, societe_pool
from ..deps import CurrentUser, get_current_user
from ..schemas import LoginRequest, TokenResponse, UtilisateurOut
from ..security import create_access_token, verify_password

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/login", response_model=TokenResponse)
async def login(body: LoginRequest) -> TokenResponse:
    pool = societe_pool()
    async with pool.acquire() as conn:
        row = await conn.fetchrow(
            """
            SELECT u.id, u.identifiant, u.nom_complet, u.profil, u.revendeur_gros_id, u.actif,
                   a.mot_de_passe_hash
            FROM utilisateur u
            JOIN utilisateur_auth a ON a.utilisateur_id = u.id
            WHERE u.identifiant = $1
            """,
            body.identifiant,
        )
    if row is None or not row["actif"]:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Identifiants invalides")
    if not verify_password(body.mot_de_passe, row["mot_de_passe_hash"]):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Identifiants invalides")

    token = create_access_token(
        user_id=row["id"],
        identifiant=row["identifiant"],
        profil=row["profil"],
        revendeur_gros_id=row["revendeur_gros_id"],
    )
    return TokenResponse(
        access_token=token,
        utilisateur=UtilisateurOut(
            id=row["id"],
            identifiant=row["identifiant"],
            nom_complet=row["nom_complet"],
            profil=row["profil"],
            revendeur_gros_id=row["revendeur_gros_id"],
            actif=row["actif"],
        ),
    )


@router.get("/me", response_model=UtilisateurOut)
async def me(user: Annotated[CurrentUser, Depends(get_current_user)]) -> UtilisateurOut:
    pool = pool_for_profil(user.profil)
    async with acquire_with_context(
        pool, user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(
            """
            SELECT id, identifiant, nom_complet, profil, revendeur_gros_id, actif
            FROM utilisateur WHERE id = $1
            """,
            user.id,
        )
    if row is None:
        raise HTTPException(status_code=404, detail="Utilisateur introuvable")
    return UtilisateurOut(**dict(row))
