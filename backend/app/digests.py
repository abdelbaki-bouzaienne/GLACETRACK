"""Jobs digests e-mail périodiques (SQL + send_email).

CLI ::

    PYTHONPATH=. python -m app.digests --list
    PYTHONPATH=. python -m app.digests --daily
    PYTHONPATH=. python -m app.digests --weekly
    PYTHONPATH=. python -m app.digests --all
    PYTHONPATH=. python -m app.digests --digest affectations_livraison --dry-run

Cron (exemple quotidien 07:00 Africa/Tunis) ::

    0 7 * * * cd /path/backend && ./scripts/run_digests.sh --daily
"""

from __future__ import annotations

import argparse
import asyncio
import html
import json
import logging
import sys
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from typing import Any, Awaitable, Callable
from zoneinfo import ZoneInfo

import asyncpg

from .config import get_settings
from .db import admin_pool, close_pools, connect_pools
from .mail import send_email

logger = logging.getLogger("glacetrack.digests")
TZ = ZoneInfo("Africa/Tunis")

RunFn = Callable[[asyncpg.Connection, bool], Awaitable["DigestResult"]]


@dataclass
class DigestResult:
    name: str
    recipients: int = 0
    sent: int = 0
    skipped_empty: int = 0
    dry_run: bool = False
    details: list[str] = field(default_factory=list)


def _today() -> date:
    return datetime.now(TZ).date()


def _web(path: str) -> str:
    base = get_settings().web_public_url.rstrip("/")
    return f"{base}{path}"


def _fmt_lines(rows: list[str], *, limit: int = 25) -> str:
    if not rows:
        return "(aucun élément)\n"
    shown = rows[:limit]
    extra = len(rows) - len(shown)
    body = "\n".join(f"  • {r}" for r in shown)
    if extra > 0:
        body += f"\n  … et {extra} de plus"
    return body + "\n"


def _text_to_html(body_text: str) -> str:
    """Convertit le corps texte (puces « • ») en HTML simple multipart."""
    blocks: list[str] = []
    list_items: list[str] = []

    def flush_list() -> None:
        nonlocal list_items
        if list_items:
            blocks.append("<ul>" + "".join(list_items) + "</ul>")
            list_items = []

    for raw in body_text.splitlines():
        line = raw.rstrip()
        stripped = line.strip()
        if stripped.startswith("•") or stripped.startswith("…"):
            list_items.append(f"<li>{html.escape(stripped.lstrip('•').strip())}</li>")
            continue
        flush_list()
        if not stripped:
            continue
        # Liens http(s)
        if stripped.startswith("Voir : http"):
            url = stripped.split("Voir : ", 1)[-1].strip()
            blocks.append(
                f'<p><a href="{html.escape(url, quote=True)}">'
                f"Ouvrir dans GLACETRACK</a></p>"
            )
        else:
            blocks.append(f"<p>{html.escape(stripped)}</p>")
    flush_list()
    inner = "\n".join(blocks)
    return (
        "<!DOCTYPE html><html><body "
        'style="font-family:system-ui,Segoe UI,sans-serif;color:#1a1a1a;'
        'line-height:1.45;max-width:640px">'
        f"{inner}"
        '<p style="color:#666;font-size:12px;margin-top:1.5rem">'
        "GLACETRACK — notification automatique</p>"
        "</body></html>"
    )


def _prefs_dict(raw: Any) -> dict[str, bool]:
    if raw is None:
        return {}
    if isinstance(raw, str):
        raw = json.loads(raw)
    return {str(k): bool(v) for k, v in dict(raw).items()}


def _digest_allowed(row: asyncpg.Record, digest: str) -> bool:
    if row.get("email_digests_actifs") is False:
        return False
    prefs = _prefs_dict(row.get("email_prefs"))
    if digest in prefs and prefs[digest] is False:
        return False
    return True


