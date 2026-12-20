from __future__ import annotations

from datetime import date
from typing import Annotated, Any
from urllib.parse import quote
from uuid import UUID, uuid4

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status

from ..config import get_settings
from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_gros, require_write_parc
from ..write_errors import http_from_postgres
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

_AFF_COLS = """id, refrigerateur_id, point_vente_id, periode, updated_at, version,
               confirme_le, confirme_par, execute_le, execute_par"""

router = APIRouter(tags=["parc"])

# Frigo + modèle + PdV courant + géo (zone via zone_de_ville)
_FRIGO_SELECT = """
SELECT r.id, r.numero_serie, r.modele_id, r.date_acquisition, r.etat,
       r.updated_at, r.version, r.revendeur_gros_id,
       COALESCE(r.volume_litres, m.volume_litres) AS volume_litres,
       m.marque, m.modele,
       ae.point_vente_id,
       pv.ville_id,
       v.delegation_id,
       d.gouvernorat_id,
       (
         SELECT avz.zone_id
         FROM affectation_ville_zone avz
         WHERE avz.ville_id = pv.ville_id
           AND avz.periode @> CURRENT_DATE
         ORDER BY lower(avz.periode) DESC
         LIMIT 1
       ) AS zone_id
FROM refrigerateur r
LEFT JOIN modele_refrigerateur m ON m.id = r.modele_id
LEFT JOIN affectation_equipement ae
  ON ae.refrigerateur_id = r.id AND ae.periode @> CURRENT_DATE
LEFT JOIN point_vente pv ON pv.id = ae.point_vente_id
LEFT JOIN ville v ON v.id = pv.ville_id
LEFT JOIN delegation d ON d.id = v.delegation_id
"""


def _public_web_base(request: Request | None = None) -> str:
    """URL web pour deep-link QR.

    Préfère WEB_PUBLIC_URL. Si elle pointe encore vers localhost et que la
    requête arrive via un reverse-proxy (Host public), on dérive l’URL web.
    On ignore un Host d’API directe (ex. :8001) pour ne pas encoder le mauvais port.
    """
    configured = get_settings().web_public_url.rstrip("/")
    local = "localhost" in configured or "127.0.0.1" in configured
    if request is not None and local:
        host = (
            request.headers.get("x-forwarded-host")
            or request.headers.get("host")
            or ""
        )
        host_l = host.lower()
        api_like = (
            not host
            or ":8001" in host_l
            or host_l.startswith("127.0.0.1")
            or host_l.startswith("localhost")
        )
        if not api_like:
            proto = request.headers.get("x-forwarded-proto") or request.url.scheme
            return f"{proto}://{host}".rstrip("/")
    return configured


def _qr_payload(numero_serie: str, request: Request | None = None) -> str:
    """Lien web scannable → ouvre la fiche conservateur (après connexion)."""
    base = _public_web_base(request)
    return f"{base}/q/frigo/{quote(str(numero_serie), safe='')}"


async def volume_pour_modele(conn, modele_id: UUID, volume_litres: int | None) -> int:
    """Capacité de l'appareil, bornée par la plage de la famille."""
    modele = await conn.fetchrow(
        """
        SELECT volume_litres,
               COALESCE(volume_min_litres, volume_litres) AS vmin,
               COALESCE(volume_max_litres, volume_litres) AS vmax
        FROM modele_refrigerateur
        WHERE id = $1
        """,
        modele_id,
    )
    if modele is None:
        raise HTTPException(400, "Modèle introuvable")
    volume = modele["volume_litres"] if volume_litres is None else volume_litres
    if volume < modele["vmin"] or volume > modele["vmax"]:
        raise HTTPException(
            400,
            f"La capacité doit être entre {modele['vmin']} et {modele['vmax']} L",
        )
    return volume


def _frigo_out(row: Any, request: Request | None = None) -> RefrigerateurOut:
    data = dict(row)
    return RefrigerateurOut(
        **data, qr_payload=_qr_payload(data["numero_serie"], request)
    )


def _aff_row(row) -> AffectationOut:
    data = dict(row)
    periode = data["periode"]
    debut = periode.lower if hasattr(periode, "lower") else periode[0]
    fin = None
    if hasattr(periode, "upper") and not periode.upper_inf:
        fin = periode.upper
    return AffectationOut(
        id=data["id"],
        refrigerateur_id=data["refrigerateur_id"],
        point_vente_id=data["point_vente_id"],
        periode_debut=debut,
        periode_fin=fin,
        updated_at=data["updated_at"],
        version=data["version"],
        confirme_le=data.get("confirme_le"),
        confirme_par=data.get("confirme_par"),
        execute_le=data.get("execute_le"),
        execute_par=data.get("execute_par"),
    )


