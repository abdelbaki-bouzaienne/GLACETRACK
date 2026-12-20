from __future__ import annotations

import json
from datetime import date, datetime, timezone
from typing import Annotated, Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, status

from ..config import get_settings
from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user
from .refrigerateurs import volume_pour_modele
from ..schemas import (
    AppareilCreate,
    AppareilOut,
    SyncMutationResult,
    SyncPullResponse,
    SyncPushRequest,
    SyncPushResponse,
)

router = APIRouter(prefix="/sync", tags=["sync"])

# Tables synchronisées (hors commandes/livraisons/stock — exclus du v1 applicatif)
SYNC_TABLES = [
    "point_vente",
    "refrigerateur",
    "affectation_equipement",
    "reclamation",
    "intervention",
    "audit",
    "resultat_audit",
    "action_corrective",
    "piece_jointe",
    "contrat",
]


async def _fetch_sync_table(conn, table: str, curseur_sql, overlap: int):
    """Pull d'une table. point_vente expose lat/lon (geom PostGIS non exploitable côté mobile)."""
    if table == "point_vente":
        sql = """
            SELECT pv.*,
                   ST_Y(pv.geom::geometry) AS lat,
                   ST_X(pv.geom::geometry) AS lon
            FROM point_vente pv
        """
        if curseur_sql is None:
            return await conn.fetch(sql)
        return await conn.fetch(
            sql
            + """
            WHERE pv.updated_at > ($1::timestamptz - make_interval(secs => $2))
            ORDER BY pv.updated_at, pv.id
            """,
            curseur_sql,
            overlap,
        )
    # Conservateurs : marque / modèle / volume joints (référentiel hors SYNC_TABLES
    # incrémental — le mobile en a besoin hors ligne pour les combos).
    if table == "refrigerateur":
        sql = """
            SELECT r.*,
                   m.marque,
                   m.modele,
                   COALESCE(r.volume_litres, m.volume_litres) AS volume_litres
            FROM refrigerateur r
            LEFT JOIN modele_refrigerateur m ON m.id = r.modele_id
        """
        if curseur_sql is None:
            return await conn.fetch(sql)
        return await conn.fetch(
            sql
            + """
            WHERE r.updated_at > ($1::timestamptz - make_interval(secs => $2))
            ORDER BY r.updated_at, r.id
            """,
            curseur_sql,
            overlap,
        )
    if curseur_sql is None:
        return await conn.fetch(f"SELECT * FROM {table}")
    return await conn.fetch(
        f"""
        SELECT * FROM {table}
        WHERE updated_at > ($1::timestamptz - make_interval(secs => $2))
        ORDER BY updated_at, id
        """,
        curseur_sql,
        overlap,
    )


def _serialize_row(row) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for k, v in dict(row).items():
        if v is None or isinstance(v, (bool, int, float)):
            out[k] = v
        elif isinstance(v, datetime):
            out[k] = v.isoformat()
        elif isinstance(v, date):
            out[k] = v.isoformat()
        elif isinstance(v, UUID):
            out[k] = str(v)
        elif isinstance(v, str):
            out[k] = v
        elif type(v).__name__ == "Range" or (
            hasattr(v, "lower")
            and hasattr(v, "upper")
            and not callable(getattr(v, "lower", None))
        ):
            debut = v.lower.isoformat() if v.lower else None
            fin = (
                None
                if getattr(v, "upper_inf", True)
                else (v.upper.isoformat() if v.upper else None)
            )
            out[k] = {"debut": debut, "fin": fin}
        elif isinstance(v, (dict, list)):
            out[k] = v
        else:
            try:
                json.dumps(v)
                out[k] = v
            except TypeError:
                out[k] = str(v)
    return out