async def _users(
    conn: asyncpg.Connection,
    *,
    digest: str,
    profils: list[str] | None = None,
    profil: str | None = None,
) -> list[asyncpg.Record]:
    if profil:
        profils = [profil]
    assert profils
    rows = await conn.fetch(
        """
        SELECT id, identifiant, nom_complet, email, profil, revendeur_gros_id,
               revendeur_detaille_id, email_digests_actifs, email_format, email_prefs
        FROM utilisateur
        WHERE actif
          AND email IS NOT NULL AND btrim(email) <> ''
          AND COALESCE(email_digests_actifs, TRUE) = TRUE
          AND profil = ANY($1::text[])
        ORDER BY identifiant
        """,
        profils,
    )
    return [r for r in rows if _digest_allowed(r, digest)]


def _dispatch(
    dry_run: bool,
    user: asyncpg.Record | dict[str, Any],
    subject: str,
    body: str,
) -> bool:
    to = user["email"]
    fmt = (user.get("email_format") if hasattr(user, "get") else user["email_format"]) or "html"
    body_html = _text_to_html(body) if fmt == "html" else None
    if dry_run:
        logger.info(
            "dry-run: to=%s format=%s subject=%s\n%s",
            to,
            fmt,
            subject,
            body[:800],
        )
        return True
    return send_email(to, subject, body, body_html=body_html)


# ---- 1. Contrats à expirer -------------------------------------------------


async def digest_contrats_expirer(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "contrats_expirer"
    today = _today()
    horizon = today + timedelta(days=30)
    rows = await conn.fetch(
        """
        SELECT c.reference, c.type_contrat, c.date_fin, c.statut,
               COALESCE(rg.raison_sociale, rd.raison_sociale, '—') AS partie
        FROM contrat c
        LEFT JOIN revendeur_gros rg ON rg.id = c.revendeur_gros_id
        LEFT JOIN revendeur_detaille rd ON rd.id = c.revendeur_detaille_id
        WHERE c.statut = 'ACTIF'
          AND c.date_fin IS NOT NULL
          AND c.date_fin BETWEEN $1 AND $2
        ORDER BY c.date_fin, c.reference
        """,
        today,
        horizon,
    )
    result = DigestResult(name=name, dry_run=dry_run)
    if not rows:
        result.skipped_empty = 1
        result.details.append("aucun contrat à expirer")
        return result

    lines = [
        f"{r['reference']} · {r['partie']} · fin {r['date_fin']} ({r['type_contrat']})"
        for r in rows
    ]
    body = (
        f"Bonjour,\n\n"
        f"{len(rows)} contrat(s) ACTIF expirent entre {today} et {horizon} :\n\n"
        f"{_fmt_lines(lines)}"
        f"\nVoir : {_web('/contrats')}\n\n— GLACETRACK\n"
    )
    users = await _users(
        conn, digest=name, profils=["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"]
    )
    for u in users:
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            f"[GLACETRACK] {len(rows)} contrat(s) à expirer",
            f"Bonjour {u['nom_complet']},\n\n" + body.split("Bonjour,\n\n", 1)[-1],
        ):
            result.sent += 1
    return result


# ---- 2. Interventions technicien -------------------------------------------


