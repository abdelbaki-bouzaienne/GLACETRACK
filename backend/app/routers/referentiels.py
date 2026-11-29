from __future__ import annotations

from datetime import date
from typing import Annotated
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, status

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_gros_or_societe, require_societe
from ..schemas import (
    DelegationOut,
    GouvernoratOut,
    PointVenteCreate,
    PointVenteOut,
    PointVenteUpdate,
    RevendeurDetailleCreate,
    RevendeurDetailleOut,
    RevendeurDetailleUpdate,
    RevendeurGrosCreate,
    RevendeurGrosOut,
    RevendeurGrosUpdate,
    VilleCreate,
    VilleOut,
    ZoneCreate,
    ZoneOut,
)

router = APIRouter(tags=["referentiels"])


def _pool(user: CurrentUser):
    return pool_for_profil(user.profil)


def _pv_row(row) -> PointVenteOut:
    pos = None
    if row["lon"] is not None and row["lat"] is not None:
        from ..schemas import GeoPoint

        pos = GeoPoint(lon=float(row["lon"]), lat=float(row["lat"]))
    return PointVenteOut(
        id=row["id"],
        code=row["code"],
        nom=row["nom"],
        type_point_vente=row["type_point_vente"],
        adresse=row["adresse"],
        ville_id=row["ville_id"],
        revendeur_detaille_id=row["revendeur_detaille_id"],
        telephone=row["telephone"],
        email=row["email"],
        superficie=float(row["superficie"]) if row["superficie"] is not None else None,
        actif=row["actif"],
        position=pos,
        updated_at=row["updated_at"],
        version=row["version"],
    )


PV_SELECT = """
SELECT id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
       telephone, email, superficie, actif, updated_at, version,
       ST_X(geom::geometry) AS lon, ST_Y(geom::geometry) AS lat
FROM point_vente
"""