@router.post("/appareils", response_model=AppareilOut, status_code=201)
async def register_appareil(
    body: AppareilCreate, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    plateforme = body.plateforme.strip().upper()
    if plateforme not in ("ANDROID", "IOS"):
        raise HTTPException(400, "plateforme doit être ANDROID ou IOS")
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO appareil (code, utilisateur_id, libelle, plateforme, version_appli)
                VALUES ($1,$2,$3,$4,$5)
                RETURNING id, code, utilisateur_id, libelle, plateforme, version_appli,
                          statut, dernier_sync
                """,
                body.code.upper(),
                user.id,
                body.libelle,
                plateforme,
                body.version_appli,
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    return AppareilOut(**dict(row))


@router.get("/appareils", response_model=list[AppareilOut])
async def list_appareils(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, code, utilisateur_id, libelle, plateforme, version_appli,
                   statut, dernier_sync
            FROM appareil ORDER BY code
            """
        )
    return [AppareilOut(**dict(r)) for r in rows]


@router.get("/pull", response_model=SyncPullResponse)
async def sync_pull(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    since: datetime | None = None,
    appareil_id: UUID | None = None,
):
    settings = get_settings()
    overlap = settings.sync_overlap_seconds
    now = datetime.now(timezone.utc)
    curseur_sql = since
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        if appareil_id:
            statut = await conn.fetchval(
                "SELECT statut FROM appareil WHERE id = $1", appareil_id
            )
            if statut is None:
                raise HTTPException(404, "Appareil introuvable")
            if statut == "REVOQUE":
                raise HTTPException(status.HTTP_403_FORBIDDEN, "Appareil révoqué")

        tables: dict[str, list[dict[str, Any]]] = {}
        for table in SYNC_TABLES:
            rows = await _fetch_sync_table(conn, table, curseur_sql, overlap)
            tables[table] = [_serialize_row(r) for r in rows]

        # Visites : tirage sur recu_le
        if curseur_sql is None:
            visites = await conn.fetch("SELECT * FROM visite_equipement")
        else:
            visites = await conn.fetch(
                """
                SELECT * FROM visite_equipement
                WHERE recu_le > ($1::timestamptz - make_interval(secs => $2))
                ORDER BY recu_le, id
                """,
                curseur_sql,
                overlap,
            )
        tables["visite_equipement"] = [_serialize_row(r) for r in visites]

        # Référentiels sans updated_at — tirage complet à chaque pull
        modeles = await conn.fetch("SELECT * FROM modele_audit WHERE actif = true")
        tables["modele_audit"] = [_serialize_row(r) for r in modeles]
        criteres = await conn.fetch("SELECT * FROM critere_audit ORDER BY ordre, code")
        tables["critere_audit"] = [_serialize_row(r) for r in criteres]
        # Combos mobile hors ligne (marque/modèle réels, pas un libellé générique)
        modeles_frigo = await conn.fetch(
            "SELECT id, marque, modele, volume_litres, "
            "volume_min_litres, volume_max_litres, catalogue "
            "FROM modele_refrigerateur "
            "ORDER BY catalogue DESC, marque, modele"
        )
        tables["modele_refrigerateur"] = [_serialize_row(r) for r in modeles_frigo]
        villes = await conn.fetch(
            "SELECT id, code, nom, delegation_id FROM ville ORDER BY nom"
        )
        tables["ville"] = [_serialize_row(r) for r in villes]

        # Notifications destinées à l'utilisateur
        if curseur_sql is None:
            notifs = await conn.fetch(
                "SELECT * FROM notification WHERE destinataire_id = $1", user.id
            )
        else:
            notifs = await conn.fetch(
                """
                SELECT * FROM notification
                WHERE destinataire_id = $1
                  AND cree_le > ($2::timestamptz - make_interval(secs => $3))
                ORDER BY cree_le, id
                """,
                user.id,
                curseur_sql,
                overlap,
            )
        tables["notification"] = [_serialize_row(r) for r in notifs]

        if appareil_id:
            await conn.execute(
                "UPDATE appareil SET dernier_sync = $2 WHERE id = $1",
                appareil_id,
                now,
            )

    return SyncPullResponse(curseur=now, tables=tables)