async def digest_interventions_tech(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "interventions_tech"
    today = _today()
    tomorrow = today + timedelta(days=1)
    result = DigestResult(name=name, dry_run=dry_run)
    techs = await _users(conn, digest=name, profil="TECHNICIEN")
    for u in techs:
        rows = await conn.fetch(
            """
            SELECT i.type_intervention, i.statut, i.date_planifiee,
                   r.numero_serie,
                   CASE
                     WHEN i.statut = 'EN_COURS' THEN 'en cours'
                     WHEN i.statut = 'PLANIFIEE' AND i.date_planifiee < $2 THEN 'en retard'
                     WHEN i.date_planifiee = $2 THEN 'aujourd''hui'
                     WHEN i.date_planifiee = $3 THEN 'demain'
                     ELSE 'à venir'
                   END AS libelle
            FROM intervention i
            JOIN affectation_equipement ae ON ae.id = i.affectation_id
            JOIN refrigerateur r ON r.id = ae.refrigerateur_id
            WHERE i.technicien_id = $1
              AND i.statut IN ('PLANIFIEE', 'EN_COURS')
              AND (
                i.date_planifiee <= $3
                OR i.statut = 'EN_COURS'
                OR (i.statut = 'PLANIFIEE' AND i.date_planifiee < $2)
              )
            ORDER BY i.date_planifiee, r.numero_serie
            """,
            u["id"],
            today,
            tomorrow,
        )
        if not rows:
            result.skipped_empty += 1
            continue
        lines = [
            f"{r['libelle']} · {r['date_planifiee']} · {r['type_intervention']} · "
            f"conservateur {r['numero_serie']} ({r['statut']})"
            for r in rows
        ]
        body = (
            f"Bonjour {u['nom_complet']},\n\n"
            f"{len(rows)} intervention(s) à traiter :\n\n"
            f"{_fmt_lines(lines)}"
            f"\nVoir : {_web('/interventions')}\n\n— GLACETRACK\n"
        )
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            f"[GLACETRACK] {len(rows)} intervention(s) à traiter",
            body,
        ):
            result.sent += 1
    return result


# ---- 3. Audits auditeur ----------------------------------------------------


async def digest_audits_auditeur(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "audits_auditeur"
    today = _today()
    horizon = today + timedelta(days=7)
    result = DigestResult(name=name, dry_run=dry_run)
    for u in await _users(conn, digest=name, profil="AUDITEUR"):
        rows = await conn.fetch(
            """
            SELECT a.reference, a.date_planifiee, a.statut, pv.code AS pv_code, pv.nom AS pv_nom,
                   CASE
                     WHEN a.statut IN ('PLANIFIE', 'EN_COURS')
                          AND a.date_planifiee < $2
                          AND a.date_realisation IS NULL THEN 'en retard'
                     WHEN a.date_planifiee = $2 THEN 'aujourd''hui'
                     ELSE 'planifié'
                   END AS libelle
            FROM audit a
            JOIN point_vente pv ON pv.id = a.point_vente_id
            WHERE a.auditeur_id = $1
              AND a.statut IN ('PLANIFIE', 'EN_COURS')
              AND (
                a.date_planifiee BETWEEN $2 AND $3
                OR (a.date_planifiee < $2 AND a.date_realisation IS NULL)
              )
            ORDER BY a.date_planifiee, a.reference
            """,
            u["id"],
            today,
            horizon,
        )
        if not rows:
            result.skipped_empty += 1
            continue
        lines = [
            f"{r['libelle']} · {r['date_planifiee']} · {r['reference']} · "
            f"{r['pv_code']} — {r['pv_nom']} ({r['statut']})"
            for r in rows
        ]
        body = (
            f"Bonjour {u['nom_complet']},\n\n"
            f"{len(rows)} audit(s) planifié(s) / en retard :\n\n"
            f"{_fmt_lines(lines)}"
            f"\nVoir : {_web('/audits')}\n\n— GLACETRACK\n"
        )
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            f"[GLACETRACK] {len(rows)} audit(s) à réaliser",
            body,
        ):
            result.sent += 1
    return result


# ---- 4. Réclamations (gros + société) --------------------------------------


