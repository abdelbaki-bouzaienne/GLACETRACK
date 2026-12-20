from __future__ import annotations

from typing import Annotated
from uuid import UUID, uuid4

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_gros_or_societe
from ..write_errors import http_from_postgres
from ..schemas import (
    ActionCorrectiveCreate,
    ActionCorrectiveOut,
    ActionCorrectiveUpdate,
    AuditComparaisonCritere,
    AuditComparaisonOut,
    AuditCreate,
    AuditOut,
    AuditUpdate,
    CritereAuditOut,
    ModeleAuditOut,
    ResultatAuditCreate,
    ResultatAuditOut,
)

router = APIRouter(tags=["audits"])


def _audit_row(row) -> AuditOut:
    return AuditOut(**dict(row))


@router.get("/modeles-audit", response_model=list[ModeleAuditOut])
async def list_modeles_audit(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            "SELECT id, code, nom, description, actif FROM modele_audit ORDER BY code"
        )
    return [ModeleAuditOut(**dict(r)) for r in rows]


@router.get("/modeles-audit/{modele_id}/criteres", response_model=list[CritereAuditOut])
async def list_criteres(
    modele_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, modele_id, code, libelle, ordre, obligatoire, photo_requise
            FROM critere_audit WHERE modele_id = $1 ORDER BY ordre, code
            """,
            modele_id,
        )
    return [CritereAuditOut(**dict(r)) for r in rows]


@router.get("/audits", response_model=list[AuditOut])
async def list_audits(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        if user.est_auditeur:
            rows = await conn.fetch(
                """
                SELECT id, reference, modele_id, point_vente_id, auditeur_id,
                       date_planifiee, date_realisation, statut, commentaire, updated_at, version
                FROM audit WHERE auditeur_id = $1
                ORDER BY date_planifiee DESC
                """,
                user.id,
            )
        else:
            rows = await conn.fetch(
                """
                SELECT id, reference, modele_id, point_vente_id, auditeur_id,
                       date_planifiee, date_realisation, statut, commentaire, updated_at, version
                FROM audit ORDER BY date_planifiee DESC
                """
            )
    return [_audit_row(r) for r in rows]


@router.post("/audits", response_model=AuditOut, status_code=201)
async def create_audit(
    body: AuditCreate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    """Planification d'audit : revendeur gros (périmètre) ou pilotage société."""
    aid = body.id or uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO audit
                  (id, reference, modele_id, point_vente_id, auditeur_id, date_planifiee)
                VALUES ($1,$2,$3,$4,$5,$6)
                RETURNING id, reference, modele_id, point_vente_id, auditeur_id,
                          date_planifiee, date_realisation, statut, commentaire, updated_at, version
                """,
                aid,
                body.reference,
                body.modele_id,
                body.point_vente_id,
                body.auditeur_id,
                body.date_planifiee,
            )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Planification d’audit") from exc
        except Exception as exc:
            raise HTTPException(400, f"Planification impossible : {exc}") from exc
    if row is None:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "Planification refusée : hors de votre périmètre réseau",
        )
    return _audit_row(row)


@router.patch("/audits/{audit_id}", response_model=AuditOut)
async def update_audit(
    audit_id: UUID,
    body: AuditUpdate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    """Gros/société replanifient ; auditeur met à jour l'exécution."""
    if not (user.est_pilotage or user.est_gros or user.est_auditeur):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Accès refusé")
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version, auditeur_id FROM audit WHERE id = $1", audit_id
        )
        if cur is None:
            raise HTTPException(404, "Audit introuvable")
        if user.est_auditeur and cur["auditeur_id"] != user.id:
            raise HTTPException(403, "Audit non assigné à cet auditeur")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")

        allowed = [
            ("statut", body.statut),
            ("commentaire", body.commentaire),
            ("date_realisation", body.date_realisation),
        ]
        if user.est_pilotage or user.est_gros:
            allowed.extend(
                [
                    ("date_planifiee", body.date_planifiee),
                    ("auditeur_id", body.auditeur_id),
                    ("point_vente_id", body.point_vente_id),
                ]
            )
        fields, args, n = [], [audit_id], 2
        for col, val in allowed:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        try:
            await conn.execute(
                f"UPDATE audit SET {', '.join(fields)} WHERE id = $1", *args
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
        row = await conn.fetchrow(
            """
            SELECT id, reference, modele_id, point_vente_id, auditeur_id,
                   date_planifiee, date_realisation, statut, commentaire, updated_at, version
            FROM audit WHERE id = $1
            """,
            audit_id,
        )
    return _audit_row(row)


@router.delete("/audits/{audit_id}", status_code=204)
async def delete_audit(
    audit_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                "DELETE FROM audit WHERE id = $1 AND statut = 'PLANIFIE' RETURNING id",
                audit_id,
            )
        except Exception as exc:
            raise HTTPException(409, f"Suppression impossible : {exc}") from exc
        if row is None:
            raise HTTPException(404, "Audit introuvable ou déjà démarré")


@router.post("/resultats-audit", response_model=ResultatAuditOut, status_code=201)
async def create_resultat(
    body: ResultatAuditCreate, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    """Saisie / mise à jour d'un résultat de critère (upsert par audit+critère)."""
    if not (user.est_pilotage or user.est_auditeur):
        raise HTTPException(403, "Réservé à l'auditeur ou à la société")
    if body.resultat == "NON_CONFORME" and not body.gravite:
        raise HTTPException(400, "Gravité obligatoire si non conforme")
    if body.resultat != "NON_CONFORME":
        body.gravite = None
    rid = body.id or uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        # Passer en EN_COURS si encore planifié
        await conn.execute(
            """
            UPDATE audit SET statut = 'EN_COURS'
            WHERE id = $1 AND statut = 'PLANIFIE'
            """,
            body.audit_id,
        )
        existing = await conn.fetchrow(
            """
            SELECT id, version FROM resultat_audit
            WHERE audit_id = $1 AND critere_id = $2
            """,
            body.audit_id,
            body.critere_id,
        )
        try:
            if existing:
                row = await conn.fetchrow(
                    """
                    UPDATE resultat_audit
                    SET resultat = $2, gravite = $3, commentaire = $4
                    WHERE id = $1
                    RETURNING id, audit_id, modele_id, critere_id, resultat, gravite,
                              commentaire, updated_at, version
                    """,
                    existing["id"],
                    body.resultat,
                    body.gravite,
                    body.commentaire,
                )
            else:
                row = await conn.fetchrow(
                    """
                    INSERT INTO resultat_audit
                      (id, audit_id, critere_id, resultat, gravite, commentaire, client_cree_le)
                    VALUES ($1,$2,$3,$4,$5,$6,$7)
                    RETURNING id, audit_id, modele_id, critere_id, resultat, gravite,
                              commentaire, updated_at, version
                    """,
                    rid,
                    body.audit_id,
                    body.critere_id,
                    body.resultat,
                    body.gravite,
                    body.commentaire,
                    body.client_cree_le,
                )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    return ResultatAuditOut(**dict(row))


@router.get("/audits/{audit_id}/resultats", response_model=list[ResultatAuditOut])
async def list_resultats(
    audit_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, audit_id, modele_id, critere_id, resultat, gravite,
                   commentaire, updated_at, version
            FROM resultat_audit WHERE audit_id = $1
            """,
            audit_id,
        )
    return [ResultatAuditOut(**dict(r)) for r in rows]


@router.post("/actions-correctives", response_model=ActionCorrectiveOut, status_code=201)
async def create_action(
    body: ActionCorrectiveCreate, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    """Création : société / auditeur (pool société)."""
    if not (user.est_pilotage or user.est_auditeur):
        raise HTTPException(403, "Réservé à la société ou à l'auditeur")
    aid = body.id or uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            """
            INSERT INTO action_corrective
              (id, resultat_id, description, responsable_id, echeance, client_cree_le)
            VALUES ($1,$2,$3,$4,$5,$6)
            RETURNING id, resultat_id, description, responsable_id, echeance, statut,
                      date_realisation, verifiee_par, commentaire, updated_at, version
            """,
            aid,
            body.resultat_id,
            body.description,
            body.responsable_id,
            body.echeance,
            body.client_cree_le,
        )
    return ActionCorrectiveOut(**dict(row))


@router.get("/actions-correctives", response_model=list[ActionCorrectiveOut])
async def list_actions(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, resultat_id, description, responsable_id, echeance, statut,
                   date_realisation, verifiee_par, commentaire, updated_at, version
            FROM action_corrective ORDER BY echeance
            """
        )
    return [ActionCorrectiveOut(**dict(r)) for r in rows]


@router.patch("/actions-correctives/{action_id}", response_model=ActionCorrectiveOut)
async def update_action(
    action_id: UUID,
    body: ActionCorrectiveUpdate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version FROM action_corrective WHERE id = $1", action_id
        )
        if cur is None:
            raise HTTPException(404, "Action introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        fields, args, n = [], [action_id], 2
        for col, val in [
            ("statut", body.statut),
            ("date_realisation", body.date_realisation),
            ("commentaire", body.commentaire),
            ("verifiee_par", body.verifiee_par),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        await conn.execute(
            f"UPDATE action_corrective SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(
            """
            SELECT id, resultat_id, description, responsable_id, echeance, statut,
                   date_realisation, verifiee_par, commentaire, updated_at, version
            FROM action_corrective WHERE id = $1
            """,
            action_id,
        )
    return ActionCorrectiveOut(**dict(row))


@router.get("/audits/comparer", response_model=AuditComparaisonOut)
async def comparer_audits(
    audit_a: UUID,
    audit_b: UUID,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    """Compare les résultats de deux audits (même modèle / PdV de préférence)."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        a = await conn.fetchrow(
            """
            SELECT id, reference, modele_id, point_vente_id, date_planifiee, date_realisation
            FROM audit WHERE id = $1
            """,
            audit_a,
        )
        b = await conn.fetchrow(
            """
            SELECT id, reference, modele_id, point_vente_id, date_planifiee, date_realisation
            FROM audit WHERE id = $1
            """,
            audit_b,
        )
        if a is None or b is None:
            raise HTTPException(404, "Audit introuvable")
        criteres = await conn.fetch(
            """
            SELECT id, code, libelle, ordre FROM critere_audit
            WHERE modele_id = $1 ORDER BY ordre, code
            """,
            a["modele_id"],
        )
        ra = {
            r["critere_id"]: r
            for r in await conn.fetch(
                "SELECT critere_id, resultat, gravite FROM resultat_audit WHERE audit_id = $1",
                audit_a,
            )
        }
        rb = {
            r["critere_id"]: r
            for r in await conn.fetch(
                "SELECT critere_id, resultat, gravite FROM resultat_audit WHERE audit_id = $1",
                audit_b,
            )
        }
    items: list[AuditComparaisonCritere] = []
    for c in criteres:
        xa, xb = ra.get(c["id"]), rb.get(c["id"])
        res_a = xa["resultat"] if xa else None
        res_b = xb["resultat"] if xb else None
        grav_a = xa["gravite"] if xa else None
        grav_b = xb["gravite"] if xb else None
        items.append(
            AuditComparaisonCritere(
                critere_id=c["id"],
                code=c["code"],
                libelle=c["libelle"],
                resultat_a=res_a,
                gravite_a=grav_a,
                resultat_b=res_b,
                gravite_b=grav_b,
                change=(res_a != res_b) or (grav_a != grav_b),
            )
        )
    return AuditComparaisonOut(
        audit_a_id=a["id"],
        audit_b_id=b["id"],
        reference_a=a["reference"],
        reference_b=b["reference"],
        date_a=(a["date_realisation"] or a["date_planifiee"]),
        date_b=(b["date_realisation"] or b["date_planifiee"]),
        criteres=items,
    )
