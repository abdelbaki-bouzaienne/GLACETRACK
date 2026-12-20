from __future__ import annotations

from datetime import date
from typing import Annotated, Any
from uuid import UUID, uuid4

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, Query, status

from ..db import acquire_with_context, pool_for_profil
from ..write_errors import http_from_postgres
from ..deps import (
    CurrentUser,
    get_current_user,
    require_admin,
    require_societe,
    require_write_reseau,
)
from ..schemas import (
    DelegationCreate,
    DelegationOut,
    DelegationUpdate,
    GouvernoratCreate,
    GouvernoratOut,
    GouvernoratUpdate,
    PointVenteCreate,
    PointVenteOut,
    PointVenteUpdate,
    RevendeurDetailleCreate,
    RevendeurDetailleOut,
    RevendeurDetailleUpdate,
    GrosArbreClient,
    GrosArbreFrigo,
    GrosArbreNode,
    GrosArbrePdv,
    RevendeurGrosCreate,
    RevendeurGrosOut,
    RevendeurGrosUpdate,
    TnGeoSyncRequest,
    VilleCreate,
    VilleOut,
    VilleUpdate,
    ZoneCreate,
    ZoneOut,
    ZoneUpdate,
)

router = APIRouter(tags=["referentiels"])


def _pool(user: CurrentUser):
    return pool_for_profil(user.profil)


def _pv_row(row) -> PointVenteOut:
    pos = None
    if row["lon"] is not None and row["lat"] is not None:
        from ..schemas import GeoPoint

        pos = GeoPoint(lon=float(row["lon"]), lat=float(row["lat"]))
    data = dict(row)
    return PointVenteOut(
        id=data["id"],
        code=data["code"],
        nom=data["nom"],
        type_point_vente=data["type_point_vente"],
        adresse=data["adresse"],
        ville_id=data["ville_id"],
        revendeur_detaille_id=data["revendeur_detaille_id"],
        telephone=data["telephone"],
        email=data["email"],
        superficie=float(data["superficie"]) if data["superficie"] is not None else None,
        contrat_numero=data.get("contrat_numero"),
        contrat_date=data.get("contrat_date"),
        actif=data["actif"],
        position=pos,
        updated_at=data["updated_at"],
        version=data["version"],
        nb_frigos=int(data.get("nb_frigos") or 0),
        volume_total_litres=int(data.get("volume_total_litres") or 0),
    )


def _row_map(row) -> dict:
    if isinstance(row, dict):
        return row
    return dict(row)


def _arbre_frigos(rows) -> list[GrosArbreFrigo]:
    return [
        GrosArbreFrigo(
            id=f["id"],
            numero_serie=f["numero_serie"],
            etat=f["etat"],
            volume_litres=f["volume_litres"],
        )
        for f in rows
    ]


def _arbre_pdv(pv, frigo_rows) -> GrosArbrePdv:
    data = _row_map(pv)
    frigos = _arbre_frigos(frigo_rows)
    return GrosArbrePdv(
        id=data["id"],
        code=data["code"],
        nom=data["nom"],
        ville_id=data.get("ville_id"),
        adresse=data.get("adresse"),
        ville_nom=data.get("ville_nom"),
        nb_frigos=len(frigos),
        volume_total_litres=sum(f.volume_litres or 0 for f in frigos),
        frigos=frigos,
    )


def _arbre_client(c, pv_nodes: list[GrosArbrePdv]) -> GrosArbreClient:
    data = _row_map(c)
    return GrosArbreClient(
        id=data["id"],
        code=data["code"],
        raison_sociale=data["raison_sociale"],
        actif=data["actif"],
        responsable=data.get("responsable"),
        telephone=data.get("telephone"),
        nb_pdv=len(pv_nodes),
        nb_frigos=sum(p.nb_frigos for p in pv_nodes),
        volume_total_litres=sum(p.volume_total_litres for p in pv_nodes),
        points_vente=pv_nodes,
    )


PV_SELECT = """
SELECT id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
       telephone, email, superficie, contrat_numero, contrat_date,
       actif, updated_at, version,
       ST_X(geom::geometry) AS lon, ST_Y(geom::geometry) AS lat
FROM point_vente
"""

PV_SELECT_ENRICHED = """
SELECT pv.id, pv.code, pv.nom, pv.type_point_vente, pv.adresse, pv.ville_id,
       pv.revendeur_detaille_id, pv.telephone, pv.email, pv.superficie,
       pv.contrat_numero, pv.contrat_date, pv.actif,
       pv.updated_at, pv.version,
       ST_X(pv.geom::geometry) AS lon, ST_Y(pv.geom::geometry) AS lat,
       (SELECT count(*)::int FROM affectation_equipement ae
        WHERE ae.point_vente_id = pv.id AND ae.periode @> CURRENT_DATE) AS nb_frigos,
       (SELECT coalesce(sum(COALESCE(r.volume_litres, m.volume_litres)), 0)::int
        FROM affectation_equipement ae
        JOIN refrigerateur r ON r.id = ae.refrigerateur_id
        JOIN modele_refrigerateur m ON m.id = r.modele_id
        WHERE ae.point_vente_id = pv.id AND ae.periode @> CURRENT_DATE
       ) AS volume_total_litres
FROM point_vente pv
"""


_ZONE_SELECT = """
SELECT z.id, z.code, z.nom, z.description, z.actif,
       azg.revendeur_gros_id,
       g.code AS revendeur_gros_code,
       g.raison_sociale AS revendeur_gros_nom
FROM zone z
LEFT JOIN affectation_zone_gros azg
  ON azg.zone_id = z.id AND upper_inf(azg.periode)
LEFT JOIN revendeur_gros g ON g.id = azg.revendeur_gros_id
"""