@router.get("/modeles-refrigerateur", response_model=list[ModeleRefrigerateurOut])
async def list_modeles(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, marque, modele, volume_litres,
                   volume_min_litres, volume_max_litres, catalogue
            FROM modele_refrigerateur
            ORDER BY catalogue DESC, marque, modele
            """
        )
    return [ModeleRefrigerateurOut(**dict(r)) for r in rows]


@router.get("/refrigerateurs", response_model=list[RefrigerateurOut])
async def list_refrigerateurs(
    request: Request,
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
        add(
            """(
              SELECT avz.zone_id FROM affectation_ville_zone avz
              WHERE avz.ville_id = pv.ville_id AND avz.periode @> CURRENT_DATE
              ORDER BY lower(avz.periode) DESC
              LIMIT 1
            ) = ?""",
            zone_id,
        )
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
    return [_frigo_out(r, request) for r in rows]


@router.get("/refrigerateurs/{frigo_id}", response_model=RefrigerateurOut)
async def get_refrigerateur(
    frigo_id: UUID,
    request: Request,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(_FRIGO_SELECT + " WHERE r.id = $1", frigo_id)
    if row is None:
        raise HTTPException(404, "Réfrigérateur introuvable")
    return _frigo_out(row, request)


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
async def qr_png(
    frigo_id: UUID,
    request: Request,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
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
    img = qrcode.make(_qr_payload(serie, request))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return Response(content=buf.getvalue(), media_type="image/png")


@router.post("/refrigerateurs", response_model=RefrigerateurOut, status_code=201)
async def create_refrigerateur(
    body: RefrigerateurCreate,
    user: Annotated[CurrentUser, Depends(require_write_parc)],
):
    rid = body.id or uuid4()
    gros_id = user.revendeur_gros_id if user.est_gros else body.revendeur_gros_id
    if gros_id is None:
        raise HTTPException(
            400,
            "revendeur_gros_id requis (sélectionner le revendeur gros pour ce conservateur)",
        )
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        volume = await volume_pour_modele(conn, body.modele_id, body.volume_litres)
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO refrigerateur
                  (id, numero_serie, modele_id, volume_litres, date_acquisition, etat, revendeur_gros_id)
                VALUES ($1,$2,$3,$4,$5,$6,$7)
                RETURNING id, numero_serie, modele_id, date_acquisition, etat, updated_at, version,
                          revendeur_gros_id
                """,
                rid,
                body.numero_serie,
                body.modele_id,
                volume,
                body.date_acquisition,
                body.etat,
                gros_id,
            )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Création du conservateur") from exc
        if row is None:
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "Création refusée : hors de votre périmètre réseau",
            )
        full = await conn.fetchrow(_FRIGO_SELECT + " WHERE r.id = $1", rid)
    if full is not None:
        return _frigo_out(full, request=None)
    return RefrigerateurOut(**dict(row), qr_payload=_qr_payload(row["numero_serie"]))