async def digest_reclamations(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "reclamations"
    age = get_settings().digest_reclamation_age_jours
    result = DigestResult(name=name, dry_run=dry_run)

    # Société : EN_COURS + OUVERTES anciennes
    soc_rows = await conn.fetch(
        """
        SELECT r.reference, r.statut, r.priorite, r.date_creation::date AS cree_le,
               pv.code AS pv_code
        FROM reclamation r
        JOIN affectation_equipement ae ON ae.id = r.affectation_id
        JOIN point_vente pv ON pv.id = ae.point_vente_id
        WHERE r.statut IN ('OUVERTE', 'EN_COURS')
        ORDER BY r.date_creation
        """
    )
    if soc_rows:
        lines = [
            f"{r['reference']} · {r['statut']} · {r['priorite']} · "
            f"PdV {r['pv_code']} · depuis {r['cree_le']}"
            for r in soc_rows
        ]
        body_tail = (
            f"{len(soc_rows)} réclamation(s) ouvertes / en cours :\n\n"
            f"{_fmt_lines(lines)}"
            f"\nVoir : {_web('/reclamations')}\n\n— GLACETRACK\n"
        )
        for u in await _users(
            conn, digest=name, profils=["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"]
        ):
            result.recipients += 1
            if _dispatch(dry_run, u,
                f"[GLACETRACK] {len(soc_rows)} réclamation(s) à suivre",
                f"Bonjour {u['nom_complet']},\n\n" + body_tail,
            ):
                result.sent += 1
    else:
        result.skipped_empty += 1

    # Gros : OUVERTES non confirmées dans leur périmètre frigo
    for u in await _users(conn, digest=name, profil="RESPONSABLE_REVENDEUR_GROS"):
        if not u["revendeur_gros_id"]:
            result.skipped_empty += 1
            continue
        rows = await conn.fetch(
            """
            SELECT r.reference, r.statut, r.priorite, r.date_creation::date AS cree_le,
                   r.confirmation_ok, pv.code AS pv_code,
                   (CURRENT_DATE - r.date_creation::date) AS age_j
            FROM reclamation r
            JOIN affectation_equipement ae ON ae.id = r.affectation_id
            JOIN refrigerateur fr ON fr.id = ae.refrigerateur_id
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            WHERE fr.revendeur_gros_id = $1
              AND r.statut = 'OUVERTE'
              AND (r.confirmation_ok IS DISTINCT FROM TRUE)
            ORDER BY r.date_creation
            """,
            u["revendeur_gros_id"],
        )
        # Also include old EN_COURS for awareness
        old = await conn.fetch(
            """
            SELECT r.reference, r.statut, r.priorite, r.date_creation::date AS cree_le,
                   pv.code AS pv_code,
                   (CURRENT_DATE - r.date_creation::date) AS age_j
            FROM reclamation r
            JOIN affectation_equipement ae ON ae.id = r.affectation_id
            JOIN refrigerateur fr ON fr.id = ae.refrigerateur_id
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            WHERE fr.revendeur_gros_id = $1
              AND r.statut IN ('OUVERTE', 'EN_COURS')
              AND (CURRENT_DATE - r.date_creation::date) >= $2
            ORDER BY r.date_creation
            """,
            u["revendeur_gros_id"],
            age,
        )
        # Merge by reference
        by_ref: dict[str, Any] = {}
        for r in list(rows) + list(old):
            by_ref[r["reference"]] = r
        merged = list(by_ref.values())
        if not merged:
            result.skipped_empty += 1
            continue
        lines = [
            f"{r['reference']} · {r['statut']} · {r['priorite']} · "
            f"PdV {r['pv_code']} · âge {r.get('age_j', '?')} j"
            for r in merged
        ]
        body = (
            f"Bonjour {u['nom_complet']},\n\n"
            f"{len(merged)} réclamation(s) dans votre périmètre "
            f"(ouvertes à valider / âgées ≥ {age} j) :\n\n"
            f"{_fmt_lines(lines)}"
            f"\nVoir : {_web('/reclamations')}\n\n— GLACETRACK\n"
        )
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            f"[GLACETRACK] {len(merged)} réclamation(s) périmètre",
            body,
        ):
            result.sent += 1
    return result


# ---- 5. Affectations à confirmer / exécuter --------------------------------


