from __future__ import annotations

from datetime import date
from typing import Annotated, Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_write_reseau
from ..schemas import (
    AffectationCloture,
    AffectationCreate,
    AffectationOut,
    HistoriqueReparationOut,
    ModeleRefrigerateurOut,
    RefrigerateurCreate,
    RefrigerateurOut,
    RefrigerateurUpdate,
)

router = APIRouter(tags=["parc"])

# Frigo + modèle + PdV courant + géo (zone via zone_de_ville)
_FRIGO_SELECT = """
SELECT r.id, r.numero_serie, r.modele_id, r.date_acquisition, r.etat,
       r.updated_at, r.version, r.revendeur_gros_id,
       m.volume_litres, m.marque, m.modele,
       ae.point_vente_id,
       pv.ville_id,
       v.delegation_id,
       d.gouvernorat_id,
       zone_de_ville(pv.ville_id) AS zone_id
FROM refrigerateur r
JOIN modele_refrigerateur m ON m.id = r.modele_id
LEFT JOIN affectation_equipement ae
  ON ae.refrigerateur_id = r.id AND ae.periode @> CURRENT_DATE
LEFT JOIN point_vente pv ON pv.id = ae.point_vente_id
LEFT JOIN ville v ON v.id = pv.ville_id
LEFT JOIN delegation d ON d.id = v.delegation_id
"""


def _qr_payload(numero_serie: str) -> str:
    return f"GLACETRACK:FRIGO:{numero_serie}"


def _frigo_out(row: Any) -> RefrigerateurOut:
    data = dict(row)
    return RefrigerateurOut(**data, qr_payload=_qr_payload(data["numero_serie"]))


def _aff_row(row) -> AffectationOut:
    periode = row["periode"]
    debut = periode.lower if hasattr(periode, "lower") else periode[0]
    fin = None
    if hasattr(periode, "upper") and not periode.upper_inf:
        fin = periode.upper
    return AffectationOut(
        id=row["id"],
        refrigerateur_id=row["refrigerateur_id"],
        point_vente_id=row["point_vente_id"],
        periode_debut=debut,
        periode_fin=fin,
        updated_at=row["updated_at"],
        version=row["version"],
    )


@router.get("/modeles-refrigerateur", response_model=list[ModeleRefrigerateurOut])
async def list_modeles(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            "SELECT id, marque, modele, volume_litres FROM modele_refrigerateur ORDER BY marque, modele"
        )
    return [ModeleRefrigerateurOut(**dict(r)) for r in rows]


@router.get("/refrigerateurs", response_model=list[RefrigerateurOut])
async def list_refrigerateurs(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    zone_id: UUID | None = Query(None),
    revendeur_gros_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
    modele_id: UUID | None = Query(None),
    etat: str | None = Query(None),
):
    """Liste enrichie (volume, géo PdV courant) + filtres optionnels."""
    clauses: list[str] = []
    args: list[Any] = []

    def add(clause: str, val: Any) -> None:
        args.append(val)
        clauses.append(clause.replace("?", f"${len(args)}"))

    if user.est_detaille and user.revendeur_detaille_id:
        add("pv.revendeur_detaille_id = ?", user.revendeur_detaille_id)
    if zone_id is not None:
        add("zone_de_ville(pv.ville_id) = ?", zone_id)
    if revendeur_gros_id is not None:
        add("r.revendeur_gros_id = ?", revendeur_gros_id)
    if gouvernorat_id is not None:
        add("d.gouvernorat_id = ?", gouvernorat_id)
    if delegation_id is not None:
        add("v.delegation_id = ?", delegation_id)
    if ville_id is not None:
        add("pv.ville_id = ?", ville_id)
    if modele_id is not None:
        add("r.modele_id = ?", modele_id)
    if etat:
        add("r.etat = ?", etat)

    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    sql = _FRIGO_SELECT + where + " ORDER BY r.numero_serie"

    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(sql, *args)
    return [_frigo_out(r) for r in rows]


