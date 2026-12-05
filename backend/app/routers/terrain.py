from __future__ import annotations

from typing import Annotated
from uuid import UUID, uuid4

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_gros_or_societe, require_societe
from ..write_errors import http_from_postgres
from ..schemas import (
    GeoPoint,
    InterventionCreate,
    InterventionOut,
    InterventionUpdate,
    ReclamationCreate,
    ReclamationOut,
    ReclamationUpdate,
    ReclamationValider,
    VisiteCreate,
    VisiteOut,
)

router = APIRouter(tags=["terrain"])


def _visite(row) -> VisiteOut:
    return VisiteOut(
        id=row["id"],
        affectation_id=row["affectation_id"],
        position=GeoPoint(lon=float(row["lon"]), lat=float(row["lat"])),
        precision_gps_m=float(row["precision_gps_m"]) if row["precision_gps_m"] is not None else None,
        date_visite=row["date_visite"],
        recu_le=row["recu_le"],
        utilisateur_id=row["utilisateur_id"],
        commentaire=row["commentaire"],
    )


@router.get("/visites", response_model=list[VisiteOut])
async def list_visites(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, affectation_id, precision_gps_m, date_visite, recu_le,
                   utilisateur_id, commentaire,
                   ST_X(geom::geometry) AS lon, ST_Y(geom::geometry) AS lat
            FROM visite_equipement ORDER BY date_visite DESC LIMIT 500
            """
        )
    return [_visite(r) for r in rows]


@router.post("/visites", response_model=VisiteOut, status_code=201)
async def create_visite(
    body: VisiteCreate, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    vid = body.id or uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        await conn.execute(
            """
            INSERT INTO visite_equipement
              (id, affectation_id, geom, precision_gps_m, date_visite, utilisateur_id, commentaire)
            VALUES ($1,$2, ST_SetSRID(ST_MakePoint($3,$4),4326)::geography, $5,$6,$7,$8)
            ON CONFLICT (id) DO NOTHING
            """,
            vid,
            body.affectation_id,
            body.position.lon,
            body.position.lat,
            body.precision_gps_m,
            body.date_visite,
            user.id,
            body.commentaire,
        )
        row = await conn.fetchrow(
            """
            SELECT id, affectation_id, precision_gps_m, date_visite, recu_le,
                   utilisateur_id, commentaire,
                   ST_X(geom::geometry) AS lon, ST_Y(geom::geometry) AS lat
            FROM visite_equipement WHERE id = $1
            """,
            vid,
        )
    if row is None:
        raise HTTPException(400, "Visite non créée")
    return _visite(row)


REC_SELECT = """
SELECT r.id, r.reference, r.affectation_id, r.declaree_par, r.date_creation,
       r.description, r.priorite, r.statut, r.date_resolution, r.updated_at, r.version,
       r.confirmation_ok, r.confirmation_le, r.confirmation_par,
       COALESCE((
         SELECT COUNT(*) FROM intervention i WHERE i.reclamation_id = r.id
       ), 0)::int AS nb_interventions,
       COALESCE((
         SELECT COUNT(*) FROM intervention i
         WHERE i.reclamation_id = r.id
           AND i.statut NOT IN ('REALISEE', 'ANNULEE')
       ), 0)::int AS nb_interventions_ouvertes,
       peut_cloturer_reclamation(r.id) AS peut_cloturer
FROM reclamation r
"""

INT_COLS = """
id, reclamation_id, affectation_id, technicien_id, type_intervention,
date_planifiee, date_realisation, statut, rapport, diagnostic, pieces_utilisees,
signe_par_nom, signe_le, updated_at, version
"""


def _rec_out(row) -> ReclamationOut:
    return ReclamationOut(**dict(row))


@router.get("/reclamations", response_model=list[ReclamationOut])
async def list_reclamations(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        if user.est_detaille and user.revendeur_detaille_id:
            rows = await conn.fetch(
                REC_SELECT
                + """
                JOIN affectation_equipement ae ON ae.id = r.affectation_id
                JOIN point_vente pv ON pv.id = ae.point_vente_id
                WHERE pv.revendeur_detaille_id = $1 OR r.declaree_par = $2
                ORDER BY r.date_creation DESC
                """,
                user.revendeur_detaille_id,
                user.id,
            )
        else:
            rows = await conn.fetch(REC_SELECT + " ORDER BY r.date_creation DESC")
    return [_rec_out(r) for r in rows]


@router.post("/reclamations", response_model=ReclamationOut, status_code=201)
async def create_reclamation(
    body: ReclamationCreate, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    rid = body.id or uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            await conn.execute(
                """
                INSERT INTO reclamation
                  (id, reference, affectation_id, declaree_par, description, priorite, client_cree_le)
                VALUES ($1,$2,$3,$4,$5,$6,$7)
                ON CONFLICT (id) DO NOTHING
                """,
                rid,
                body.reference,
                body.affectation_id,
                user.id,
                body.description,
                body.priorite,
                body.client_cree_le,
            )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Création de la réclamation") from exc
        row = await conn.fetchrow(REC_SELECT + " WHERE r.id = $1", rid)
    if row is None:
        raise HTTPException(
            400, "Réclamation non créée (périmètre, affectation invalide ou conflit)"
        )
    return _rec_out(row)


@router.patch("/reclamations/{rec_id}", response_model=ReclamationOut)
async def update_reclamation(
    rec_id: UUID,
    body: ReclamationUpdate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version FROM reclamation WHERE id = $1", rec_id
        )
        if cur is None:
            raise HTTPException(404, "Réclamation introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        fields, args, n = [], [rec_id], 2
        for col, val in [
            ("statut", body.statut),
            ("priorite", body.priorite),
            ("date_resolution", body.date_resolution),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        try:
            await conn.execute(
                f"UPDATE reclamation SET {', '.join(fields)} WHERE id = $1", *args
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
        row = await conn.fetchrow(REC_SELECT + " WHERE r.id = $1", rec_id)
    return _rec_out(row)


@router.post("/reclamations/{rec_id}/cloturer", response_model=ReclamationOut)
async def cloturer_reclamation_api(
    rec_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    """Clôture si 0 intervention ou si toutes sont REALISEE/ANNULEE."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                """
                SELECT r.id, r.reference, r.affectation_id, r.declaree_par, r.date_creation,
                       r.description, r.priorite, r.statut, r.date_resolution,
                       r.updated_at, r.version,
                       r.confirmation_ok, r.confirmation_le, r.confirmation_par,
                       COALESCE((SELECT COUNT(*) FROM intervention i WHERE i.reclamation_id = r.id), 0)::int
                         AS nb_interventions,
                       0::int AS nb_interventions_ouvertes,
                       TRUE AS peut_cloturer
                FROM cloturer_reclamation($1::uuid) r
                """,
                rec_id,
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    return _rec_out(row)


@router.post("/reclamations/{rec_id}/valider", response_model=ReclamationOut)
async def valider_reclamation(
    rec_id: UUID,
    body: ReclamationValider,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    """Valide une réclamation de panne (créée par le détaillant) et notifie la société."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                """
                SELECT id, reference, affectation_id, declaree_par, date_creation, description,
                       priorite, statut, date_resolution, updated_at, version
                FROM valider_reclamation_panne($1::uuid, $2::text)
                """,
                rec_id,
                body.motif,
            )
        except Exception as exc:
            msg = str(exc)
            if "introuvable" in msg.lower():
                raise HTTPException(404, "Réclamation introuvable") from exc
            if "périmètre" in msg.lower() or "réservée" in msg.lower():
                raise HTTPException(status.HTTP_403_FORBIDDEN, msg) from exc
            raise HTTPException(400, msg) from exc
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn2:
        full = await conn2.fetchrow(REC_SELECT + " WHERE r.id = $1", rec_id)
    if full is None:
        raise HTTPException(500, "Réclamation validée mais relecture impossible")
    return _rec_out(full)


@router.post("/reclamations/{rec_id}/confirmer-reparation", response_model=ReclamationOut)
async def confirmer_reparation(
    rec_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    """Détaillant confirme que la réparation est OK (après interventions closes)."""
    if not (user.est_detaille or user.est_pilotage or user.est_gros):
        raise HTTPException(403, "Confirmation réservée au détaillant (ou pilotage)")
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT id, statut FROM reclamation WHERE id = $1", rec_id
        )
        if cur is None:
            raise HTTPException(404, "Réclamation introuvable")
        if cur["statut"] not in ("EN_COURS", "RESOLUE", "CLOTUREE"):
            raise HTTPException(400, "Réclamation non éligible à confirmation")
        # Vérifier interventions closes si présentes
        ouvertes = await conn.fetchval(
            """
            SELECT COUNT(*) FROM intervention
            WHERE reclamation_id = $1 AND statut NOT IN ('REALISEE', 'ANNULEE')
            """,
            rec_id,
        )
        if ouvertes and ouvertes > 0:
            raise HTTPException(400, "Des interventions restent ouvertes")
        await conn.execute(
            """
            UPDATE reclamation
            SET confirmation_ok = TRUE,
                confirmation_le = clock_timestamp(),
                confirmation_par = $2,
                statut = CASE WHEN statut = 'EN_COURS' THEN 'RESOLUE' ELSE statut END,
                date_resolution = COALESCE(date_resolution, clock_timestamp())
            WHERE id = $1
            """,
            rec_id,
            user.id,
        )
        row = await conn.fetchrow(REC_SELECT + " WHERE r.id = $1", rec_id)
    return _rec_out(row)


@router.get("/interventions", response_model=list[InterventionOut])
async def list_interventions(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        if user.est_technicien:
            rows = await conn.fetch(
                f"""
                SELECT {INT_COLS}
                FROM intervention WHERE technicien_id = $1
                ORDER BY date_planifiee DESC
                """,
                user.id,
            )
        else:
            rows = await conn.fetch(
                f"SELECT {INT_COLS} FROM intervention ORDER BY date_planifiee DESC"
            )
    return [InterventionOut(**dict(r)) for r in rows]


@router.post("/interventions", response_model=InterventionOut, status_code=201)
async def create_intervention(
    body: InterventionCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    iid = body.id or uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil), user_id=user.id
    ) as conn:
        try:
            row = await conn.fetchrow(
                f"""
                INSERT INTO intervention
                  (id, reclamation_id, affectation_id, technicien_id, type_intervention,
                   date_planifiee, client_cree_le)
                VALUES ($1,$2,$3,$4,$5,$6,$7)
                RETURNING {INT_COLS}
                """,
                iid,
                body.reclamation_id,
                body.affectation_id,
                body.technicien_id,
                body.type_intervention,
                body.date_planifiee,
                body.client_cree_le,
            )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Planification d’intervention") from exc
    if row is None:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "Planification refusée : hors de votre périmètre",
        )
    return InterventionOut(**dict(row))


@router.patch("/interventions/{int_id}", response_model=InterventionOut)
async def update_intervention(
    int_id: UUID,
    body: InterventionUpdate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    if not (user.est_pilotage or user.est_technicien):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Accès refusé")
    async with acquire_with_context(
        pool_for_profil(user.profil), user_id=user.id
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version, technicien_id FROM intervention WHERE id = $1", int_id
        )
        if cur is None:
            raise HTTPException(404, "Intervention introuvable")
        if user.est_technicien and cur["technicien_id"] != user.id:
            raise HTTPException(403, "Intervention non assignée à ce technicien")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        allowed = [
            ("statut", body.statut),
            ("date_realisation", body.date_realisation),
            ("rapport", body.rapport),
            ("diagnostic", body.diagnostic),
            ("pieces_utilisees", body.pieces_utilisees),
            ("signe_par_nom", body.signe_par_nom),
            ("signe_le", body.signe_le),
        ]
        if user.est_pilotage:
            allowed.extend(
                [
                    ("technicien_id", body.technicien_id),
                    ("type_intervention", body.type_intervention),
                    ("date_planifiee", body.date_planifiee),
                ]
            )
        fields, args, n = [], [int_id], 2
        for col, val in allowed:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        await conn.execute(
            f"UPDATE intervention SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(
            f"SELECT {INT_COLS} FROM intervention WHERE id = $1",
            int_id,
        )
    return InterventionOut(**dict(row))


@router.delete("/interventions/{int_id}", status_code=204)
async def delete_intervention(
    int_id: UUID, user: Annotated[CurrentUser, Depends(require_societe)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil), user_id=user.id
    ) as conn:
        try:
            row = await conn.fetchrow(
                "DELETE FROM intervention WHERE id = $1 RETURNING id", int_id
            )
        except Exception as exc:
            raise HTTPException(
                status.HTTP_409_CONFLICT, f"Suppression impossible : {exc}"
            ) from exc
        if row is None:
            raise HTTPException(404, "Intervention introuvable")