async def digest_affectations_livraison(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "affectations_livraison"
    result = DigestResult(name=name, dry_run=dry_run)
    for u in await _users(conn, digest=name, profil="RESPONSABLE_REVENDEUR_GROS"):
        if not u["revendeur_gros_id"]:
            result.skipped_empty += 1
            continue
        rows = await conn.fetch(
            """
            SELECT r.numero_serie, pv.code AS pv_code, pv.nom AS pv_nom,
                   lower(ae.periode) AS debut,
                   ae.confirme_le, ae.execute_le,
                   CASE
                     WHEN ae.confirme_le IS NULL THEN 'à confirmer'
                     WHEN ae.execute_le IS NULL THEN 'à exécuter'
                     ELSE 'ok'
                   END AS etape
            FROM affectation_equipement ae
            JOIN refrigerateur r ON r.id = ae.refrigerateur_id
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            WHERE r.revendeur_gros_id = $1
              AND ae.periode @> CURRENT_DATE
              AND (ae.confirme_le IS NULL OR ae.execute_le IS NULL)
            ORDER BY lower(ae.periode), r.numero_serie
            """,
            u["revendeur_gros_id"],
        )
        if not rows:
            result.skipped_empty += 1
            continue
        lines = [
            f"{r['etape']} · conservateur {r['numero_serie']} → {r['pv_code']} — {r['pv_nom']} "
            f"(début {r['debut']})"
            for r in rows
        ]
        body = (
            f"Bonjour {u['nom_complet']},\n\n"
            f"{len(rows)} affectation(s) en attente de confirmation / exécution :\n\n"
            f"{_fmt_lines(lines)}"
            f"\nVoir : {_web('/affectations')}\n\n— GLACETRACK\n"
        )
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            f"[GLACETRACK] {len(rows)} affectation(s) à confirmer/exécuter",
            body,
        ):
            result.sent += 1
    return result


# ---- 6. Synthèse réseau (hebdo) --------------------------------------------


async def digest_synthese_reseau(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "synthese_reseau"
    result = DigestResult(name=name, dry_run=dry_run)
    stats = await conn.fetchrow(
        """
        SELECT
          (SELECT count(*) FROM point_vente WHERE actif) AS nb_pdv,
          (SELECT count(*) FROM refrigerateur) AS nb_frigos,
          (SELECT coalesce(sum(COALESCE(r.volume_litres, m.volume_litres)),0)
             FROM refrigerateur r JOIN modele_refrigerateur m ON m.id = r.modele_id
          ) AS litres,
          (SELECT count(*) FROM reclamation WHERE statut IN ('OUVERTE','EN_COURS')) AS rec_ouvertes,
          (SELECT count(*) FROM intervention
             WHERE statut IN ('PLANIFIEE','EN_COURS')
               AND date_planifiee < CURRENT_DATE) AS interv_retard,
          (SELECT count(*) FROM audit
             WHERE statut IN ('PLANIFIE','EN_COURS')
               AND date_planifiee < CURRENT_DATE
               AND date_realisation IS NULL) AS audits_retard,
          (SELECT count(*) FROM affectation_equipement ae
             WHERE ae.periode @> CURRENT_DATE
               AND (ae.confirme_le IS NULL OR ae.execute_le IS NULL)
          ) AS aff_attente
        """
    )
    body_tail = (
        f"Synthèse réseau (semaine) :\n\n"
        f"  • Points de vente actifs : {stats['nb_pdv']}\n"
        f"  • Conservateurs : {stats['nb_frigos']} · {stats['litres']} L\n"
        f"  • Réclamations ouvertes/en cours : {stats['rec_ouvertes']}\n"
        f"  • Interventions en retard : {stats['interv_retard']}\n"
        f"  • Audits en retard : {stats['audits_retard']}\n"
        f"  • Affectations livraison en attente : {stats['aff_attente']}\n"
        f"\nVoir : {_web('/')} · {_web('/carte')}\n\n— GLACETRACK\n"
    )
    users = await _users(
        conn, digest=name, profils=["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"]
    )
    if not users:
        result.skipped_empty = 1
        return result
    for u in users:
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            "[GLACETRACK] Synthèse hebdomadaire réseau",
            f"Bonjour {u['nom_complet']},\n\n" + body_tail,
        ):
            result.sent += 1
    return result