@router.patch("/refrigerateurs/{frigo_id}", response_model=RefrigerateurOut)
async def update_refrigerateur(
    frigo_id: UUID,
    body: RefrigerateurUpdate,
    user: Annotated[CurrentUser, Depends(require_write_parc)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version, revendeur_gros_id FROM refrigerateur WHERE id = $1",
            frigo_id,
        )
        if cur is None:
            raise HTTPException(404, "Réfrigérateur introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        fields, args, n = [], [frigo_id], 2
        modele_id = body.modele_id
        if modele_id is None and body.volume_litres is not None:
            modele_id = await conn.fetchval(
                "SELECT modele_id FROM refrigerateur WHERE id = $1", frigo_id
            )
        if body.volume_litres is not None or body.modele_id is not None:
            volume = await volume_pour_modele(
                conn,
                modele_id or body.modele_id,
                body.volume_litres,
            )
            fields.append(f"volume_litres = ${n}")
            args.append(volume)
            n += 1
        for col, val in [
            ("etat", body.etat),
            ("date_acquisition", body.date_acquisition),
            ("modele_id", body.modele_id),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        # Visible via une affectation, mais pas encore rattaché : le WITH CHECK
        # RLS exige revendeur_gros_id = app_gros_id(), sinon Postgres lève
        # « new row violates row-level security policy » (HTTP 500).
        if (
            user.est_gros
            and user.revendeur_gros_id is not None
            and cur["revendeur_gros_id"] is None
        ):
            fields.append(f"revendeur_gros_id = ${n}")
            args.append(user.revendeur_gros_id)
            n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        try:
            row = await conn.fetchrow(
                f"""
                UPDATE refrigerateur SET {', '.join(fields)} WHERE id = $1
                RETURNING id, numero_serie, modele_id, date_acquisition, etat,
                          updated_at, version, revendeur_gros_id
                """,
                *args,
            )
        except asyncpg.InsufficientPrivilegeError as exc:
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "Modification refusée : ce conservateur n'est pas rattaché à votre réseau.",
            ) from exc
        except asyncpg.PostgresError as exc:
            raise HTTPException(400, f"Mise à jour impossible : {exc}") from exc
        if row is None:
            raise HTTPException(
                status.HTTP_403_FORBIDDEN,
                "Modification refusée : ce conservateur sort de votre périmètre.",
            )
        full = await conn.fetchrow(_FRIGO_SELECT + " WHERE r.id = $1", frigo_id)
    if full is not None:
        return _frigo_out(full)
    return RefrigerateurOut(**dict(row), qr_payload=_qr_payload(row["numero_serie"]))


@router.delete("/refrigerateurs/{frigo_id}", status_code=204)
async def delete_refrigerateur(
    frigo_id: UUID,
    user: Annotated[CurrentUser, Depends(require_write_parc)],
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
                "Conservateur encore affecté — clôturez l'affectation d'abord",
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
            SELECT {_AFF_COLS}
            FROM affectation_equipement {where}
            ORDER BY lower(periode) DESC
            """,
            *args,
        )
    return [_aff_row(r) for r in rows]


@router.post("/affectations", response_model=AffectationOut, status_code=201)
async def create_affectation(
    body: AffectationCreate,
    user: Annotated[CurrentUser, Depends(require_write_parc)],
):
    """Société : affectation proposée (à confirmer/exécuter par le gros).
    Gros : affectation créée déjà confirmée et exécutée."""
    aid = body.id or uuid4()
    debut = body.date_debut or date.today()
    # Gros qui crée = livraison prise en charge immédiatement
    auto_livraison = user.est_gros
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            if auto_livraison:
                row = await conn.fetchrow(
                    f"""
                    INSERT INTO affectation_equipement
                      (id, refrigerateur_id, point_vente_id, periode,
                       confirme_le, confirme_par, execute_le, execute_par)
                    VALUES ($1, $2, $3, daterange($4, NULL, '[)'),
                            now(), $5, now(), $5)
                    RETURNING {_AFF_COLS}
                    """,
                    aid,
                    body.refrigerateur_id,
                    body.point_vente_id,
                    debut,
                    user.id,
                )
            else:
                row = await conn.fetchrow(
                    f"""
                    INSERT INTO affectation_equipement
                      (id, refrigerateur_id, point_vente_id, periode)
                    VALUES ($1, $2, $3, daterange($4, NULL, '[)'))
                    RETURNING {_AFF_COLS}
                    """,
                    aid,
                    body.refrigerateur_id,
                    body.point_vente_id,
                    debut,
                )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Affectation") from exc
        except Exception as exc:
            raise HTTPException(
                status.HTTP_409_CONFLICT,
                detail=f"Affectation impossible : {exc}",
            ) from exc
    if row is None:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "Affectation refusée : hors de votre périmètre réseau",
        )
    return _aff_row(row)


@router.post("/affectations/{aff_id}/confirmer", response_model=AffectationOut)
async def confirmer_affectation(
    aff_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros)],
):
    """Gros : confirme la livraison proposée par la société."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                f"SELECT {_AFF_COLS} FROM confirmer_affectation_livraison($1)",
                aff_id,
            )
        except Exception as exc:
            msg = str(exc)
            if "introuvable" in msg.lower():
                raise HTTPException(404, "Affectation introuvable") from exc
            if "déjà confirmée" in msg.lower():
                raise HTTPException(400, "Affectation déjà confirmée") from exc
            if "périmètre" in msg.lower() or "42501" in msg:
                raise HTTPException(403, "Affectation hors périmètre") from exc
            raise HTTPException(400, f"Confirmation impossible : {exc}") from exc
    return _aff_row(row)


@router.post("/affectations/{aff_id}/executer", response_model=AffectationOut)
async def executer_affectation(
    aff_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros)],
):
    """Gros : marque la livraison comme exécutée (confirme aussi si besoin)."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                f"SELECT {_AFF_COLS} FROM executer_affectation_livraison($1)",
                aff_id,
            )
        except Exception as exc:
            msg = str(exc)
            if "introuvable" in msg.lower():
                raise HTTPException(404, "Affectation introuvable") from exc
            if "déjà exécutée" in msg.lower():
                raise HTTPException(400, "Affectation déjà exécutée") from exc
            if "périmètre" in msg.lower() or "42501" in msg:
                raise HTTPException(403, "Affectation hors périmètre") from exc
            raise HTTPException(400, f"Exécution impossible : {exc}") from exc
    return _aff_row(row)


@router.post("/affectations/{aff_id}/cloturer", response_model=AffectationOut)
async def cloturer_affectation(
    aff_id: UUID,
    body: AffectationCloture,
    user: Annotated[CurrentUser, Depends(require_write_parc)],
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
            f"""
            UPDATE affectation_equipement
            SET periode = daterange(lower(periode), $2, '[)')
            WHERE id = $1
            RETURNING {_AFF_COLS}
            """,
            aff_id,
            body.date_fin,
        )
    return _aff_row(row)


@router.delete("/affectations/{aff_id}", status_code=204)
async def delete_affectation(
    aff_id: UUID,
    user: Annotated[CurrentUser, Depends(require_write_parc)],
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