def _zone_out(row) -> ZoneOut:
    return ZoneOut(**dict(row))


@router.get("/zones", response_model=list[ZoneOut])
async def list_zones(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(f"{_ZONE_SELECT} ORDER BY z.code")
    return [_zone_out(r) for r in rows]


@router.post("/zones", response_model=ZoneOut, status_code=201)
async def create_zone(
    body: ZoneCreate, user: Annotated[CurrentUser, Depends(require_admin)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO zone (code, nom, description)
                VALUES ($1, $2, $3)
                RETURNING id
                """,
                body.code.strip(),
                body.nom.strip(),
                body.description,
            )
            zone_id = row["id"]
            if body.revendeur_gros_id:
                motif = (body.motif or "").strip() or "Affectation zone gros (création)"
                await conn.execute(
                    "SELECT affecter_zone_gros($1, $2, $3)",
                    zone_id,
                    body.revendeur_gros_id,
                    motif,
                )
            out = await conn.fetchrow(f"{_ZONE_SELECT} WHERE z.id = $1", zone_id)
        except Exception as exc:
            raise HTTPException(400, f"Création zone impossible : {exc}") from exc
    return _zone_out(out)


@router.patch("/zones/{zone_id}", response_model=ZoneOut)
async def update_zone(
    zone_id: UUID,
    body: ZoneUpdate,
    user: Annotated[CurrentUser, Depends(require_admin)],
):
    data = body.model_dump(exclude_unset=True)
    if not data:
        raise HTTPException(400, "Aucune modification")
    ville_ids = data.pop("ville_ids", None)
    gouvernorat_ids = data.pop("gouvernorat_ids", None)
    revendeur_gros_id = data.pop("revendeur_gros_id", None)
    motif = (data.pop("motif", None) or "").strip()
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        cur = await conn.fetchrow("SELECT id FROM zone WHERE id = $1", zone_id)
        if cur is None:
            raise HTTPException(404, "Zone introuvable")
        if data:
            fields, args, n = [], [zone_id], 2
            for col, val in data.items():
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
            await conn.execute(
                f"UPDATE zone SET {', '.join(fields)} WHERE id = $1", *args
            )
        if gouvernorat_ids is not None:
            vids = await conn.fetch(
                """
                SELECT v.id
                FROM ville v
                JOIN delegation d ON d.id = v.delegation_id
                WHERE d.gouvernorat_id = ANY($1::uuid[])
                """,
                gouvernorat_ids,
            )
            extra = [r["id"] for r in vids]
            ville_ids = list({*(ville_ids or []), *extra})
        if ville_ids is not None:
            for vid in ville_ids:
                try:
                    await conn.execute(
                        "SELECT affecter_ville_zone($1, $2, $3)",
                        vid,
                        zone_id,
                        motif or "Réaffectation zone (admin référentiels)",
                    )
                except Exception as exc:
                    raise HTTPException(
                        400, f"Réaffectation ville {vid} impossible : {exc}"
                    ) from exc
        if "revendeur_gros_id" in body.model_fields_set:
            if revendeur_gros_id is None:
                raise HTTPException(
                    400, "Pour retirer un gros, créez une nouvelle affectation via SQL"
                )
            try:
                await conn.execute(
                    "SELECT affecter_zone_gros($1, $2, $3)",
                    zone_id,
                    revendeur_gros_id,
                    motif or "Affectation zone gros (admin référentiels)",
                )
            except Exception as exc:
                raise HTTPException(
                    400, f"Affectation gros impossible : {exc}"
                ) from exc
        row = await conn.fetchrow(f"{_ZONE_SELECT} WHERE z.id = $1", zone_id)
    return _zone_out(row)


@router.delete("/zones/{zone_id}", status_code=204)
async def delete_zone(
    zone_id: UUID, user: Annotated[CurrentUser, Depends(require_admin)]
):
    """1er appel : soft-delete (actif=false). 2e appel sur inactive : purge définitive."""
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        cur = await conn.fetchrow(
            "SELECT id, actif FROM zone WHERE id = $1", zone_id
        )
        if cur is None:
            raise HTTPException(404, "Zone introuvable")
        try:
            await conn.fetchval("SELECT supprimer_zone($1)", zone_id)
        except Exception as exc:
            msg = str(exc).lower()
            if "supprimer_zone" in msg or "does not exist" in msg:
                await conn.execute(
                    "UPDATE zone SET actif = FALSE WHERE id = $1", zone_id
                )
            else:
                raise HTTPException(
                    409, f"Suppression impossible : {exc}"
                ) from exc


@router.get("/gouvernorats", response_model=list[GouvernoratOut])
async def list_gouvernorats(user: Annotated[CurrentUser, Depends(get_current_user)]):
    """Pour un gros : seulement les gouvernorats couverts par son périmètre zones."""
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        if user.est_gros:
            rows = await conn.fetch(
                """
                SELECT DISTINCT g.id, g.code, g.nom
                FROM gouvernorat g
                JOIN delegation d ON d.gouvernorat_id = g.id
                JOIN ville v ON v.delegation_id = d.id
                JOIN affectation_ville_zone avz
                  ON avz.ville_id = v.id AND avz.periode @> CURRENT_DATE
                JOIN affectation_zone_gros azg
                  ON azg.zone_id = avz.zone_id AND azg.periode @> CURRENT_DATE
                WHERE azg.revendeur_gros_id = app_gros_id()
                ORDER BY g.code
                """
            )
        else:
            rows = await conn.fetch(
                "SELECT id, code, nom FROM gouvernorat ORDER BY code"
            )
    return [GouvernoratOut(**dict(r)) for r in rows]


@router.post("/gouvernorats", response_model=GouvernoratOut, status_code=201)
async def create_gouvernorat(
    body: GouvernoratCreate, user: Annotated[CurrentUser, Depends(require_admin)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO gouvernorat (code, nom) VALUES ($1, $2)
                RETURNING id, code, nom
                """,
                body.code.strip(),
                body.nom.strip(),
            )
        except Exception as exc:
            raise HTTPException(400, f"Création gouvernorat impossible : {exc}") from exc
    return GouvernoratOut(**dict(row))


@router.patch("/gouvernorats/{gouv_id}", response_model=GouvernoratOut)
async def update_gouvernorat(
    gouv_id: UUID,
    body: GouvernoratUpdate,
    user: Annotated[CurrentUser, Depends(require_admin)],
):
    data = body.model_dump(exclude_unset=True)
    if not data:
        raise HTTPException(400, "Aucune modification")
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        if await conn.fetchrow("SELECT id FROM gouvernorat WHERE id = $1", gouv_id) is None:
            raise HTTPException(404, "Gouvernorat introuvable")
        fields, args, n = [], [gouv_id], 2
        for col, val in data.items():
            fields.append(f"{col} = ${n}")
            args.append(val.strip() if isinstance(val, str) else val)
            n += 1
        await conn.execute(
            f"UPDATE gouvernorat SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(
            "SELECT id, code, nom FROM gouvernorat WHERE id = $1", gouv_id
        )
    return GouvernoratOut(**dict(row))


@router.delete("/gouvernorats/{gouv_id}", status_code=204)
async def delete_gouvernorat(
    gouv_id: UUID, user: Annotated[CurrentUser, Depends(require_admin)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                "DELETE FROM gouvernorat WHERE id = $1 RETURNING id", gouv_id
            )
        except Exception as exc:
            raise HTTPException(
                409, f"Suppression impossible (délégations liées) : {exc}"
            ) from exc
        if row is None:
            raise HTTPException(404, "Gouvernorat introuvable")


@router.get("/delegations", response_model=list[DelegationOut])
async def list_delegations(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    gouvernorat_id: UUID | None = None,
):
    """Pour un gros : seulement les délégations couvertes par son périmètre zones."""
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        if user.est_gros:
            args: list[Any] = []
            gouv_clause = ""
            if gouvernorat_id:
                args.append(gouvernorat_id)
                gouv_clause = f" AND d.gouvernorat_id = ${len(args)}"
            rows = await conn.fetch(
                f"""
                SELECT DISTINCT d.id, d.code, d.nom, d.gouvernorat_id
                FROM delegation d
                JOIN ville v ON v.delegation_id = d.id
                JOIN affectation_ville_zone avz
                  ON avz.ville_id = v.id AND avz.periode @> CURRENT_DATE
                JOIN affectation_zone_gros azg
                  ON azg.zone_id = avz.zone_id AND azg.periode @> CURRENT_DATE
                WHERE azg.revendeur_gros_id = app_gros_id(){gouv_clause}
                ORDER BY d.code
                """,
                *args,
            )
        elif gouvernorat_id:
            rows = await conn.fetch(
                """
                SELECT id, code, nom, gouvernorat_id FROM delegation
                WHERE gouvernorat_id = $1 ORDER BY code
                """,
                gouvernorat_id,
            )
        else:
            rows = await conn.fetch(
                "SELECT id, code, nom, gouvernorat_id FROM delegation ORDER BY code"
            )
    return [DelegationOut(**dict(r)) for r in rows]


@router.post("/delegations", response_model=DelegationOut, status_code=201)
async def create_delegation(
    body: DelegationCreate, user: Annotated[CurrentUser, Depends(require_admin)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO delegation (code, nom, gouvernorat_id)
                VALUES ($1, $2, $3)
                RETURNING id, code, nom, gouvernorat_id
                """,
                body.code.strip(),
                body.nom.strip(),
                body.gouvernorat_id,
            )
        except Exception as exc:
            raise HTTPException(400, f"Création délégation impossible : {exc}") from exc
    return DelegationOut(**dict(row))


@router.patch("/delegations/{del_id}", response_model=DelegationOut)
async def update_delegation(
    del_id: UUID,
    body: DelegationUpdate,
    user: Annotated[CurrentUser, Depends(require_admin)],
):
    data = body.model_dump(exclude_unset=True)
    if not data:
        raise HTTPException(400, "Aucune modification")
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        if await conn.fetchrow("SELECT id FROM delegation WHERE id = $1", del_id) is None:
            raise HTTPException(404, "Délégation introuvable")
        fields, args, n = [], [del_id], 2
        for col, val in data.items():
            fields.append(f"{col} = ${n}")
            args.append(val.strip() if isinstance(val, str) else val)
            n += 1
        await conn.execute(
            f"UPDATE delegation SET {', '.join(fields)} WHERE id = $1", *args
        )
        row = await conn.fetchrow(
            "SELECT id, code, nom, gouvernorat_id FROM delegation WHERE id = $1", del_id
        )
    return DelegationOut(**dict(row))


@router.delete("/delegations/{del_id}", status_code=204)
async def delete_delegation(
    del_id: UUID, user: Annotated[CurrentUser, Depends(require_admin)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            row = await conn.fetchrow(
                "DELETE FROM delegation WHERE id = $1 RETURNING id", del_id
            )
        except Exception as exc:
            raise HTTPException(
                409, f"Suppression impossible (villes liées) : {exc}"
            ) from exc
        if row is None:
            raise HTTPException(404, "Délégation introuvable")


@router.get("/villes", response_model=list[VilleOut])
async def list_villes(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    delegation_id: UUID | None = None,
    gouvernorat_id: UUID | None = None,
):
    """Liste des villes. Pour un revendeur gros : uniquement les villes dont
    la zone courante est affectée à son revendeur (jointure explicite).
    """
    if user.est_gros and user.revendeur_gros_id is None:
        raise HTTPException(
            status.HTTP_400_BAD_REQUEST,
            "Compte revendeur gros sans périmètre (revendeur_gros_id manquant)",
        )
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        if user.est_gros:
            args: list[Any] = []
            clauses = [
                "azg.revendeur_gros_id = app_gros_id()",
                "avz.periode @> CURRENT_DATE",
                "azg.periode @> CURRENT_DATE",
            ]
            if delegation_id:
                args.append(delegation_id)
                clauses.append(f"v.delegation_id = ${len(args)}")
            if gouvernorat_id:
                args.append(gouvernorat_id)
                clauses.append(f"d.gouvernorat_id = ${len(args)}")
            where = " AND ".join(clauses)
            rows = await conn.fetch(
                f"""
                SELECT DISTINCT v.id, v.code, v.nom, v.delegation_id,
                       avz.zone_id AS zone_id
                FROM ville v
                JOIN delegation d ON d.id = v.delegation_id
                JOIN affectation_ville_zone avz ON avz.ville_id = v.id
                JOIN affectation_zone_gros azg ON azg.zone_id = avz.zone_id
                WHERE {where}
                ORDER BY v.code
                """,
                *args,
            )
        elif delegation_id:
            rows = await conn.fetch(
                """
                SELECT v.id, v.code, v.nom, v.delegation_id,
                       zone_de_ville(v.id) AS zone_id
                FROM ville v
                WHERE v.delegation_id = $1
                ORDER BY v.code
                """,
                delegation_id,
            )
        elif gouvernorat_id:
            rows = await conn.fetch(
                """
                SELECT v.id, v.code, v.nom, v.delegation_id,
                       zone_de_ville(v.id) AS zone_id
                FROM ville v
                JOIN delegation d ON d.id = v.delegation_id
                WHERE d.gouvernorat_id = $1
                ORDER BY v.code
                """,
                gouvernorat_id,
            )
        else:
            rows = await conn.fetch(
                """
                SELECT v.id, v.code, v.nom, v.delegation_id,
                       zone_de_ville(v.id) AS zone_id
                FROM ville v
                ORDER BY v.code
                """
            )
    return [VilleOut(**dict(r)) for r in rows]


@router.post("/villes", response_model=VilleOut, status_code=201)
async def create_ville(
    body: VilleCreate, user: Annotated[CurrentUser, Depends(require_admin)]
):
    debut = body.date_debut or date.today()
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            vid = await conn.fetchval(
                "SELECT creer_ville($1, $2, $3, $4, $5, $6)",
                body.code.strip(),
                body.nom.strip(),
                body.delegation_id,
                body.zone_id,
                debut,
                body.motif,
            )
        except Exception as exc:
            raise HTTPException(400, f"Création ville impossible : {exc}") from exc
        row = await conn.fetchrow(
            """
            SELECT v.id, v.code, v.nom, v.delegation_id, zone_de_ville(v.id) AS zone_id
            FROM ville v WHERE v.id = $1
            """,
            vid,
        )
    return VilleOut(**dict(row))


@router.patch("/villes/{ville_id}", response_model=VilleOut)
async def update_ville(
    ville_id: UUID,
    body: VilleUpdate,
    user: Annotated[CurrentUser, Depends(require_admin)],
):
    data = body.model_dump(exclude_unset=True)
    if not data:
        raise HTTPException(400, "Aucune modification")
    zone_id = data.pop("zone_id", None)
    motif = data.pop("motif", None) or "Réaffectation zone (admin référentiels)"
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        if await conn.fetchrow("SELECT id FROM ville WHERE id = $1", ville_id) is None:
            raise HTTPException(404, "Ville introuvable")
        if data:
            fields, args, n = [], [ville_id], 2
            for col, val in data.items():
                fields.append(f"{col} = ${n}")
                args.append(val.strip() if isinstance(val, str) else val)
                n += 1
            try:
                await conn.execute(
                    f"UPDATE ville SET {', '.join(fields)} WHERE id = $1", *args
                )
            except Exception as exc:
                raise HTTPException(400, f"Mise à jour impossible : {exc}") from exc
        if zone_id is not None:
            try:
                await conn.execute(
                    "SELECT affecter_ville_zone($1, $2, $3)",
                    ville_id,
                    zone_id,
                    motif,
                )
            except Exception as exc:
                raise HTTPException(
                    400, f"Réaffectation zone impossible : {exc}"
                ) from exc
        row = await conn.fetchrow(
            """
            SELECT v.id, v.code, v.nom, v.delegation_id, zone_de_ville(v.id) AS zone_id
            FROM ville v WHERE v.id = $1
            """,
            ville_id,
        )
    return VilleOut(**dict(row))


@router.delete("/villes/{ville_id}", status_code=204)
async def delete_ville(
    ville_id: UUID, user: Annotated[CurrentUser, Depends(require_admin)]
):
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        try:
            await conn.execute("SELECT supprimer_ville($1)", ville_id)
        except Exception as exc:
            msg = str(exc)
            if "introuvable" in msg.lower():
                raise HTTPException(404, "Ville introuvable") from exc
            raise HTTPException(409, f"Suppression impossible : {exc}") from exc


@router.post("/referentiels/sync-tn-geo")
async def sync_tn_geo(
    body: TnGeoSyncRequest, user: Annotated[CurrentUser, Depends(require_admin)]
):
    """Importer / synchroniser depuis le schéma tn_geo (INS)."""
    scope = body.scope.strip().lower()
    async with acquire_with_context(_pool(user), user_id=user.id) as conn:
        if scope == "gouvernorats":
            row = await conn.fetchrow("SELECT * FROM sync_tn_geo_gouvernorats()")
        elif scope == "delegations":
            row = await conn.fetchrow("SELECT * FROM sync_tn_geo_delegations()")
        elif scope == "imadas":
            if body.zone_id is None:
                raise HTTPException(400, "zone_id requis pour sync imadas → villes")
            debut = body.date_debut or date.today()
            row = await conn.fetchrow(
                "SELECT * FROM sync_tn_geo_imadas_vers_villes($1, $2, $3)",
                body.zone_id,
                debut,
                body.motif,
            )
        else:
            raise HTTPException(
                400, "scope invalide (gouvernorats | delegations | imadas)"
            )
    return dict(row) if row else {"ok": True}


@router.get("/revendeurs-gros", response_model=list[RevendeurGrosOut])
async def list_revendeurs_gros(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actif: bool | None = Query(None),
    zone_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
):
    clauses: list[str] = []
    args: list[Any] = []

    def add(sql_tpl: str, *vals: Any) -> None:
        parts = sql_tpl.split("?")
        out = parts[0]
        for i, val in enumerate(vals):
            args.append(val)
            out += f"${len(args)}" + parts[i + 1]
        clauses.append(out)

    if actif is not None:
        add("rg.actif = ?", actif)
    if zone_id is not None:
        add(
            """(
              EXISTS (
                SELECT 1 FROM affectation_zone_gros azg
                WHERE azg.revendeur_gros_id = rg.id
                  AND upper_inf(azg.periode)
                  AND azg.zone_id = ?
              )
              OR EXISTS (
                SELECT 1
                FROM revendeur_detaille rd
                JOIN point_vente pv ON pv.revendeur_detaille_id = rd.id
                WHERE rd.revendeur_gros_id = rg.id
                  AND zone_de_ville(pv.ville_id) = ?
              )
            )""",
            zone_id,
            zone_id,
        )
    if gouvernorat_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM revendeur_detaille rd
              JOIN point_vente pv ON pv.revendeur_detaille_id = rd.id
              JOIN ville v ON v.id = pv.ville_id
              JOIN delegation d ON d.id = v.delegation_id
              WHERE rd.revendeur_gros_id = rg.id AND d.gouvernorat_id = ?
            )""",
            gouvernorat_id,
        )
    if delegation_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM revendeur_detaille rd
              JOIN point_vente pv ON pv.revendeur_detaille_id = rd.id
              JOIN ville v ON v.id = pv.ville_id
              WHERE rd.revendeur_gros_id = rg.id AND v.delegation_id = ?
            )""",
            delegation_id,
        )
    if ville_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM revendeur_detaille rd
              JOIN point_vente pv ON pv.revendeur_detaille_id = rd.id
              WHERE rd.revendeur_gros_id = rg.id AND pv.ville_id = ?
            )""",
            ville_id,
        )

    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    sql = f"""
      SELECT rg.id, rg.code, rg.raison_sociale, rg.matricule_fiscal, rg.adresse,
             rg.telephone, rg.email, rg.actif,
             (SELECT count(*)::int FROM revendeur_detaille rd
              WHERE rd.revendeur_gros_id = rg.id AND rd.actif) AS nb_clients,
             (SELECT count(*)::int FROM point_vente pv
              JOIN revendeur_detaille rd ON rd.id = pv.revendeur_detaille_id
              WHERE rd.revendeur_gros_id = rg.id) AS nb_pdv,
             (SELECT count(*)::int FROM refrigerateur r
              WHERE r.revendeur_gros_id = rg.id) AS nb_frigos,
             (SELECT coalesce(sum(COALESCE(r.volume_litres, m.volume_litres)), 0)::int
              FROM refrigerateur r
              JOIN modele_refrigerateur m ON m.id = r.modele_id
              WHERE r.revendeur_gros_id = rg.id) AS volume_total_litres
      FROM revendeur_gros rg
      {where}
      ORDER BY rg.code
    """
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(sql, *args)
    return [RevendeurGrosOut(**dict(r)) for r in rows]


@router.get("/revendeurs-gros/arbre", response_model=list[GrosArbreNode])
async def arbre_revendeurs_gros(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actif: bool | None = Query(None),
    zone_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
):
    """Arbre gros → clients → PdV → frigos (mêmes filtres que la liste)."""
    gros_list = await list_revendeurs_gros(
        user,
        actif=actif,
        zone_id=zone_id,
        gouvernorat_id=gouvernorat_id,
        delegation_id=delegation_id,
        ville_id=ville_id,
    )
    if not gros_list:
        return []
    gros_ids = [g.id for g in gros_list]

    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        clients = await conn.fetch(
            """
            SELECT id, code, raison_sociale, responsable, telephone, actif, revendeur_gros_id
            FROM revendeur_detaille
            WHERE revendeur_gros_id = ANY($1::uuid[])
            ORDER BY code
            """,
            gros_ids,
        )
        client_ids = [c["id"] for c in clients]
        if client_ids:
            pv_args: list[Any] = [client_ids]
            pv_extra = ""
            if ville_id is not None:
                pv_args.append(ville_id)
                pv_extra += f" AND pv.ville_id = ${len(pv_args)}"
            if delegation_id is not None:
                pv_args.append(delegation_id)
                pv_extra += f""" AND EXISTS (
                  SELECT 1 FROM ville v WHERE v.id = pv.ville_id
                    AND v.delegation_id = ${len(pv_args)}
                )"""
            if gouvernorat_id is not None:
                pv_args.append(gouvernorat_id)
                pv_extra += f""" AND EXISTS (
                  SELECT 1 FROM ville v
                  JOIN delegation d ON d.id = v.delegation_id
                  WHERE v.id = pv.ville_id AND d.gouvernorat_id = ${len(pv_args)}
                )"""
            if zone_id is not None:
                pv_args.append(zone_id)
                pv_extra += f" AND zone_de_ville(pv.ville_id) = ${len(pv_args)}"
            pdvs = await conn.fetch(
                f"""
                SELECT pv.id, pv.code, pv.nom, pv.adresse, pv.ville_id,
                       v.nom AS ville_nom, pv.revendeur_detaille_id, pv.actif
                FROM point_vente pv
                LEFT JOIN ville v ON v.id = pv.ville_id
                WHERE pv.revendeur_detaille_id = ANY($1::uuid[])
                {pv_extra}
                ORDER BY pv.code
                """,
                *pv_args,
            )
        else:
            pdvs = []

        frigos = await conn.fetch(
            """
            SELECT r.id, r.numero_serie, r.etat, r.revendeur_gros_id,
                   COALESCE(r.volume_litres, m.volume_litres) AS volume_litres, ae.point_vente_id
            FROM refrigerateur r
            JOIN modele_refrigerateur m ON m.id = r.modele_id
            LEFT JOIN affectation_equipement ae
              ON ae.refrigerateur_id = r.id AND ae.periode @> CURRENT_DATE
            WHERE r.revendeur_gros_id = ANY($1::uuid[])
            ORDER BY r.numero_serie
            """,
            gros_ids,
        )

    clients_by_gros: dict[UUID, list] = {g.id: [] for g in gros_list}
    for c in clients:
        clients_by_gros.setdefault(c["revendeur_gros_id"], []).append(c)

    pdvs_by_client: dict[UUID, list] = {}
    for pv in pdvs:
        pdvs_by_client.setdefault(pv["revendeur_detaille_id"], []).append(pv)

    frigos_by_pv: dict[UUID, list] = {}
    frigos_unassigned: dict[UUID, list] = {g.id: [] for g in gros_list}
    for f in frigos:
        if f["point_vente_id"]:
            frigos_by_pv.setdefault(f["point_vente_id"], []).append(f)
        else:
            frigos_unassigned.setdefault(f["revendeur_gros_id"], []).append(f)

    tree: list[GrosArbreNode] = []
    for g in gros_list:
        client_nodes: list[GrosArbreClient] = []
        for c in clients_by_gros.get(g.id, []):
            pv_nodes = [
                _arbre_pdv(pv, frigos_by_pv.get(pv["id"], []))
                for pv in pdvs_by_client.get(c["id"], [])
            ]
            client_nodes.append(_arbre_client(c, pv_nodes))
        # Frigos sans PdV : nœud client synthétique si besoin
        orphans = frigos_unassigned.get(g.id, [])
        if orphans:
            client_nodes.append(
                _arbre_client(
                    {
                        "id": g.id,
                        "code": "—",
                        "raison_sociale": "(Conservateurs non affectés)",
                        "actif": True,
                    },
                    [
                        _arbre_pdv(
                            {
                                "id": g.id,
                                "code": "—",
                                "nom": "Sans PdV",
                                "ville_id": None,
                            },
                            orphans,
                        )
                    ],
                )
            )
        tree.append(
            GrosArbreNode(
                id=g.id,
                code=g.code,
                raison_sociale=g.raison_sociale,
                actif=g.actif,
                nb_clients=g.nb_clients,
                nb_pdv=g.nb_pdv,
                nb_frigos=g.nb_frigos,
                volume_total_litres=g.volume_total_litres,
                clients=client_nodes,
            )
        )
    return tree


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
async def list_revendeurs_detailles(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actif: bool | None = Query(None),
    revendeur_gros_id: UUID | None = Query(None),
    zone_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
):
    clauses: list[str] = []
    args: list[Any] = []

    def add(clause: str, *vals: Any) -> None:
        n = len(args) + 1
        for i, _ in enumerate(vals):
            clause = clause.replace("?", f"${n + i}", 1)
        clauses.append(clause)
        args.extend(vals)

    if actif is not None:
        add("rd.actif = ?", actif)
    if revendeur_gros_id is not None:
        add("rd.revendeur_gros_id = ?", revendeur_gros_id)
    if ville_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM point_vente pv
              WHERE pv.revendeur_detaille_id = rd.id AND pv.ville_id = ?
            )""",
            ville_id,
        )
    if delegation_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM point_vente pv
              JOIN ville v ON v.id = pv.ville_id
              WHERE pv.revendeur_detaille_id = rd.id AND v.delegation_id = ?
            )""",
            delegation_id,
        )
    if gouvernorat_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM point_vente pv
              JOIN ville v ON v.id = pv.ville_id
              JOIN delegation d ON d.id = v.delegation_id
              WHERE pv.revendeur_detaille_id = rd.id AND d.gouvernorat_id = ?
            )""",
            gouvernorat_id,
        )
    if zone_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM point_vente pv
              WHERE pv.revendeur_detaille_id = rd.id AND zone_de_ville(pv.ville_id) = ?
            )""",
            zone_id,
        )

    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    sql = f"""
      SELECT rd.id, rd.code, rd.raison_sociale, rd.responsable, rd.adresse, rd.telephone,
             rd.email, rd.actif, rd.revendeur_gros_id,
             (SELECT count(*)::int FROM point_vente pv
              WHERE pv.revendeur_detaille_id = rd.id) AS nb_pdv,
             (SELECT count(*)::int FROM affectation_equipement ae
              JOIN point_vente pv ON pv.id = ae.point_vente_id
              WHERE pv.revendeur_detaille_id = rd.id
                AND ae.periode @> CURRENT_DATE) AS nb_frigos,
             (SELECT coalesce(sum(COALESCE(r.volume_litres, m.volume_litres)), 0)::int
              FROM affectation_equipement ae
              JOIN point_vente pv ON pv.id = ae.point_vente_id
              JOIN refrigerateur r ON r.id = ae.refrigerateur_id
              JOIN modele_refrigerateur m ON m.id = r.modele_id
              WHERE pv.revendeur_detaille_id = rd.id
                AND ae.periode @> CURRENT_DATE) AS volume_total_litres
      FROM revendeur_detaille rd
      {where}
      ORDER BY rd.code
    """
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(sql, *args)
    return [RevendeurDetailleOut(**dict(r)) for r in rows]