# ---- 7. Portail détaillant -------------------------------------------------


async def digest_detaille_reclamations(
    conn: asyncpg.Connection, dry_run: bool
) -> DigestResult:
    name = "detaille_reclamations"
    today = _today()
    horizon = today + timedelta(days=7)
    result = DigestResult(name=name, dry_run=dry_run)
    for u in await _users(conn, digest=name, profil="RESPONSABLE_REVENDEUR_DETAILLE"):
        if not u["revendeur_detaille_id"]:
            result.skipped_empty += 1
            continue
        recs = await conn.fetch(
            """
            SELECT r.reference, r.statut, r.priorite, r.date_creation::date AS cree_le
            FROM reclamation r
            JOIN affectation_equipement ae ON ae.id = r.affectation_id
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            WHERE pv.revendeur_detaille_id = $1
              AND r.statut IN ('OUVERTE', 'EN_COURS', 'RESOLUE')
            ORDER BY r.date_creation DESC
            LIMIT 30
            """,
            u["revendeur_detaille_id"],
        )
        intervs = await conn.fetch(
            """
            SELECT i.type_intervention, i.statut, i.date_planifiee, r.numero_serie
            FROM intervention i
            JOIN affectation_equipement ae ON ae.id = i.affectation_id
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            JOIN refrigerateur r ON r.id = ae.refrigerateur_id
            WHERE pv.revendeur_detaille_id = $1
              AND i.statut IN ('PLANIFIEE', 'EN_COURS')
              AND i.date_planifiee BETWEEN $2 AND $3
            ORDER BY i.date_planifiee
            """,
            u["revendeur_detaille_id"],
            today,
            horizon,
        )
        if not recs and not intervs:
            result.skipped_empty += 1
            continue
        parts = [f"Bonjour {u['nom_complet']},\n"]
        if recs:
            lines = [
                f"{r['reference']} · {r['statut']} · {r['priorite']} · {r['cree_le']}"
                for r in recs
            ]
            parts.append(
                f"\nVos réclamations ({len(recs)}) :\n{_fmt_lines(lines)}"
            )
        if intervs:
            lines = [
                f"{r['date_planifiee']} · {r['type_intervention']} · "
                f"conservateur {r['numero_serie']} ({r['statut']})"
                for r in intervs
            ]
            parts.append(
                f"\nInterventions planifiées ({len(intervs)}) :\n{_fmt_lines(lines)}"
            )
        parts.append(f"\nVoir : {_web('/reclamations')}\n\n— GLACETRACK\n")
        body = "".join(parts)
        result.recipients += 1
        if _dispatch(
            dry_run,
            u,
            "[GLACETRACK] Suivi réclamations / interventions",
            body,
        ):
            result.sent += 1
    return result


# ---- Registry --------------------------------------------------------------

DIGESTS: dict[str, dict[str, Any]] = {
    "contrats_expirer": {
        "cadence": "daily",
        "title": "Contrats à expirer (société)",
        "run": digest_contrats_expirer,
    },
    "interventions_tech": {
        "cadence": "daily",
        "title": "Interventions technicien",
        "run": digest_interventions_tech,
    },
    "audits_auditeur": {
        "cadence": "daily",
        "title": "Audits auditeur",
        "run": digest_audits_auditeur,
    },
    "reclamations": {
        "cadence": "daily",
        "title": "Réclamations (gros + société)",
        "run": digest_reclamations,
    },
    "affectations_livraison": {
        "cadence": "daily",
        "title": "Affectations à confirmer/exécuter (gros)",
        "run": digest_affectations_livraison,
    },
    "synthese_reseau": {
        "cadence": "weekly",
        "title": "Synthèse réseau (société)",
        "run": digest_synthese_reseau,
    },
    "detaille_reclamations": {
        "cadence": "weekly",
        "title": "Portail détaillant — réclamations / interventions",
        "run": digest_detaille_reclamations,
    },
}


