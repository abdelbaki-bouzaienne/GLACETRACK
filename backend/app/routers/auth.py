from __future__ import annotations

import json
from typing import Annotated, Any

from fastapi import APIRouter, Depends, HTTPException, status

from ..db import acquire_with_context, admin_pool, pool_for_profil, societe_pool
from ..deps import CurrentUser, get_current_user
from ..schemas import LoginRequest, ProfilUpdate, TokenResponse, UtilisateurOut
from ..security import create_access_token, hash_password, verify_password

router = APIRouter(prefix="/auth", tags=["auth"])

_USER_COLS = """id, identifiant, nom_complet, email, telephone, profil,
                revendeur_gros_id, revendeur_detaille_id, actif,
                email_digests_actifs, email_format, email_prefs"""


def _user_out(row: Any) -> UtilisateurOut:
    data = dict(row)
    prefs = data.get("email_prefs") or {}
    if isinstance(prefs, str):
        prefs = json.loads(prefs)
    data["email_prefs"] = {str(k): bool(v) for k, v in dict(prefs).items()}
    data.pop("mot_de_passe_hash", None)
    return UtilisateurOut(**data)


@router.post("/login", response_model=TokenResponse)
async def login(body: LoginRequest) -> TokenResponse:
    pool = societe_pool()
    async with pool.acquire() as conn:
        row = await conn.fetchrow(
            """
            SELECT u.id, u.identifiant, u.nom_complet, u.email, u.telephone, u.profil,
                   u.revendeur_gros_id, u.revendeur_detaille_id, u.actif,
                   u.email_digests_actifs, u.email_format, u.email_prefs,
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
        revendeur_detaille_id=row["revendeur_detaille_id"],
    )
    return TokenResponse(access_token=token, utilisateur=_user_out(row))


@router.get("/me", response_model=UtilisateurOut)
async def me(user: Annotated[CurrentUser, Depends(get_current_user)]) -> UtilisateurOut:
    pool = pool_for_profil(user.profil)
    async with acquire_with_context(
        pool, user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(
            f"SELECT {_USER_COLS} FROM utilisateur WHERE id = $1",
            user.id,
        )
    if row is None:
        raise HTTPException(status_code=404, detail="Utilisateur introuvable")
    return _user_out(row)


@router.patch("/me", response_model=UtilisateurOut)
async def update_me(
    body: ProfilUpdate, user: Annotated[CurrentUser, Depends(get_current_user)]
) -> UtilisateurOut:
    """Profil : nom, e-mail, téléphone, mot de passe, prefs digests."""
    data = body.model_dump(exclude_unset=True)
    if not data:
        raise HTTPException(400, "Aucune modification")
    if body.email_format is not None and body.email_format not in ("html", "text"):
        raise HTTPException(400, "email_format doit être html ou text")
    async with admin_pool().acquire() as conn:
        async with conn.transaction():
            if body.nom_complet is not None:
                await conn.execute(
                    "UPDATE utilisateur SET nom_complet = $2 WHERE id = $1",
                    user.id,
                    body.nom_complet.strip(),
                )
            if body.email is not None:
                await conn.execute(
                    "UPDATE utilisateur SET email = $2 WHERE id = $1",
                    user.id,
                    body.email.strip() or None,
                )
            if body.telephone is not None:
                await conn.execute(
                    "UPDATE utilisateur SET telephone = $2 WHERE id = $1",
                    user.id,
                    body.telephone.strip() or None,
                )
            if body.email_digests_actifs is not None:
                await conn.execute(
                    "UPDATE utilisateur SET email_digests_actifs = $2 WHERE id = $1",
                    user.id,
                    body.email_digests_actifs,
                )
            if body.email_format is not None:
                await conn.execute(
                    "UPDATE utilisateur SET email_format = $2 WHERE id = $1",
                    user.id,
                    body.email_format,
                )
            if body.email_prefs is not None:
                await conn.execute(
                    "UPDATE utilisateur SET email_prefs = $2::jsonb WHERE id = $1",
                    user.id,
                    json.dumps(body.email_prefs),
                )
            if body.mot_de_passe:
                if not body.mot_de_passe_actuel:
                    raise HTTPException(
                        400, "Mot de passe actuel requis pour changer le mot de passe"
                    )
                auth_row = await conn.fetchrow(
                    "SELECT mot_de_passe_hash FROM utilisateur_auth WHERE utilisateur_id = $1",
                    user.id,
                )
                if auth_row is None or not verify_password(
                    body.mot_de_passe_actuel, auth_row["mot_de_passe_hash"]
                ):
                    raise HTTPException(400, "Mot de passe actuel incorrect")
                if len(body.mot_de_passe) < 6:
                    raise HTTPException(400, "Le nouveau mot de passe doit faire au moins 6 caractères")
                await conn.execute(
                    """
                    INSERT INTO utilisateur_auth (utilisateur_id, mot_de_passe_hash)
                    VALUES ($1, $2)
                    ON CONFLICT (utilisateur_id) DO UPDATE
                      SET mot_de_passe_hash = EXCLUDED.mot_de_passe_hash, maj_le = NOW()
                    """,
                    user.id,
                    hash_password(body.mot_de_passe),
                )
            row = await conn.fetchrow(
                f"SELECT {_USER_COLS} FROM utilisateur WHERE id = $1",
                user.id,
            )
    if row is None:
        raise HTTPException(404, "Utilisateur introuvable")
    return _user_out(row)
