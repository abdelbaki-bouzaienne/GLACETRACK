from __future__ import annotations

from typing import Annotated

from fastapi import APIRouter, Depends

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user
from ..schemas import CartePointOut

router = APIRouter(prefix="/carte", tags=["carte"])


@router.get("/parc", response_model=list[CartePointOut])
async def carte_parc(user: Annotated[CurrentUser, Depends(get_current_user)]):
    """Positions du parc : point de vente actuel de chaque réfrigérateur affecté."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT r.id AS refrigerateur_id, r.numero_serie, r.etat,
                   pv.id AS point_vente_id, pv.code AS point_vente_code, pv.nom AS point_vente_nom,
                   ST_X(pv.geom::geometry) AS lon, ST_Y(pv.geom::geometry) AS lat,
                   m.marque, m.modele, m.volume_litres
            FROM affectation_equipement ae
            JOIN refrigerateur r ON r.id = ae.refrigerateur_id
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            JOIN modele_refrigerateur m ON m.id = r.modele_id
            WHERE ae.periode @> CURRENT_DATE
              AND pv.geom IS NOT NULL
            ORDER BY r.numero_serie
            """
        )
    return [
        CartePointOut(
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
        )
        for r in rows
    ]