@router.get("/revendeurs-detailles/arbre", response_model=list[GrosArbreClient])
async def arbre_revendeurs_detailles(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actif: bool | None = Query(None),
    revendeur_gros_id: UUID | None = Query(None),
    zone_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
):
    """Arbre clients → PdV → frigos (mêmes filtres que la liste)."""
    clients = await list_revendeurs_detailles(
        user,
        actif=actif,
        revendeur_gros_id=revendeur_gros_id,
        zone_id=zone_id,
        gouvernorat_id=gouvernorat_id,
        delegation_id=delegation_id,
        ville_id=ville_id,
    )
    if not clients:
        return []
    client_ids = [c.id for c in clients]

    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        pv_args: list[Any] = [client_ids]
        pv_extra = ""
        if ville_id is not None:
            pv_args.append(ville_id)
            pv_extra += f" AND pv.ville_id = ${len(pv_args)}"
        if delegation_id is not None:
            pv_args.append(delegation_id)
            pv_extra += f""" AND EXISTS (
              SELECT 1 FROM ville v WHERE v.id = pv.ville_id
                AND v.delegation_id = ${len(pv_args)}
            )"""
        if gouvernorat_id is not None:
            pv_args.append(gouvernorat_id)
            pv_extra += f""" AND EXISTS (
              SELECT 1 FROM ville v
              JOIN delegation d ON d.id = v.delegation_id
              WHERE v.id = pv.ville_id AND d.gouvernorat_id = ${len(pv_args)}
            )"""
        if zone_id is not None:
            pv_args.append(zone_id)
            pv_extra += f" AND zone_de_ville(pv.ville_id) = ${len(pv_args)}"
        pdvs = await conn.fetch(
            f"""
            SELECT pv.id, pv.code, pv.nom, pv.adresse, pv.ville_id,
                   v.nom AS ville_nom, pv.revendeur_detaille_id, pv.actif
            FROM point_vente pv
            LEFT JOIN ville v ON v.id = pv.ville_id
            WHERE pv.revendeur_detaille_id = ANY($1::uuid[])
            {pv_extra}
            ORDER BY pv.code
            """,
            *pv_args,
        )
        if pdvs:
            frigos = await conn.fetch(
                """
                SELECT r.id, r.numero_serie, r.etat,
                       COALESCE(r.volume_litres, m.volume_litres) AS volume_litres,
                       ae.point_vente_id
                FROM refrigerateur r
                JOIN modele_refrigerateur m ON m.id = r.modele_id
                JOIN affectation_equipement ae
                  ON ae.refrigerateur_id = r.id AND ae.periode @> CURRENT_DATE
                WHERE ae.point_vente_id = ANY($1::uuid[])
                ORDER BY r.numero_serie
                """,
                [pv["id"] for pv in pdvs],
            )
        else:
            frigos = []

    pdvs_by_client: dict[UUID, list] = {}
    for pv in pdvs:
        pdvs_by_client.setdefault(pv["revendeur_detaille_id"], []).append(pv)
    frigos_by_pv: dict[UUID, list] = {}
    for f in frigos:
        frigos_by_pv.setdefault(f["point_vente_id"], []).append(f)

    return [
        _arbre_client(
            {
                "id": c.id,
                "code": c.code,
                "raison_sociale": c.raison_sociale,
                "actif": c.actif,
                "responsable": c.responsable,
                "telephone": c.telephone,
            },
            [
                _arbre_pdv(pv, frigos_by_pv.get(pv["id"], []))
                for pv in pdvs_by_client.get(c.id, [])
            ],
        )
        for c in clients
    ]