@router.get("/zones", response_model=list[ZoneOut])
async def list_zones(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch("SELECT id, code, nom, description, actif FROM zone ORDER BY code")
    return [ZoneOut(**dict(r)) for r in rows]


@router.post("/zones", response_model=ZoneOut, status_code=201)
async def create_zone(
    body: ZoneCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        row = await conn.fetchrow(
            """
            INSERT INTO zone (code, nom, description)
            VALUES ($1, $2, $3)
            RETURNING id, code, nom, description, actif
            """,
            body.code,
            body.nom,
            body.description,
        )
    return ZoneOut(**dict(row))


@router.get("/gouvernorats", response_model=list[GouvernoratOut])
async def list_gouvernorats(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch("SELECT id, code, nom FROM gouvernorat ORDER BY code")
    return [GouvernoratOut(**dict(r)) for r in rows]


@router.get("/delegations", response_model=list[DelegationOut])
async def list_delegations(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(
            "SELECT id, code, nom, gouvernorat_id FROM delegation ORDER BY code"
        )
    return [DelegationOut(**dict(r)) for r in rows]


@router.get("/villes", response_model=list[VilleOut])
async def list_villes(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT v.id, v.code, v.nom, v.delegation_id,
                   zone_de_ville(v.id) AS zone_id
            FROM ville v ORDER BY v.code
            """
        )
    return [VilleOut(**dict(r)) for r in rows]


@router.post("/villes", response_model=VilleOut, status_code=201)
async def create_ville(
    body: VilleCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    debut = body.date_debut or date.today()
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        vid = await conn.fetchval(
            "SELECT creer_ville($1, $2, $3, $4, $5, $6)",
            body.code,
            body.nom,
            body.delegation_id,
            body.zone_id,
            debut,
            body.motif,
        )
        row = await conn.fetchrow(
            """
            SELECT v.id, v.code, v.nom, v.delegation_id, zone_de_ville(v.id) AS zone_id
            FROM ville v WHERE v.id = $1
            """,
            vid,
        )
    return VilleOut(**dict(row))


@router.get("/revendeurs-gros", response_model=list[RevendeurGrosOut])
async def list_revendeurs_gros(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, code, raison_sociale, matricule_fiscal, adresse, telephone, email, actif
            FROM revendeur_gros ORDER BY code
            """
        )
    return [RevendeurGrosOut(**dict(r)) for r in rows]


@router.post("/revendeurs-gros", response_model=RevendeurGrosOut, status_code=201)
async def create_revendeur_gros(
    body: RevendeurGrosCreate, user: Annotated[CurrentUser, Depends(require_societe)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        row = await conn.fetchrow(
            """
            INSERT INTO revendeur_gros
              (code, raison_sociale, matricule_fiscal, adresse, telephone, email)
            VALUES ($1,$2,$3,$4,$5,$6)
            RETURNING id, code, raison_sociale, matricule_fiscal, adresse, telephone, email, actif
            """,
            body.code,
            body.raison_sociale,
            body.matricule_fiscal,
            body.adresse,
            body.telephone,
            body.email,
        )
    return RevendeurGrosOut(**dict(row))


@router.patch("/revendeurs-gros/{gros_id}", response_model=RevendeurGrosOut)
async def update_revendeur_gros(
    gros_id: UUID,
    body: RevendeurGrosUpdate,
    user: Annotated[CurrentUser, Depends(require_societe)],
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        cur = await conn.fetchrow("SELECT id FROM revendeur_gros WHERE id = $1", gros_id)
        if cur is None:
            raise HTTPException(404, "Revendeur gros introuvable")
        fields, args, n = [], [gros_id], 2
        for col, val in [
            ("raison_sociale", body.raison_sociale),
            ("matricule_fiscal", body.matricule_fiscal),
            ("adresse", body.adresse),
            ("telephone", body.telephone),
            ("email", body.email),
            ("actif", body.actif),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        await conn.execute(
            f"UPDATE revendeur_gros SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(
            """
            SELECT id, code, raison_sociale, matricule_fiscal, adresse, telephone, email, actif
            FROM revendeur_gros WHERE id = $1
            """,
            gros_id,
        )
    return RevendeurGrosOut(**dict(row))


@router.delete("/revendeurs-gros/{gros_id}", status_code=204)
async def delete_revendeur_gros(
    gros_id: UUID, user: Annotated[CurrentUser, Depends(require_societe)]
):
    """Suppression logique (actif=false) pour conserver l'historique réseau."""
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        row = await conn.fetchrow(
            "UPDATE revendeur_gros SET actif = FALSE WHERE id = $1 RETURNING id",
            gros_id,
        )
        if row is None:
            raise HTTPException(404, "Revendeur gros introuvable")


@router.get("/revendeurs-detailles", response_model=list[RevendeurDetailleOut])
async def list_revendeurs_detailles(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, code, raison_sociale, responsable, adresse, telephone, email, actif,
                   revendeur_gros_id
            FROM revendeur_detaille ORDER BY code
            """
        )
    return [RevendeurDetailleOut(**dict(r)) for r in rows]


@router.post("/revendeurs-detailles", response_model=RevendeurDetailleOut, status_code=201)
async def create_revendeur_detaille(
    body: RevendeurDetailleCreate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    gros_id = user.revendeur_gros_id if user.est_gros else body.revendeur_gros_id
    if user.est_gros and gros_id is None:
        raise HTTPException(400, "revendeur_gros_id manquant pour le profil gros")
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(
            """
            INSERT INTO revendeur_detaille
              (code, raison_sociale, responsable, adresse, telephone, email, revendeur_gros_id)
            VALUES ($1,$2,$3,$4,$5,$6,$7)
            RETURNING id, code, raison_sociale, responsable, adresse, telephone, email, actif,
                      revendeur_gros_id
            """,
            body.code,
            body.raison_sociale,
            body.responsable,
            body.adresse,
            body.telephone,
            body.email,
            gros_id,
        )
    return RevendeurDetailleOut(**dict(row))


@router.patch("/revendeurs-detailles/{client_id}", response_model=RevendeurDetailleOut)
async def update_revendeur_detaille(
    client_id: UUID,
    body: RevendeurDetailleUpdate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT id FROM revendeur_detaille WHERE id = $1", client_id
        )
        if cur is None:
            raise HTTPException(404, "Client introuvable")
        fields, args, n = [], [client_id], 2
        for col, val in [
            ("raison_sociale", body.raison_sociale),
            ("responsable", body.responsable),
            ("adresse", body.adresse),
            ("telephone", body.telephone),
            ("email", body.email),
            ("actif", body.actif),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        await conn.execute(
            f"UPDATE revendeur_detaille SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(
            """
            SELECT id, code, raison_sociale, responsable, adresse, telephone, email, actif,
                   revendeur_gros_id
            FROM revendeur_detaille WHERE id = $1
            """,
            client_id,
        )
    return RevendeurDetailleOut(**dict(row))


@router.delete("/revendeurs-detailles/{client_id}", status_code=204)
async def delete_revendeur_detaille(
    client_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(
            "UPDATE revendeur_detaille SET actif = FALSE WHERE id = $1 RETURNING id",
            client_id,
        )
        if row is None:
            raise HTTPException(404, "Client introuvable")


@router.get("/points-vente", response_model=list[PointVenteOut])
async def list_points_vente(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        if user.est_detaille and user.revendeur_detaille_id:
            rows = await conn.fetch(
                PV_SELECT + " WHERE revendeur_detaille_id = $1 ORDER BY code",
                user.revendeur_detaille_id,
            )
        else:
            rows = await conn.fetch(PV_SELECT + " ORDER BY code")
    return [_pv_row(r) for r in rows]


@router.get("/points-vente/{pv_id}", response_model=PointVenteOut)
async def get_point_vente(
    pv_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(PV_SELECT + " WHERE id = $1", pv_id)
    if row is None:
        raise HTTPException(404, "Point de vente introuvable")
    return _pv_row(row)


@router.post("/points-vente", response_model=PointVenteOut, status_code=201)
async def create_point_vente(
    body: PointVenteCreate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    pv_id = body.id or uuid4()
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        if body.position:
            await conn.execute(
                """
                INSERT INTO point_vente
                  (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
                   telephone, email, superficie, geom)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,
                        ST_SetSRID(ST_MakePoint($11,$12),4326)::geography)
                """,
                pv_id,
                body.code,
                body.nom,
                body.type_point_vente,
                body.adresse,
                body.ville_id,
                body.revendeur_detaille_id,
                body.telephone,
                body.email,
                body.superficie,
                body.position.lon,
                body.position.lat,
            )
        else:
            await conn.execute(
                """
                INSERT INTO point_vente
                  (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
                   telephone, email, superficie)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
                """,
                pv_id,
                body.code,
                body.nom,
                body.type_point_vente,
                body.adresse,
                body.ville_id,
                body.revendeur_detaille_id,
                body.telephone,
                body.email,
                body.superficie,
            )
        row = await conn.fetchrow(PV_SELECT + " WHERE id = $1", pv_id)
    return _pv_row(row)


@router.patch("/points-vente/{pv_id}", response_model=PointVenteOut)
async def update_point_vente(
    pv_id: UUID,
    body: PointVenteUpdate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version FROM point_vente WHERE id = $1", pv_id
        )
        if cur is None:
            raise HTTPException(404, "Point de vente introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")

        fields = []
        args: list = [pv_id]
        n = 2
        mapping = {
            "nom": body.nom,
            "adresse": body.adresse,
            "telephone": body.telephone,
            "email": body.email,
            "superficie": body.superficie,
            "actif": body.actif,
        }
        for col, val in mapping.items():
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if body.position is not None:
            fields.append(f"geom = ST_SetSRID(ST_MakePoint(${n}, ${n+1}), 4326)::geography")
            args.extend([body.position.lon, body.position.lat])
            n += 2
        if not fields:
            raise HTTPException(400, "Aucune modification")
        await conn.execute(
            f"UPDATE point_vente SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(PV_SELECT + " WHERE id = $1", pv_id)
    return _pv_row(row)


@router.delete("/points-vente/{pv_id}", status_code=204)
async def delete_point_vente(
    pv_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(
            "UPDATE point_vente SET actif = FALSE WHERE id = $1 RETURNING id",
            pv_id,
        )
        if row is None:
            raise HTTPException(404, "Point de vente introuvable")
