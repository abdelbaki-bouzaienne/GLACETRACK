from __future__ import annotations

import json
from typing import Annotated, Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException

from ..db import acquire_with_context, pool_for_profil, societe_pool
from ..deps import CurrentUser, get_current_user, require_societe
from ..schemas import UtilisateurCreate, UtilisateurOut, UtilisateurUpdate
from ..security import hash_password

router = APIRouter(prefix="/utilisateurs", tags=["utilisateurs"])

_USER_COLS = """id, identifiant, nom_complet, email, telephone, profil,
                revendeur_gros_id, revendeur_detaille_id, actif,
                email_digests_actifs, email_format, email_prefs"""


def _user_out(row: Any) -> UtilisateurOut:
    data = dict(row)
    prefs = data.get("email_prefs") or {}
    if isinstance(prefs, str):
        prefs = json.loads(prefs)
    data["email_prefs"] = {str(k): bool(v) for k, v in dict(prefs).items()}
    return UtilisateurOut(**data)


@router.get("", response_model=list[UtilisateurOut])
async def list_utilisateurs(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            f"SELECT {_USER_COLS} FROM utilisateur ORDER BY identifiant"
        )
    return [_user_out(r) for r in rows]


@router.post("", response_model=UtilisateurOut, status_code=201)
async def create_utilisateur(
    body: UtilisateurCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    if not user.est_admin and body.profil != "TECHNICIEN":
        raise HTTPException(
            403, "Le responsable société ne peut créer que des comptes technicien"
        )
    uid = uuid4()
    email = (body.email or "").strip() or None
    telephone = (body.telephone or "").strip() or None
    async with acquire_with_context(societe_pool(), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                f"""
                INSERT INTO utilisateur
                  (id, identifiant, nom_complet, email, telephone, profil,
                   revendeur_gros_id, revendeur_detaille_id)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
                RETURNING {_USER_COLS}
                """,
                uid,
                body.identifiant,
                body.nom_complet,
                email,
                telephone,
                body.profil,
                body.revendeur_gros_id,
                body.revendeur_detaille_id,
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
    return _user_out(row)


@router.patch("/{user_id}", response_model=UtilisateurOut)
async def update_utilisateur(
    user_id: str,
    body: UtilisateurUpdate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    uid = UUID(user_id)
    if not user.est_pilotage and uid != user.id:
        raise HTTPException(403, "Modification réservée à son propre profil ou à la société")
    if body.actif is not None and not user.est_pilotage:
        raise HTTPException(403, "Seul la société peut activer/désactiver un compte")
    pool = societe_pool() if user.est_pilotage else pool_for_profil(user.profil)
    if body.mot_de_passe and not user.est_pilotage:
        raise HTTPException(
            400, "Utilisez PATCH /api/auth/me pour changer votre mot de passe"
        )
    if body.email_format is not None and body.email_format not in ("html", "text"):
        raise HTTPException(400, "email_format doit être html ou text")
    async with acquire_with_context(
        pool, user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT id, profil FROM utilisateur WHERE id = $1", uid
        )
        if cur is None:
            raise HTTPException(404, "Utilisateur introuvable")
        if user.est_pilotage and not user.est_admin and cur["profil"] != "TECHNICIEN":
            raise HTTPException(
                403, "Le responsable société ne peut modifier que les techniciens"
            )
        fields, args, n = [], [uid], 2
        data = body.model_dump(exclude_unset=True)
        for col in ("nom_complet", "actif"):
            if col in data:
                fields.append(f"{col} = ${n}")
                args.append(data[col])
                n += 1
        if "email" in data:
            fields.append(f"email = ${n}")
            args.append((data["email"] or "").strip() or None)
            n += 1
        if "telephone" in data:
            fields.append(f"telephone = ${n}")
            args.append((data["telephone"] or "").strip() or None)
            n += 1
        if "email_digests_actifs" in data:
            fields.append(f"email_digests_actifs = ${n}")
            args.append(data["email_digests_actifs"])
            n += 1
        if "email_format" in data:
            fields.append(f"email_format = ${n}")
            args.append(data["email_format"])
            n += 1
        if "email_prefs" in data:
            fields.append(f"email_prefs = ${n}::jsonb")
            args.append(json.dumps(data["email_prefs"] or {}))
            n += 1
        if "profil" in data:
            if not user.est_admin:
                raise HTTPException(403, "Seul l'admin société peut changer le profil")
            fields.append(f"profil = ${n}")
            args.append(data["profil"])
            n += 1
        if "revendeur_gros_id" in data:
            if not user.est_admin:
                raise HTTPException(403, "Rattachement gros réservé à l'admin société")
            fields.append(f"revendeur_gros_id = ${n}")
            args.append(data["revendeur_gros_id"])
            n += 1
        if "revendeur_detaille_id" in data:
            if not user.est_admin:
                raise HTTPException(
                    403, "Rattachement détaillant réservé à l'admin société"
                )
            fields.append(f"revendeur_detaille_id = ${n}")
            args.append(data["revendeur_detaille_id"])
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
            f"SELECT {_USER_COLS} FROM utilisateur WHERE id = $1",
            uid,
        )
    return _user_out(row)


@router.delete("/{user_id}", status_code=204)
async def delete_utilisateur(
    user_id: str, user: Annotated[CurrentUser, Depends(require_societe)]
):
    uid = UUID(user_id)
    if uid == user.id:
        raise HTTPException(400, "Impossible de supprimer son propre compte")
    async with acquire_with_context(societe_pool(), user_id=user.id) as conn:
        if not user.est_admin:
            profil = await conn.fetchval(
                "SELECT profil FROM utilisateur WHERE id = $1", uid
            )
            if profil != "TECHNICIEN":
                raise HTTPException(
                    403, "Le responsable société ne peut désactiver que des techniciens"
                )
        row = await conn.fetchrow(
            "UPDATE utilisateur SET actif = FALSE WHERE id = $1 RETURNING id",
            uid,
        )
        if row is None:
            raise HTTPException(404, "Utilisateur introuvable")