@router.post("/revendeurs-detailles", response_model=RevendeurDetailleOut, status_code=201)
async def create_revendeur_detaille(
    body: RevendeurDetailleCreate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    gros_id = user.revendeur_gros_id if user.est_gros else body.revendeur_gros_id
    if user.est_gros and gros_id is None:
        raise HTTPException(400, "revendeur_gros_id manquant pour le profil gros")
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        try:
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
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Création du client") from exc
    if row is None:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "Création refusée : hors de votre périmètre réseau",
        )
    return RevendeurDetailleOut(**dict(row))


@router.patch("/revendeurs-detailles/{client_id}", response_model=RevendeurDetailleOut)
async def update_revendeur_detaille(
    client_id: UUID,
    body: RevendeurDetailleUpdate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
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
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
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
async def list_points_vente(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actif: bool | None = Query(None),
    type_point_vente: str | None = Query(None),
    revendeur_detaille_id: UUID | None = Query(None),
    revendeur_gros_id: UUID | None = Query(None),
    zone_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
):
    clauses: list[str] = []
    args: list[Any] = []

    def add(clause: str, *vals: Any) -> None:
        n = len(args) + 1
        for i, _ in enumerate(vals):
            clause = clause.replace("?", f"${n + i}", 1)
        clauses.append(clause)
        args.extend(vals)

    if user.est_detaille and user.revendeur_detaille_id:
        add("pv.revendeur_detaille_id = ?", user.revendeur_detaille_id)
    if actif is not None:
        add("pv.actif = ?", actif)
    if type_point_vente:
        add("pv.type_point_vente = ?", type_point_vente)
    if revendeur_detaille_id is not None:
        add("pv.revendeur_detaille_id = ?", revendeur_detaille_id)
    if revendeur_gros_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM revendeur_detaille rd
              WHERE rd.id = pv.revendeur_detaille_id AND rd.revendeur_gros_id = ?
            )""",
            revendeur_gros_id,
        )
    if ville_id is not None:
        add("pv.ville_id = ?", ville_id)
    if delegation_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM ville v WHERE v.id = pv.ville_id AND v.delegation_id = ?
            )""",
            delegation_id,
        )
    if gouvernorat_id is not None:
        add(
            """EXISTS (
              SELECT 1 FROM ville v
              JOIN delegation d ON d.id = v.delegation_id
              WHERE v.id = pv.ville_id AND d.gouvernorat_id = ?
            )""",
            gouvernorat_id,
        )
    if zone_id is not None:
        add("zone_de_ville(pv.ville_id) = ?", zone_id)

    where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
    sql = PV_SELECT_ENRICHED + where + " ORDER BY pv.code"
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        rows = await conn.fetch(sql, *args)
    return [_pv_row(r) for r in rows]


