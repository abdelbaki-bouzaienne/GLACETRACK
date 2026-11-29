from __future__ import annotations

from typing import Annotated
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_societe
from ..schemas import ContratCreate, ContratOut

router = APIRouter(tags=["contrats"])


@router.get("/contrats", response_model=list[ContratOut])
async def list_contrats(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
                   date_signature, date_fin, statut, document_id, updated_at, version
            FROM contrat ORDER BY reference
            """
        )
    return [ContratOut(**dict(r)) for r in rows]


@router.post("/contrats", response_model=ContratOut, status_code=201)
async def create_contrat(
    body: ContratCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    cid = body.id or uuid4()
    if (body.revendeur_gros_id is None) == (body.revendeur_detaille_id is None):
        raise HTTPException(400, "Indiquer exactement un revendeur (gros OU détaillant)")
    async with acquire_with_context(
        pool_for_profil(user.profil), user_id=user.id
    ) as conn:
        row = await conn.fetchrow(
            """
            INSERT INTO contrat
              (id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
               date_signature, date_fin, statut)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
            RETURNING id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
                      date_signature, date_fin, statut, document_id, updated_at, version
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
            """
            SELECT id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
                   date_signature, date_fin, statut, document_id, updated_at, version
            FROM contrat WHERE id = $1
            """,
            contrat_id,
        )
    if row is None:
        raise HTTPException(404, "Contrat introuvable")
    return ContratOut(**dict(row))