async def run_one(name: str, *, dry_run: bool = False) -> DigestResult:
    if name not in DIGESTS:
        raise KeyError(f"Digest inconnu: {name}")
    fn: RunFn = DIGESTS[name]["run"]
    await connect_pools()
    try:
        async with admin_pool().acquire() as conn:
            return await fn(conn, dry_run)
    finally:
        await close_pools()


async def run_many(
    names: list[str], *, dry_run: bool = False
) -> list[DigestResult]:
    await connect_pools()
    try:
        out: list[DigestResult] = []
        async with admin_pool().acquire() as conn:
            for name in names:
                fn: RunFn = DIGESTS[name]["run"]
                logger.info("digest start: %s", name)
                res = await fn(conn, dry_run)
                logger.info(
                    "digest done: %s recipients=%s sent=%s empty=%s",
                    res.name,
                    res.recipients,
                    res.sent,
                    res.skipped_empty,
                )
                out.append(res)
        return out
    finally:
        await close_pools()


def names_for_cadence(cadence: str) -> list[str]:
    return [k for k, v in DIGESTS.items() if v["cadence"] == cadence]


def _is_monday() -> bool:
    return _today().weekday() == 0


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        prog="python -m app.digests",
        description="Exécute les digests e-mail GLACETRACK (SQL + send_email).",
    )
    p.add_argument("--list", action="store_true", help="Lister les digests")
    p.add_argument(
        "--digest",
        action="append",
        dest="digests",
        metavar="NAME",
        help="Exécuter un digest (répétable)",
    )
    p.add_argument("--daily", action="store_true", help="Tous les digests quotidiens")
    p.add_argument("--weekly", action="store_true", help="Tous les digests hebdomadaires")
    p.add_argument("--all", action="store_true", help="Tous les digests")
    p.add_argument(
        "--force-weekly",
        action="store_true",
        help="Avec --daily/--all : inclure les hebdo hors lundi",
    )
    p.add_argument(
        "--dry-run",
        action="store_true",
        help="Ne pas appeler SMTP / stub : journalise seulement le contenu",
    )
    p.add_argument("-v", "--verbose", action="store_true")
    return p


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
    )
    if args.list:
        for k, meta in DIGESTS.items():
            print(f"{k:28} [{meta['cadence']:7}] {meta['title']}")
        return 0

    names: list[str] = []
    if args.digests:
        for n in args.digests:
            if n not in DIGESTS:
                print(f"Digest inconnu: {n}", file=sys.stderr)
                return 2
            names.append(n)
    if args.daily or args.all:
        names.extend(names_for_cadence("daily"))
        if args.all or args.force_weekly or _is_monday():
            names.extend(names_for_cadence("weekly"))
    elif args.weekly:
        names.extend(names_for_cadence("weekly"))

    # dedupe preserve order
    seen: set[str] = set()
    ordered: list[str] = []
    for n in names:
        if n not in seen:
            seen.add(n)
            ordered.append(n)

    if not ordered:
        build_parser().print_help()
        return 1

    results = asyncio.run(run_many(ordered, dry_run=args.dry_run))
    print("\nRésumé digests:")
    for r in results:
        flag = " dry-run" if r.dry_run else ""
        print(
            f"  {r.name}: destinataires={r.recipients} envoyés={r.sent} "
            f"vides={r.skipped_empty}{flag}"
        )
        for d in r.details:
            print(f"    - {d}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