@router.get("/points-vente/arbre", response_model=list[GrosArbrePdv])
async def arbre_points_vente(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    actif: bool | None = Query(None),
    type_point_vente: str | None = Query(None),
    revendeur_detaille_id: UUID | None = Query(None),
    revendeur_gros_id: UUID | None = Query(None),
    zone_id: UUID | None = Query(None),
    gouvernorat_id: UUID | None = Query(None),
    delegation_id: UUID | None = Query(None),
    ville_id: UUID | None = Query(None),
):
    """Arbre PdV → frigos (mêmes filtres que la liste)."""
    pdvs = await list_points_vente(
        user,
        actif=actif,
        type_point_vente=type_point_vente,
        revendeur_detaille_id=revendeur_detaille_id,
        revendeur_gros_id=revendeur_gros_id,
        zone_id=zone_id,
        gouvernorat_id=gouvernorat_id,
        delegation_id=delegation_id,
        ville_id=ville_id,
    )
    if not pdvs:
        return []
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        frigos = await conn.fetch(
            """
            SELECT r.id, r.numero_serie, r.etat,
                   COALESCE(r.volume_litres, m.volume_litres) AS volume_litres,
                   ae.point_vente_id
            FROM refrigerateur r
            JOIN modele_refrigerateur m ON m.id = r.modele_id
            JOIN affectation_equipement ae
              ON ae.refrigerateur_id = r.id AND ae.periode @> CURRENT_DATE
            WHERE ae.point_vente_id = ANY($1::uuid[])
            ORDER BY r.numero_serie
            """,
            [p.id for p in pdvs],
        )
    frigos_by_pv: dict[UUID, list] = {}
    for f in frigos:
        frigos_by_pv.setdefault(f["point_vente_id"], []).append(f)
    return [
        _arbre_pdv(
            {
                "id": p.id,
                "code": p.code,
                "nom": p.nom,
                "adresse": p.adresse,
                "ville_id": p.ville_id,
            },
            frigos_by_pv.get(p.id, []),
        )
        for p in pdvs
    ]


