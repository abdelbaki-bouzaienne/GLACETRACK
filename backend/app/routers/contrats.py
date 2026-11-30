from __future__ import annotations

from datetime import datetime, timezone
from typing import Annotated
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, status

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_gros_or_societe
from ..schemas import (
    ContratCreate,
    ContratOut,
    ContratSignatureCreate,
    ContratSignatureOut,
    ContratUpdate,
)

router = APIRouter(tags=["contrats"])

CONTRAT_COLS = """
id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
date_signature, date_fin, statut, document_id, updated_at, version
"""


@router.get("/contrats", response_model=list[ContratOut])
async def list_contrats(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        if user.est_detaille and user.revendeur_detaille_id:
            rows = await conn.fetch(
                f"""
                SELECT {CONTRAT_COLS}
                FROM contrat
                WHERE revendeur_detaille_id = $1
                ORDER BY reference
                """,
                user.revendeur_detaille_id,
            )
        else:
            rows = await conn.fetch(
                f"SELECT {CONTRAT_COLS} FROM contrat ORDER BY reference"
            )
    return [ContratOut(**dict(r)) for r in rows]


@router.post("/contrats", response_model=ContratOut, status_code=201)
async def create_contrat(
    body: ContratCreate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    """Société ou gros : contrats cadre / engagements équipements détaillant."""
    cid = body.id or uuid4()
    if (body.revendeur_gros_id is None) == (body.revendeur_detaille_id is None):
        raise HTTPException(400, "Indiquer exactement un revendeur (gros OU détaillant)")
    # Engagement PdV / frigos → type EQUIPEMENT ou REVENDEUR_DETAILLE côté détaillant
    if body.type_contrat == "EQUIPEMENT" and body.revendeur_detaille_id is None:
        raise HTTPException(400, "Engagement équipements : indiquer le détaillant (PdV)")
    if user.est_gros:
        if body.revendeur_gros_id and body.revendeur_gros_id != user.revendeur_gros_id:
            raise HTTPException(403, "Hors périmètre gros")
        if body.revendeur_gros_id is None and body.revendeur_detaille_id is None:
            raise HTTPException(400, "Détaillant requis")
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                f"""
                INSERT INTO contrat
                  (id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
                   date_signature, date_fin, statut)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
                RETURNING {CONTRAT_COLS}
                """,
                cid,
                body.reference,
                body.type_contrat,
                body.revendeur_gros_id,
                body.revendeur_detaille_id,
                body.date_signature,
                body.date_fin,
                body.statut,
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    return ContratOut(**dict(row))


@router.get("/contrats/{contrat_id}", response_model=ContratOut)
async def get_contrat(
    contrat_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            f"SELECT {CONTRAT_COLS} FROM contrat WHERE id = $1",
            contrat_id,
        )
    if row is None:
        raise HTTPException(404, "Contrat introuvable")
    return ContratOut(**dict(row))


@router.patch("/contrats/{contrat_id}", response_model=ContratOut)
async def update_contrat(
    contrat_id: UUID,
    body: ContratUpdate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version FROM contrat WHERE id = $1", contrat_id
        )
        if cur is None:
            raise HTTPException(404, "Contrat introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        fields, args, n = [], [contrat_id], 2
        for col, val in [
            ("type_contrat", body.type_contrat),
            ("date_signature", body.date_signature),
            ("date_fin", body.date_fin),
            ("statut", body.statut),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        try:
            await conn.execute(
                f"UPDATE contrat SET {', '.join(fields)} WHERE id = $1", *args
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
        row = await conn.fetchrow(
            f"SELECT {CONTRAT_COLS} FROM contrat WHERE id = $1", contrat_id
        )
    return ContratOut(**dict(row))


@router.delete("/contrats/{contrat_id}", status_code=204)
async def delete_contrat(
    contrat_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        # Soft : résiliation plutôt que DELETE physique si signé
        row = await conn.fetchrow(
            """
            UPDATE contrat SET statut = 'RESILIE'
            WHERE id = $1 AND statut IN ('BROUILLON', 'ACTIF')
            RETURNING id
            """,
            contrat_id,
        )
        if row is None:
            raise HTTPException(404, "Contrat introuvable ou déjà clos")


@router.get(
    "/contrats/{contrat_id}/signatures", response_model=list[ContratSignatureOut]
)
async def list_signatures(
    contrat_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, contrat_id, partie, signataire_nom, fonction, signe_le,
                   mode_signature, document_id
            FROM contrat_signature WHERE contrat_id = $1 ORDER BY signe_le
            """,
            contrat_id,
        )
    return [ContratSignatureOut(**dict(r)) for r in rows]


@router.post(
    "/contrats/{contrat_id}/signatures",
    response_model=ContratSignatureOut,
    status_code=201,
)
async def add_signature(
    contrat_id: UUID,
    body: ContratSignatureCreate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    """Signature société/revendeur — gros, pilotage, ou détaillant concerné."""
    if not (user.est_pilotage or user.est_gros or user.est_detaille):
        raise HTTPException(403, "Signature non autorisée")
    signe = body.signe_le or datetime.now(timezone.utc)
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        c = await conn.fetchrow(
            "SELECT id, revendeur_detaille_id FROM contrat WHERE id = $1", contrat_id
        )
        if c is None:
            raise HTTPException(404, "Contrat introuvable")
        if user.est_detaille and c["revendeur_detaille_id"] != user.revendeur_detaille_id:
            raise HTTPException(403, "Contrat hors périmètre")
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO contrat_signature
                  (contrat_id, partie, signataire_nom, fonction, signe_le, mode_signature)
                VALUES ($1,$2,$3,$4,$5,$6)
                RETURNING id, contrat_id, partie, signataire_nom, fonction, signe_le,
                          mode_signature, document_id
                """,
                contrat_id,
                body.partie,
                body.signataire_nom,
                body.fonction,
                signe,
                body.mode_signature,
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    return ContratSignatureOut(**dict(row))