async def _apply_mutation(conn, user: CurrentUser, typ: str, payload: dict) -> dict:
    """Applique une mutation push ; retourne un dict résultat sérialisable."""
    if typ == "visite.create":
        vid = UUID(payload.get("id") or str(uuid4()))
        await conn.execute(
            """
            INSERT INTO visite_equipement
              (id, affectation_id, geom, precision_gps_m, date_visite, utilisateur_id, commentaire)
            VALUES ($1,$2, ST_SetSRID(ST_MakePoint($3,$4),4326)::geography, $5,$6,$7,$8)
            ON CONFLICT (id) DO NOTHING
            """,
            vid,
            UUID(payload["affectation_id"]),
            float(payload["lon"]),
            float(payload["lat"]),
            payload.get("precision_gps_m"),
            datetime.fromisoformat(payload["date_visite"]),
            user.id,
            payload.get("commentaire"),
        )
        return {"id": str(vid)}

    if typ == "reclamation.create":
        rid = UUID(payload.get("id") or str(uuid4()))
        await conn.execute(
            """
            INSERT INTO reclamation
              (id, reference, affectation_id, declaree_par, description, priorite, client_cree_le)
            VALUES ($1,$2,$3,$4,$5,$6,$7)
            ON CONFLICT (id) DO NOTHING
            """,
            rid,
            payload["reference"],
            UUID(payload["affectation_id"]),
            user.id,
            payload["description"],
            payload.get("priorite", "NORMALE"),
            datetime.fromisoformat(payload["client_cree_le"])
            if payload.get("client_cree_le")
            else None,
        )
        return {"id": str(rid)}

    if typ == "revendeur_detaille.create":
        rid = UUID(payload.get("id") or str(uuid4()))
        gros_id = payload.get("revendeur_gros_id") or (
            str(user.revendeur_gros_id) if user.revendeur_gros_id else None
        )
        if gros_id is None:
            raise ValueError("revendeur_gros_id requis")
        await conn.execute(
            """
            INSERT INTO revendeur_detaille
              (id, code, raison_sociale, responsable, adresse, telephone, email, revendeur_gros_id)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
            ON CONFLICT (id) DO NOTHING
            """,
            rid,
            payload["code"],
            payload["raison_sociale"],
            payload.get("responsable"),
            payload.get("adresse"),
            payload.get("telephone"),
            payload.get("email"),
            UUID(str(gros_id)),
        )
        return {"id": str(rid)}

    if typ == "revendeur_detaille.update":
        rid = UUID(payload["id"])
        await conn.execute(
            """
            UPDATE revendeur_detaille SET
              raison_sociale = COALESCE($2, raison_sociale),
              responsable = COALESCE($3, responsable),
              adresse = COALESCE($4, adresse),
              telephone = COALESCE($5, telephone),
              email = COALESCE($6, email),
              actif = COALESCE($7, actif)
            WHERE id = $1
            """,
            rid,
            payload.get("raison_sociale"),
            payload.get("responsable"),
            payload.get("adresse"),
            payload.get("telephone"),
            payload.get("email"),
            payload.get("actif"),
        )
        return {"id": str(rid)}

    if typ == "refrigerateur.create":
        rid = UUID(payload.get("id") or str(uuid4()))
        gros_id = payload.get("revendeur_gros_id") or (
            str(user.revendeur_gros_id) if user.revendeur_gros_id else None
        )
        if gros_id is None:
            raise ValueError("revendeur_gros_id requis")
        serie = payload["numero_serie"]
        # Double tap / doublon offline : même id ou même n° série → no-op.
        existing = await conn.fetchval(
            "SELECT id FROM refrigerateur WHERE id = $1 OR numero_serie = $2",
            rid,
            serie,
        )
        if existing:
            return {"id": str(existing)}
        modele_id = UUID(payload["modele_id"])
        try:
            volume = await volume_pour_modele(
                conn, modele_id, payload.get("volume_litres")
            )
        except HTTPException as exc:
            raise ValueError(str(exc.detail)) from exc
        await conn.execute(
            """
            INSERT INTO refrigerateur
              (id, numero_serie, modele_id, volume_litres, date_acquisition, etat, revendeur_gros_id)
            VALUES ($1,$2,$3,$4,$5,$6,$7)
            """,
            rid,
            serie,
            modele_id,
            volume,
            payload.get("date_acquisition"),
            payload.get("etat", "NOUVEAU"),
            UUID(str(gros_id)),
        )
        return {"id": str(rid)}

    if typ == "refrigerateur.delete":
        rid = UUID(payload["id"])
        active = await conn.fetchval(
            """
            SELECT 1 FROM affectation_equipement
            WHERE refrigerateur_id = $1 AND periode @> CURRENT_DATE
            """,
            rid,
        )
        if active:
            raise ValueError(
                "Conservateur encore affecté — clôturez l'affectation d'abord"
            )
        await conn.execute("DELETE FROM refrigerateur WHERE id = $1", rid)
        return {"id": str(rid)}

    if typ == "refrigerateur.update":
        rid = UUID(payload["id"])
        version = int(payload["version"])
        cur = await conn.fetchval(
            "SELECT version FROM refrigerateur WHERE id = $1", rid
        )
        if cur is None:
            raise ValueError("Conservateur introuvable")
        if cur != version:
            raise ConflictError("Conflit de version refrigerateur")
        modele_id = (
            UUID(payload["modele_id"])
            if payload.get("modele_id")
            else await conn.fetchval(
                "SELECT modele_id FROM refrigerateur WHERE id = $1", rid
            )
        )
        volume = None
        if payload.get("volume_litres") is not None or payload.get("modele_id"):
            try:
                volume = await volume_pour_modele(
                    conn, modele_id, payload.get("volume_litres")
                )
            except HTTPException as exc:
                raise ValueError(str(exc.detail)) from exc
        await conn.execute(
            """
            UPDATE refrigerateur SET
              etat = COALESCE($2, etat),
              modele_id = COALESCE($3, modele_id),
              date_acquisition = COALESCE($4, date_acquisition),
              volume_litres = COALESCE($5, volume_litres)
            WHERE id = $1
            """,
            rid,
            payload.get("etat"),
            UUID(payload["modele_id"]) if payload.get("modele_id") else None,
            payload.get("date_acquisition"),
            volume,
        )
        return {"id": str(rid)}

    if typ == "affectation_equipement.create":
        aid = UUID(payload.get("id") or str(uuid4()))
        debut = payload.get("date_debut")
        await conn.execute(
            """
            INSERT INTO affectation_equipement
              (id, refrigerateur_id, point_vente_id, periode)
            VALUES ($1,$2,$3, daterange($4::date, NULL, '[)'))
            ON CONFLICT (id) DO NOTHING
            """,
            aid,
            UUID(payload["refrigerateur_id"]),
            UUID(payload["point_vente_id"]),
            debut,
        )
        return {"id": str(aid)}

    if typ == "contrat.create":
        cid = UUID(payload.get("id") or str(uuid4()))
        await conn.execute(
            """
            INSERT INTO contrat
              (id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
               date_signature, date_fin, statut)
            VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
            ON CONFLICT (id) DO NOTHING
            """,
            cid,
            payload["reference"],
            payload.get("type_contrat", "EQUIPEMENT"),
            UUID(payload["revendeur_gros_id"])
            if payload.get("revendeur_gros_id")
            else None,
            UUID(payload["revendeur_detaille_id"])
            if payload.get("revendeur_detaille_id")
            else None,
            payload.get("date_signature"),
            payload.get("date_fin"),
            payload.get("statut", "BROUILLON"),
        )
        return {"id": str(cid)}

    if typ == "intervention.create":
        iid = UUID(payload.get("id") or str(uuid4()))
        await conn.execute(
            """
            INSERT INTO intervention
              (id, reclamation_id, affectation_id, technicien_id, type_intervention,
               date_planifiee, client_cree_le)
            VALUES ($1,$2,$3,$4,$5,$6,$7)
            ON CONFLICT (id) DO NOTHING
            """,
            iid,
            UUID(payload["reclamation_id"]) if payload.get("reclamation_id") else None,
            UUID(payload["affectation_id"]),
            UUID(payload["technicien_id"]),
            payload.get("type_intervention", "CORRECTIVE"),
            payload.get("date_planifiee"),
            datetime.fromisoformat(payload["client_cree_le"])
            if payload.get("client_cree_le")
            else None,
        )
        return {"id": str(iid)}

    if typ == "audit.create":
        aid = UUID(payload.get("id") or str(uuid4()))
        await conn.execute(
            """
            INSERT INTO audit
              (id, reference, modele_id, point_vente_id, auditeur_id, date_planifiee)
            VALUES ($1,$2,$3,$4,$5,$6)
            ON CONFLICT (id) DO NOTHING
            """,
            aid,
            payload["reference"],
            UUID(payload["modele_id"]),
            UUID(payload["point_vente_id"]),
            UUID(payload["auditeur_id"]),
            payload.get("date_planifiee"),
        )
        return {"id": str(aid)}

    if typ == "point_vente.create":
        pid = UUID(payload.get("id") or str(uuid4()))
        lon = payload.get("lon")
        lat = payload.get("lat")
        if lon is not None and lat is not None:
            await conn.execute(
                """
                INSERT INTO point_vente
                  (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
                   telephone, email, superficie, contrat_numero, contrat_date, geom)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,
                        ST_SetSRID(ST_MakePoint($13,$14),4326)::geography)
                ON CONFLICT (id) DO NOTHING
                """,
                pid,
                payload["code"],
                payload["nom"],
                payload.get("type_point_vente", "EPICERIE"),
                payload.get("adresse"),
                UUID(payload["ville_id"]),
                UUID(payload["revendeur_detaille_id"]),
                payload.get("telephone"),
                payload.get("email"),
                payload.get("superficie"),
                payload.get("contrat_numero"),
                payload.get("contrat_date"),
                float(lon),
                float(lat),
            )
        else:
            await conn.execute(
                """
                INSERT INTO point_vente
                  (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id,
                   telephone, email, superficie, contrat_numero, contrat_date)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12)
                ON CONFLICT (id) DO NOTHING
                """,
                pid,
                payload["code"],
                payload["nom"],
                payload.get("type_point_vente", "EPICERIE"),
                payload.get("adresse"),
                UUID(payload["ville_id"]),
                UUID(payload["revendeur_detaille_id"]),
                payload.get("telephone"),
                payload.get("email"),
                payload.get("superficie"),
                payload.get("contrat_numero"),
                payload.get("contrat_date"),
            )
        return {"id": str(pid)}

    if typ == "point_vente.update":
        pid = UUID(payload["id"])
        version = int(payload["version"])
        cur = await conn.fetchval(
            "SELECT version FROM point_vente WHERE id = $1", pid
        )
        if cur is None:
            raise ValueError("Point de vente introuvable")
        if cur != version:
            raise ConflictError("Conflit de version point_vente")
        lon = payload.get("lon")
        lat = payload.get("lat")
        if lon is not None and lat is not None:
            await conn.execute(
                """
                UPDATE point_vente SET
                  nom = COALESCE($2, nom),
                  adresse = COALESCE($3, adresse),
                  telephone = COALESCE($4, telephone),
                  actif = COALESCE($5, actif),
                  contrat_numero = COALESCE($6, contrat_numero),
                  contrat_date = COALESCE($7, contrat_date),
                  geom = ST_SetSRID(ST_MakePoint($8,$9),4326)::geography
                WHERE id = $1
                """,
                pid,
                payload.get("nom"),
                payload.get("adresse"),
                payload.get("telephone"),
                payload.get("actif"),
                payload.get("contrat_numero"),
                payload.get("contrat_date"),
                float(lon),
                float(lat),
            )
        else:
            await conn.execute(
                """
                UPDATE point_vente SET
                  nom = COALESCE($2, nom),
                  adresse = COALESCE($3, adresse),
                  telephone = COALESCE($4, telephone),
                  actif = COALESCE($5, actif),
                  contrat_numero = COALESCE($6, contrat_numero),
                  contrat_date = COALESCE($7, contrat_date)
                WHERE id = $1
                """,
                pid,
                payload.get("nom"),
                payload.get("adresse"),
                payload.get("telephone"),
                payload.get("actif"),
                payload.get("contrat_numero"),
                payload.get("contrat_date"),
            )
        return {"id": str(pid)}

    if typ == "notification.lue":
        nid = UUID(payload["id"])
        await conn.execute(
            "UPDATE notification SET lue_le = NOW() WHERE id = $1 AND destinataire_id = $2",
            nid,
            user.id,
        )
        return {"id": str(nid)}

    if typ == "action_corrective.statut":
        aid = UUID(payload["id"])
        version = int(payload["version"])
        cur = await conn.fetchval(
            "SELECT version FROM action_corrective WHERE id = $1", aid
        )
        if cur is None:
            raise ValueError("Action introuvable")
        if cur != version:
            raise ConflictError("Conflit de version action_corrective")
        await conn.execute(
            """
            UPDATE action_corrective
            SET statut = $2,
                date_realisation = COALESCE($3::timestamptz, date_realisation),
                commentaire = COALESCE($4, commentaire)
            WHERE id = $1
            """,
            aid,
            payload["statut"],
            payload.get("date_realisation"),
            payload.get("commentaire"),
        )
        return {"id": str(aid)}

    if typ == "intervention.update":
        iid = UUID(payload["id"])
        version = int(payload["version"])
        cur = await conn.fetchrow(
            "SELECT version, technicien_id FROM intervention WHERE id = $1", iid
        )
        if cur is None:
            raise ValueError("Intervention introuvable")
        if cur["version"] != version:
            raise ConflictError("Conflit de version intervention")
        if user.est_technicien and cur["technicien_id"] != user.id:
            raise ValueError("Intervention non assignée à ce technicien")
        fields, args, n = [], [iid], 2
        for col in (
            "statut",
            "date_realisation",
            "rapport",
            "diagnostic",
            "pieces_utilisees",
            "signe_par_nom",
            "signe_le",
        ):
            if col in payload and payload[col] is not None:
                fields.append(f"{col} = ${n}")
                args.append(
                    datetime.fromisoformat(payload[col])
                    if col in ("date_realisation", "signe_le")
                    and isinstance(payload[col], str)
                    else payload[col]
                )
                n += 1
        if not fields:
            raise ValueError("Aucune modification intervention")
        await conn.execute(
            f"UPDATE intervention SET {', '.join(fields)} WHERE id = $1", *args
        )
        return {"id": str(iid)}

    if typ == "audit.update":
        aid = UUID(payload["id"])
        version = int(payload["version"])
        cur = await conn.fetchrow(
            "SELECT version, auditeur_id FROM audit WHERE id = $1", aid
        )
        if cur is None:
            raise ValueError("Audit introuvable")
        if cur["version"] != version:
            raise ConflictError("Conflit de version audit")
        if user.est_auditeur and cur["auditeur_id"] != user.id:
            raise ValueError("Audit non assigné à cet auditeur")
        fields, args, n = [], [aid], 2
        for col in ("statut", "commentaire", "date_realisation"):
            if col in payload and payload[col] is not None:
                fields.append(f"{col} = ${n}")
                args.append(
                    datetime.fromisoformat(payload[col])
                    if col == "date_realisation" and isinstance(payload[col], str)
                    else payload[col]
                )
                n += 1
        if not fields:
            raise ValueError("Aucune modification audit")
        await conn.execute(
            f"UPDATE audit SET {', '.join(fields)} WHERE id = $1", *args
        )
        return {"id": str(aid)}

    if typ == "resultat_audit.upsert":
        rid = UUID(payload.get("id") or str(uuid4()))
        audit_id = UUID(payload["audit_id"])
        critere_id = UUID(payload["critere_id"])
        resultat = payload["resultat"]
        gravite = payload.get("gravite")
        if resultat == "NON_CONFORME" and not gravite:
            raise ValueError("Gravité obligatoire si non conforme")
        if resultat != "NON_CONFORME":
            gravite = None
        await conn.execute(
            """
            UPDATE audit SET statut = 'EN_COURS'
            WHERE id = $1 AND statut = 'PLANIFIE'
            """,
            audit_id,
        )
        existing = await conn.fetchrow(
            """
            SELECT id FROM resultat_audit
            WHERE audit_id = $1 AND critere_id = $2
            """,
            audit_id,
            critere_id,
        )
        if existing:
            await conn.execute(
                """
                UPDATE resultat_audit
                SET resultat = $2, gravite = $3, commentaire = $4
                WHERE id = $1
                """,
                existing["id"],
                resultat,
                gravite,
                payload.get("commentaire"),
            )
            return {"id": str(existing["id"])}
        await conn.execute(
            """
            INSERT INTO resultat_audit
              (id, audit_id, critere_id, resultat, gravite, commentaire, client_cree_le)
            VALUES ($1,$2,$3,$4,$5,$6,$7)
            """,
            rid,
            audit_id,
            critere_id,
            resultat,
            gravite,
            payload.get("commentaire"),
            datetime.fromisoformat(payload["client_cree_le"])
            if payload.get("client_cree_le")
            else None,
        )
        return {"id": str(rid)}

    raise ValueError(f"Type de mutation inconnu : {typ}")