@router.get("/refrigerateurs/{frigo_id}", response_model=RefrigerateurOut)
async def get_refrigerateur(
    frigo_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(_FRIGO_SELECT + " WHERE r.id = $1", frigo_id)
    if row is None:
        raise HTTPException(404, "Réfrigérateur introuvable")
    return _frigo_out(row)


@router.get(
    "/refrigerateurs/{frigo_id}/historique",
    response_model=list[HistoriqueReparationOut],
)
async def historique_reparations(
    frigo_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    """Timeline réclamations / interventions / visites liées aux affectations du frigo."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        exists = await conn.fetchval(
            "SELECT 1 FROM refrigerateur WHERE id = $1", frigo_id
        )
        if not exists:
            raise HTTPException(404, "Réfrigérateur introuvable")
        items: list[HistoriqueReparationOut] = []
        intervs = await conn.fetch(
            """
            SELECT i.id, i.type_intervention, i.statut, i.date_planifiee,
                   i.date_realisation, i.rapport, i.reclamation_id
            FROM intervention i
            JOIN affectation_equipement ae ON ae.id = i.affectation_id
            WHERE ae.refrigerateur_id = $1
            ORDER BY COALESCE(i.date_realisation::date, i.date_planifiee) DESC
            """,
            frigo_id,
        )
        for r in intervs:
            items.append(
                HistoriqueReparationOut(
                    kind="INTERVENTION",
                    id=r["id"],
                    date_ref=r["date_realisation"] or r["date_planifiee"],
                    statut=r["statut"],
                    libelle=f"Intervention {r['type_intervention']}",
                    detail=r["rapport"],
                    reclamation_id=r["reclamation_id"],
                    intervention_id=r["id"],
                )
            )
        recs = await conn.fetch(
            """
            SELECT r.id, r.reference, r.statut, r.date_creation, r.description, r.priorite
            FROM reclamation r
            JOIN affectation_equipement ae ON ae.id = r.affectation_id
            WHERE ae.refrigerateur_id = $1
            ORDER BY r.date_creation DESC
            """,
            frigo_id,
        )
        for r in recs:
            items.append(
                HistoriqueReparationOut(
                    kind="RECLAMATION",
                    id=r["id"],
                    date_ref=r["date_creation"],
                    statut=r["statut"],
                    libelle=f"Réclamation {r['reference']} ({r['priorite']})",
                    detail=r["description"],
                    reclamation_id=r["id"],
                )
            )
        visites = await conn.fetch(
            """
            SELECT v.id, v.date_visite, v.commentaire
            FROM visite_equipement v
            JOIN affectation_equipement ae ON ae.id = v.affectation_id
            WHERE ae.refrigerateur_id = $1
            ORDER BY v.date_visite DESC
            LIMIT 50
            """,
            frigo_id,
        )
        for r in visites:
            items.append(
                HistoriqueReparationOut(
                    kind="VISITE",
                    id=r["id"],
                    date_ref=r["date_visite"],
                    statut=None,
                    libelle="Visite terrain",
                    detail=r["commentaire"],
                )
            )

    def _sort_key(x: HistoriqueReparationOut):
        d = x.date_ref
        if d is None:
            return ""
        return str(d)

    items.sort(key=_sort_key, reverse=True)
    return items


@router.get("/refrigerateurs/{frigo_id}/qr.png")
async def qr_png(frigo_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]):
    import io

    import qrcode

    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        serie = await conn.fetchval(
            "SELECT numero_serie FROM refrigerateur WHERE id = $1", frigo_id
        )
    if serie is None:
        raise HTTPException(404, "Réfrigérateur introuvable")
    img = qrcode.make(_qr_payload(serie))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return Response(content=buf.getvalue(), media_type="image/png")


@router.post("/refrigerateurs", response_model=RefrigerateurOut, status_code=201)
async def create_refrigerateur(
    body: RefrigerateurCreate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    rid = body.id or uuid4()
    gros_id = user.revendeur_gros_id if user.est_gros else body.revendeur_gros_id
    if user.est_gros and gros_id is None:
        raise HTTPException(400, "revendeur_gros_id manquant pour le profil gros")
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            """
            INSERT INTO refrigerateur
              (id, numero_serie, modele_id, date_acquisition, etat, revendeur_gros_id)
            VALUES ($1,$2,$3,$4,$5,$6)
            RETURNING id, numero_serie, modele_id, date_acquisition, etat, updated_at, version,
                      revendeur_gros_id
            """,
            rid,
            body.numero_serie,
            body.modele_id,
            body.date_acquisition,
            body.etat,
            gros_id,
        )
    return RefrigerateurOut(**dict(row), qr_payload=_qr_payload(row["numero_serie"]))


@router.patch("/refrigerateurs/{frigo_id}", response_model=RefrigerateurOut)
async def update_refrigerateur(
    frigo_id: UUID,
    body: RefrigerateurUpdate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version FROM refrigerateur WHERE id = $1", frigo_id
        )
        if cur is None:
            raise HTTPException(404, "Réfrigérateur introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        fields, args, n = [], [frigo_id], 2
        for col, val in [
            ("etat", body.etat),
            ("date_acquisition", body.date_acquisition),
            ("modele_id", body.modele_id),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        row = await conn.fetchrow(
            f"""
            UPDATE refrigerateur SET {', '.join(fields)} WHERE id = $1
            RETURNING id, numero_serie, modele_id, date_acquisition, etat, updated_at, version,
                      revendeur_gros_id
            """,
            *args,
        )
    return RefrigerateurOut(**dict(row), qr_payload=_qr_payload(row["numero_serie"]))


@router.delete("/refrigerateurs/{frigo_id}", status_code=204)
async def delete_refrigerateur(
    frigo_id: UUID,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        active = await conn.fetchval(
            """
            SELECT 1 FROM affectation_equipement
            WHERE refrigerateur_id = $1 AND periode @> CURRENT_DATE
            """,
            frigo_id,
        )
        if active:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                "Frigo encore affecté — clôturez l'affectation d'abord",
            )
        try:
            row = await conn.fetchrow(
                "DELETE FROM refrigerateur WHERE id = $1 RETURNING id", frigo_id
            )
        except Exception as exc:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                f"Suppression impossible (historique lié) : {exc}",
            ) from exc
        if row is None:
            raise HTTPException(404, "Réfrigérateur introuvable")


@router.get("/affectations", response_model=list[AffectationOut])
async def list_affectations(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actives: bool = True,
):
    clauses = []
    args: list = []
    if actives:
        clauses.append("periode @> CURRENT_DATE")
    if user.est_detaille and user.revendeur_detaille_id:
        clauses.append(
            """point_vente_id IN (
                SELECT id FROM point_vente WHERE revendeur_detaille_id = $1
            )"""
        )
        args.append(user.revendeur_detaille_id)
    where = ("WHERE " + " AND ".join(clauses)) if clauses else ""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            f"""
            SELECT id, refrigerateur_id, point_vente_id, periode, updated_at, version
            FROM affectation_equipement {where}
            ORDER BY lower(periode) DESC
            """,
            *args,
        )
    return [_aff_row(r) for r in rows]


@router.post("/affectations", response_model=AffectationOut, status_code=201)
async def create_affectation(
    body: AffectationCreate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    aid = body.id or uuid4()
    debut = body.date_debut or date.today()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO affectation_equipement
                  (id, refrigerateur_id, point_vente_id, periode)
                VALUES ($1, $2, $3, daterange($4, NULL, '[)'))
                RETURNING id, refrigerateur_id, point_vente_id, periode, updated_at, version
                """,
                aid,
                body.refrigerateur_id,
                body.point_vente_id,
                debut,
            )
        except Exception as exc:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                detail=f"Affectation impossible : {exc}",
            ) from exc
    return _aff_row(row)


@router.post("/affectations/{aff_id}/cloturer", response_model=AffectationOut)
async def cloturer_affectation(
    aff_id: UUID,
    body: AffectationCloture,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version, periode FROM affectation_equipement WHERE id = $1", aff_id
        )
        if cur is None:
            raise HTTPException(404, "Affectation introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        row = await conn.fetchrow(
            """
            UPDATE affectation_equipement
            SET periode = daterange(lower(periode), $2, '[)')
            WHERE id = $1
            RETURNING id, refrigerateur_id, point_vente_id, periode, updated_at, version
            """,
            aff_id,
            body.date_fin,
        )
    return _aff_row(row)


@router.delete("/affectations/{aff_id}", status_code=204)
async def delete_affectation(
    aff_id: UUID,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    """Supprime une affectation sans historique terrain ; sinon clôturer."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                "DELETE FROM affectation_equipement WHERE id = $1 RETURNING id", aff_id
            )
        except Exception as exc:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                f"Suppression impossible — clôturez plutôt : {exc}",
            ) from exc
        if row is None:
            raise HTTPException(404, "Affectation introuvable")
