from __future__ import annotations

from typing import Annotated
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException

from ..db import acquire_with_context, pool_for_profil, societe_pool
from ..deps import CurrentUser, get_current_user, require_societe
from ..schemas import UtilisateurCreate, UtilisateurOut, UtilisateurUpdate
from ..security import hash_password

router = APIRouter(prefix="/utilisateurs", tags=["utilisateurs"])


@router.get("", response_model=list[UtilisateurOut])
async def list_utilisateurs(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, identifiant, nom_complet, profil, revendeur_gros_id, actif
            FROM utilisateur ORDER BY identifiant
            """
        )
    return [UtilisateurOut(**dict(r)) for r in rows]


@router.post("", response_model=UtilisateurOut, status_code=201)
async def create_utilisateur(
    body: UtilisateurCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    uid = uuid4()
    async with acquire_with_context(societe_pool(), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO utilisateur (id, identifiant, nom_complet, profil, revendeur_gros_id)
                VALUES ($1,$2,$3,$4,$5)
                RETURNING id, identifiant, nom_complet, profil, revendeur_gros_id, actif
                """,
                uid,
                body.identifiant,
                body.nom_complet,
                body.profil,
                body.revendeur_gros_id,
            )
            await conn.execute(
                """
                INSERT INTO utilisateur_auth (utilisateur_id, mot_de_passe_hash)
                VALUES ($1, $2)
                """,
                uid,
                hash_password(body.mot_de_passe),
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    return UtilisateurOut(**dict(row))


@router.patch("/{user_id}", response_model=UtilisateurOut)
async def update_utilisateur(
    user_id: str,
    body: UtilisateurUpdate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    from uuid import UUID

    uid = UUID(user_id)
    # Société : tout compte ; sinon uniquement soi-même
    if not user.est_societe and uid != user.id:
        raise HTTPException(403, "Modification réservée à son propre profil ou à la société")
    if body.actif is not None and not user.est_societe:
        raise HTTPException(403, "Seul la société peut activer/désactiver un compte")
    pool = societe_pool() if user.est_societe else pool_for_profil(user.profil)
    # Auth password table : société only → use societe pool when changing password as non-societe via /auth/me
    if body.mot_de_passe and not user.est_societe:
        raise HTTPException(
            400, "Utilisez PATCH /api/auth/me pour changer votre mot de passe"
        )
    async with acquire_with_context(
        pool, user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        cur = await conn.fetchrow("SELECT id FROM utilisateur WHERE id = $1", uid)
        if cur is None:
            raise HTTPException(404, "Utilisateur introuvable")
        fields, args, n = [], [uid], 2
        if body.nom_complet is not None:
            fields.append(f"nom_complet = ${n}")
            args.append(body.nom_complet)
            n += 1
        if body.actif is not None:
            fields.append(f"actif = ${n}")
            args.append(body.actif)
            n += 1
        if fields:
            await conn.execute(
                f"UPDATE utilisateur SET {', '.join(fields)} WHERE id = $1", *args
            )
        if body.mot_de_passe:
            await conn.execute(
                """
                INSERT INTO utilisateur_auth (utilisateur_id, mot_de_passe_hash)
                VALUES ($1, $2)
                ON CONFLICT (utilisateur_id) DO UPDATE
                  SET mot_de_passe_hash = EXCLUDED.mot_de_passe_hash, maj_le = NOW()
                """,
                uid,
                hash_password(body.mot_de_passe),
            )
        row = await conn.fetchrow(
            """
            SELECT id, identifiant, nom_complet, profil, revendeur_gros_id, actif
            FROM utilisateur WHERE id = $1
            """,
            uid,
        )
    return UtilisateurOut(**dict(row))


@router.delete("/{user_id}", status_code=204)
async def delete_utilisateur(
    user_id: str, user: Annotated[CurrentUser, Depends(require_societe)]
):
    from uuid import UUID

    uid = UUID(user_id)
    if uid == user.id:
        raise HTTPException(400, "Impossible de supprimer son propre compte")
    async with acquire_with_context(societe_pool(), user_id=user.id) as conn:
        row = await conn.fetchrow(
            "UPDATE utilisateur SET actif = FALSE WHERE id = $1 RETURNING id",
            uid,
        )
        if row is None:
            raise HTTPException(404, "Utilisateur introuvable")