class ConflictError(Exception):
    pass


@router.post("/push", response_model=SyncPushResponse)
async def sync_push(
    body: SyncPushRequest, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    now = datetime.now(timezone.utc)
    resultats: list[SyncMutationResult] = []
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        appareil = await conn.fetchrow(
            "SELECT id, statut, utilisateur_id FROM appareil WHERE id = $1",
            body.appareil_id,
        )
        if appareil is None:
            raise HTTPException(404, "Appareil introuvable")
        if appareil["statut"] == "REVOQUE":
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Appareil révoqué")
        if appareil["utilisateur_id"] != user.id and user.est_gros:
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Appareil non autorisé")

        ecart = None
        if body.horloge_appareil:
            ecart = int((now - body.horloge_appareil).total_seconds())
        await conn.execute(
            """
            UPDATE appareil
            SET dernier_sync = $2,
                ecart_horloge_s = COALESCE($3, ecart_horloge_s),
                version_appli = COALESCE($4, version_appli)
            WHERE id = $1
            """,
            body.appareil_id,
            now,
            ecart,
            body.version_appli,
        )

        for mut in body.mutations:
            existing = await conn.fetchrow(
                """
                SELECT resultat FROM mutation_recue
                WHERE appareil_id = $1 AND cle = $2
                """,
                body.appareil_id,
                mut.cle,
            )
            if existing is not None:
                raw = existing["resultat"]
                if isinstance(raw, str):
                    raw = json.loads(raw)
                resultats.append(
                    SyncMutationResult(
                        cle=mut.cle,
                        statut="deja_recue",
                        resultat=raw,
                    )
                )
                continue

            try:
                res = await _apply_mutation(conn, user, mut.type, mut.payload)
                await conn.execute(
                    """
                    INSERT INTO mutation_recue (appareil_id, cle, type, resultat)
                    VALUES ($1, $2, $3, $4::jsonb)
                    """,
                    body.appareil_id,
                    mut.cle,
                    mut.type,
                    json.dumps(res),
                )
                resultats.append(
                    SyncMutationResult(cle=mut.cle, statut="acceptee", resultat=res)
                )
            except ConflictError as exc:
                resultats.append(
                    SyncMutationResult(
                        cle=mut.cle, statut="conflit", detail=str(exc)
                    )
                )
            except Exception as exc:
                resultats.append(
                    SyncMutationResult(
                        cle=mut.cle, statut="rejetee", detail=str(exc)
                    )
                )

    return SyncPushResponse(resultats=resultats, serveur_maintenant=now)
