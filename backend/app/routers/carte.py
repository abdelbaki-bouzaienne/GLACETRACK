from __future__ import annotations

from collections import defaultdict
from typing import Annotated, Any
from uuid import UUID

from fastapi import APIRouter, Depends

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user
from ..schemas import CarteFrigoOut, CartePointOut, CartePointVenteOut

router = APIRouter(prefix="/carte", tags=["carte"])

PARC_SQL = """
SELECT r.id AS refrigerateur_id, r.numero_serie, r.etat,
       pv.id AS point_vente_id, pv.code AS point_vente_code, pv.nom AS point_vente_nom,
       pv.type_point_vente, pv.adresse, pv.telephone AS point_vente_telephone,
       ae.id AS affectation_id,
       ST_X(pv.geom::geometry) AS lon, ST_Y(pv.geom::geometry) AS lat,
       m.marque, m.modele, COALESCE(r.volume_litres, m.volume_litres) AS volume_litres,
       v.id AS ville_id, v.nom AS ville_nom,
       z.id AS zone_id, z.code AS zone_code, z.nom AS zone_nom,
       rg.id AS revendeur_gros_id, rg.code AS revendeur_gros_code,
       rg.raison_sociale AS revendeur_gros_nom,
       rd.id AS revendeur_detaille_id, rd.raison_sociale AS revendeur_detaille_nom,
       rd.telephone AS detaille_telephone, rd.responsable AS detaille_responsable
FROM affectation_equipement ae
JOIN refrigerateur r ON r.id = ae.refrigerateur_id
JOIN point_vente pv ON pv.id = ae.point_vente_id
JOIN modele_refrigerateur m ON m.id = r.modele_id
JOIN ville v ON v.id = pv.ville_id
LEFT JOIN affectation_ville_zone avz
       ON avz.ville_id = v.id AND avz.periode @> CURRENT_DATE
LEFT JOIN zone z ON z.id = avz.zone_id
LEFT JOIN affectation_zone_gros azg
       ON azg.zone_id = avz.zone_id AND azg.periode @> CURRENT_DATE
LEFT JOIN revendeur_gros rg ON rg.id = azg.revendeur_gros_id
LEFT JOIN revendeur_detaille rd ON rd.id = pv.revendeur_detaille_id
WHERE ae.periode @> CURRENT_DATE
  AND pv.geom IS NOT NULL
ORDER BY pv.code, r.numero_serie
"""


def _row_point(r: Any) -> CartePointOut:
    return CartePointOut(
        refrigerateur_id=r["refrigerateur_id"],
        numero_serie=r["numero_serie"],
        etat=r["etat"],
        point_vente_id=r["point_vente_id"],
        point_vente_code=r["point_vente_code"],
        point_vente_nom=r["point_vente_nom"],
        lon=float(r["lon"]),
        lat=float(r["lat"]),
        marque=r["marque"],
        modele=r["modele"],
        volume_litres=r["volume_litres"],
        zone_id=r["zone_id"],
        zone_code=r["zone_code"],
        zone_nom=r["zone_nom"],
        ville_id=r["ville_id"],
        ville_nom=r["ville_nom"],
        revendeur_gros_id=r["revendeur_gros_id"],
        revendeur_gros_code=r["revendeur_gros_code"],
        revendeur_gros_nom=r["revendeur_gros_nom"],
        revendeur_detaille_id=r["revendeur_detaille_id"],
        revendeur_detaille_nom=r["revendeur_detaille_nom"],
    )


@router.get("/parc", response_model=list[CartePointOut])
async def carte_parc(user: Annotated[CurrentUser, Depends(get_current_user)]):
    """Positions du parc : un point par réfrigérateur affecté (enrichi zone/ville/revendeur)."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(PARC_SQL)
    points = [_row_point(r) for r in rows]
    if user.est_detaille and user.revendeur_detaille_id:
        did = user.revendeur_detaille_id
        points = [p for p in points if p.revendeur_detaille_id == did]
    return points


@router.get("/points-vente", response_model=list[CartePointVenteOut])
async def carte_points_vente(user: Annotated[CurrentUser, Depends(get_current_user)]):
    """Points de vente avec compteurs d'état du parc (agrégation pour la carte)."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(PARC_SQL)

    if user.est_detaille and user.revendeur_detaille_id:
        did = user.revendeur_detaille_id
        rows = [r for r in rows if r["revendeur_detaille_id"] == did]

    by_pv: dict[UUID, list[Any]] = defaultdict(list)
    for r in rows:
        by_pv[r["point_vente_id"]].append(r)

    out: list[CartePointVenteOut] = []
    for pv_id, frigos in by_pv.items():
        head = frigos[0]
        nb_ok = sum(1 for f in frigos if f["etat"] == "FONCTIONNEL")
        nb_maint = sum(1 for f in frigos if f["etat"] == "EN_MAINTENANCE")
        nb_panne = sum(
            1 for f in frigos if f["etat"] in ("EN_PANNE", "HORS_SERVICE")
        )
        out.append(
            CartePointVenteOut(
                point_vente_id=pv_id,
                code=head["point_vente_code"],
                nom=head["point_vente_nom"],
                type_point_vente=head["type_point_vente"],
                adresse=head["adresse"],
                telephone=head["point_vente_telephone"] or head["detaille_telephone"],
                responsable=head["detaille_responsable"],
                lon=float(head["lon"]),
                lat=float(head["lat"]),
                zone_id=head["zone_id"],
                zone_code=head["zone_code"],
                zone_nom=head["zone_nom"],
                ville_id=head["ville_id"],
                ville_nom=head["ville_nom"],
                revendeur_gros_id=head["revendeur_gros_id"],
                revendeur_gros_code=head["revendeur_gros_code"],
                revendeur_gros_nom=head["revendeur_gros_nom"],
                revendeur_detaille_id=head["revendeur_detaille_id"],
                revendeur_detaille_nom=head["revendeur_detaille_nom"],
                nb_fonctionnel=nb_ok,
                nb_maintenance=nb_maint,
                nb_panne=nb_panne,
                nb_total=len(frigos),
                refrigerateurs=[
                    CarteFrigoOut(
                        refrigerateur_id=f["refrigerateur_id"],
                        numero_serie=f["numero_serie"],
                        etat=f["etat"],
                        marque=f["marque"],
                        modele=f["modele"],
                        volume_litres=f["volume_litres"],
                        affectation_id=f["affectation_id"],
                    )
                    for f in frigos
                ],
            )
        )
    out.sort(key=lambda x: x.code)
    return out