@router.get("/points-vente/{pv_id}", response_model=PointVenteOut)
async def get_point_vente(
    pv_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        row = await conn.fetchrow(PV_SELECT_ENRICHED + " WHERE pv.id = $1", pv_id)
    if row is None:
        raise HTTPException(404, "Point de vente introuvable")
    return _pv_row(row)


@router.post("/points-vente", response_model=PointVenteOut, status_code=201)
async def create_point_vente(
    body: PointVenteCreate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
):
    pv_id = body.id or uuid4()
    async with acquire_with_context(
        _pool(user), user_id=user.id, revendeur_gros_id=user.revendeur_gros_id
    ) as conn:
        try:
            if body.position:
                await conn.execute(
                    """
                    INSERT INTO point_vente
                      (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
                       telephone, email, superficie, contrat_numero, contrat_date, geom)
                    VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,
                            ST_SetSRID(ST_MakePoint($13,$14),4326)::geography)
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
                    body.contrat_numero,
                    body.contrat_date,
                    body.position.lon,
                    body.position.lat,
                )
            else:
                await conn.execute(
                    """
                    INSERT INTO point_vente
                      (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
                       telephone, email, superficie, contrat_numero, contrat_date)
                    VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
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
                    body.contrat_numero,
                    body.contrat_date,
                )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Création du point de vente") from exc
        row = await conn.fetchrow(
            PV_SELECT_ENRICHED + " WHERE pv.id = $1", pv_id
        )
    if row is None:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "Création refusée : la ville n’est pas dans votre périmètre "
            "ou le client n’appartient pas à votre réseau.",
        )
    return _pv_row(row)


@router.patch("/points-vente/{pv_id}", response_model=PointVenteOut)
async def update_point_vente(
    pv_id: UUID,
    body: PointVenteUpdate,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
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
            "contrat_numero": body.contrat_numero,
            "contrat_date": body.contrat_date,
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
        try:
            await conn.execute(
                f"UPDATE point_vente SET {', '.join(fields)} WHERE id = $1",
                *args,
            )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Mise à jour du point de vente") from exc
        row = await conn.fetchrow(
            PV_SELECT_ENRICHED + " WHERE pv.id = $1", pv_id
        )
    if row is None:
        raise HTTPException(404, "Point de vente introuvable")
    return _pv_row(row)


@router.delete("/points-vente/{pv_id}", status_code=204)
async def delete_point_vente(
    pv_id: UUID,
    user: Annotated[CurrentUser, Depends(require_write_reseau)],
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
