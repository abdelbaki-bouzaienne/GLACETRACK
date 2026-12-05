from __future__ import annotations

import io
from datetime import datetime, timezone
from typing import Annotated
from uuid import UUID, uuid4

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.responses import Response

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user, require_gros_or_societe
from ..write_errors import http_from_postgres
from ..schemas import (
    ContratCreate,
    ContratOut,
    ContratSignatureCreate,
    ContratSignatureOut,
    ContratUpdate,
)
from ..services.storage import abs_path_for_db, save_bytes

router = APIRouter(tags=["contrats"])

CONTRAT_COLS = """
id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
date_signature, date_fin, statut, document_id, updated_at, version
"""


@router.get("/contrats", response_model=list[ContratOut])
async def list_contrats(user: Annotated[CurrentUser, Depends(get_current_user)]):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        if user.est_detaille and user.revendeur_detaille_id:
            rows = await conn.fetch(
                f"""
                SELECT {CONTRAT_COLS}
                FROM contrat
                WHERE revendeur_detaille_id = $1
                ORDER BY reference
                """,
                user.revendeur_detaille_id,
            )
        else:
            rows = await conn.fetch(
                f"SELECT {CONTRAT_COLS} FROM contrat ORDER BY reference"
            )
    return [ContratOut(**dict(r)) for r in rows]


@router.post("/contrats", response_model=ContratOut, status_code=201)
async def create_contrat(
    body: ContratCreate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    """Société ou gros : contrats cadre / engagements équipements détaillant."""
    cid = body.id or uuid4()
    if (body.revendeur_gros_id is None) == (body.revendeur_detaille_id is None):
        raise HTTPException(400, "Indiquer exactement un revendeur (gros OU détaillant)")
    # Engagement PdV / frigos → type EQUIPEMENT ou REVENDEUR_DETAILLE côté détaillant
    if body.type_contrat == "EQUIPEMENT" and body.revendeur_detaille_id is None:
        raise HTTPException(400, "Engagement équipements : indiquer le détaillant (PdV)")
    if user.est_gros:
        if body.revendeur_gros_id and body.revendeur_gros_id != user.revendeur_gros_id:
            raise HTTPException(403, "Hors périmètre gros")
        if body.revendeur_gros_id is None and body.revendeur_detaille_id is None:
            raise HTTPException(400, "Détaillant requis")
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            row = await conn.fetchrow(
                f"""
                INSERT INTO contrat
                  (id, reference, type_contrat, revendeur_gros_id, revendeur_detaille_id,
                   date_signature, date_fin, statut)
                VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
                RETURNING {CONTRAT_COLS}
                """,
                cid,
                body.reference,
                body.type_contrat,
                body.revendeur_gros_id,
                body.revendeur_detaille_id,
                body.date_signature,
                body.date_fin,
                body.statut,
            )
        except asyncpg.PostgresError as exc:
            raise http_from_postgres(exc, action="Création du contrat") from exc
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
    if row is None:
        raise HTTPException(
            status.HTTP_403_FORBIDDEN,
            "Création refusée : hors de votre périmètre réseau",
        )
    return ContratOut(**dict(row))


@router.get("/contrats/{contrat_id}", response_model=ContratOut)
async def get_contrat(
    contrat_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            f"SELECT {CONTRAT_COLS} FROM contrat WHERE id = $1",
            contrat_id,
        )
    if row is None:
        raise HTTPException(404, "Contrat introuvable")
    return ContratOut(**dict(row))


@router.patch("/contrats/{contrat_id}", response_model=ContratOut)
async def update_contrat(
    contrat_id: UUID,
    body: ContratUpdate,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        cur = await conn.fetchrow(
            "SELECT version FROM contrat WHERE id = $1", contrat_id
        )
        if cur is None:
            raise HTTPException(404, "Contrat introuvable")
        if cur["version"] != body.version:
            raise HTTPException(status.HTTP_409_CONFLICT, "Conflit de version")
        fields, args, n = [], [contrat_id], 2
        for col, val in [
            ("type_contrat", body.type_contrat),
            ("date_signature", body.date_signature),
            ("date_fin", body.date_fin),
            ("statut", body.statut),
        ]:
            if val is not None:
                fields.append(f"{col} = ${n}")
                args.append(val)
                n += 1
        if not fields:
            raise HTTPException(400, "Aucune modification")
        try:
            await conn.execute(
                f"UPDATE contrat SET {', '.join(fields)} WHERE id = $1", *args
            )
        except Exception as exc:
            raise HTTPException(400, str(exc)) from exc
        row = await conn.fetchrow(
            f"SELECT {CONTRAT_COLS} FROM contrat WHERE id = $1", contrat_id
        )
    return ContratOut(**dict(row))


@router.delete("/contrats/{contrat_id}", status_code=204)
async def delete_contrat(
    contrat_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        # Soft : résiliation plutôt que DELETE physique si signé
        row = await conn.fetchrow(
            """
            UPDATE contrat SET statut = 'RESILIE'
            WHERE id = $1 AND statut IN ('BROUILLON', 'ACTIF')
            RETURNING id
            """,
            contrat_id,
        )
        if row is None:
            raise HTTPException(404, "Contrat introuvable ou déjà clos")


def _build_contrat_pdf(contrat: dict, signatures: list, partie_nom: str) -> bytes:
    from reportlab.lib.pagesizes import A4
    from reportlab.pdfgen import canvas

    buf = io.BytesIO()
    c = canvas.Canvas(buf, pagesize=A4)
    w, h = A4
    y = h - 60
    c.setFont("Helvetica-Bold", 16)
    c.drawString(50, y, "GLACETRACK — Contrat d'engagement")
    y -= 30
    c.setFont("Helvetica", 11)
    lines = [
        f"Référence : {contrat['reference']}",
        f"Type : {contrat['type_contrat']}",
        f"Partie : {partie_nom}",
        f"Statut : {contrat['statut']}",
        f"Date de signature : {contrat['date_signature'] or '—'}",
        f"Date de fin : {contrat['date_fin'] or '—'}",
        "",
        "Engagement : le responsable du point de vente s'engage à utiliser",
        "les équipements frigorifiques mis à disposition exclusivement pour",
        "les produits de la marque, à les entretenir et à signaler toute panne.",
        "",
        "Signatures :",
    ]
    for line in lines:
        c.drawString(50, y, line)
        y -= 18
    for s in signatures:
        c.drawString(
            60,
            y,
            f"- {s['partie']} : {s['signataire_nom']} ({s['fonction'] or '—'}) "
            f"le {s['signe_le']} [{s['mode_signature']}]",
        )
        y -= 16
        if y < 80:
            c.showPage()
            y = h - 60
    y -= 20
    c.setFont("Helvetica-Oblique", 9)
    c.drawString(50, y, f"Généré le {datetime.now(timezone.utc).isoformat()}")
    c.showPage()
    c.save()
    return buf.getvalue()


@router.post("/contrats/{contrat_id}/generer-pdf", response_model=ContratOut)
async def generer_pdf_contrat(
    contrat_id: UUID,
    user: Annotated[CurrentUser, Depends(require_gros_or_societe)],
):
    """Génère un PDF d'engagement, calcule SHA-256 et attache le document au contrat."""
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        contrat = await conn.fetchrow(
            f"SELECT {CONTRAT_COLS} FROM contrat WHERE id = $1", contrat_id
        )
        if contrat is None:
            raise HTTPException(404, "Contrat introuvable")
        sigs = await conn.fetch(
            """
            SELECT partie, signataire_nom, fonction, signe_le, mode_signature
            FROM contrat_signature WHERE contrat_id = $1 ORDER BY signe_le
            """,
            contrat_id,
        )
        partie_nom = "—"
        if contrat["revendeur_detaille_id"]:
            partie_nom = await conn.fetchval(
                "SELECT raison_sociale FROM revendeur_detaille WHERE id = $1",
                contrat["revendeur_detaille_id"],
            ) or "—"
        elif contrat["revendeur_gros_id"]:
            partie_nom = await conn.fetchval(
                "SELECT raison_sociale FROM revendeur_gros WHERE id = $1",
                contrat["revendeur_gros_id"],
            ) or "—"

        pdf_bytes = _build_contrat_pdf(dict(contrat), [dict(s) for s in sigs], partie_nom)
        rel, digest, size = save_bytes(
            pdf_bytes, f"{contrat['reference']}.pdf", "application/pdf"
        )
        chemin = abs_path_for_db(rel)
        doc_id = uuid4()
        await conn.execute(
            """
            INSERT INTO document
              (id, nom_fichier, type_mime, taille_octets, chemin_stockage,
               empreinte_sha256, cree_par)
            VALUES ($1,$2,'application/pdf',$3,$4,$5,$6)
            """,
            doc_id,
            f"{contrat['reference']}.pdf",
            size,
            chemin,
            digest,
            user.id,
        )
        row = await conn.fetchrow(
            f"""
            UPDATE contrat SET document_id = $2
            WHERE id = $1
            RETURNING {CONTRAT_COLS}
            """,
            contrat_id,
            doc_id,
        )
        # Pièce jointe liée au contrat
        await conn.execute(
            """
            INSERT INTO piece_jointe (document_id, categorie, contrat_id, prise_par)
            VALUES ($1, 'CONTRAT', $2, $3)
            """,
            doc_id,
            contrat_id,
            user.id,
        )
    return ContratOut(**dict(row))


@router.get("/contrats/{contrat_id}/pdf")
async def telecharger_pdf_contrat(
    contrat_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    from ..services.storage import resolve_path

    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            """
            SELECT c.reference, d.chemin_stockage, d.nom_fichier, d.type_mime
            FROM contrat c
            LEFT JOIN document d ON d.id = c.document_id
            WHERE c.id = $1
            """,
            contrat_id,
        )
    if row is None:
        raise HTTPException(404, "Contrat introuvable")
    if not row["chemin_stockage"]:
        raise HTTPException(404, "Aucun PDF généré — utilisez POST .../generer-pdf")
    path = resolve_path(row["chemin_stockage"])
    if not path.is_file():
        raise HTTPException(404, "Fichier PDF absent")
    return Response(
        content=path.read_bytes(),
        media_type=row["type_mime"] or "application/pdf",
        headers={
            "Content-Disposition": f'attachment; filename="{row["nom_fichier"] or "contrat.pdf"}"'
        },
    )


@router.get(
    "/contrats/{contrat_id}/signatures", response_model=list[ContratSignatureOut]
)
async def list_signatures(
    contrat_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            """
            SELECT id, contrat_id, partie, signataire_nom, fonction, signe_le,
                   mode_signature, document_id
            FROM contrat_signature WHERE contrat_id = $1 ORDER BY signe_le
            """,
            contrat_id,
        )
    return [ContratSignatureOut(**dict(r)) for r in rows]


@router.post(
    "/contrats/{contrat_id}/signatures",
    response_model=ContratSignatureOut,
    status_code=201,
)
async def add_signature(
    contrat_id: UUID,
    body: ContratSignatureCreate,
    user: Annotated[CurrentUser, Depends(get_current_user)],
):
    """Signature société/revendeur — gros, pilotage, ou détaillant concerné."""
    if not (user.est_pilotage or user.est_gros or user.est_detaille):
        raise HTTPException(403, "Signature non autorisée")
    signe = body.signe_le or datetime.now(timezone.utc)
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        c = await conn.fetchrow(
            "SELECT id, revendeur_detaille_id FROM contrat WHERE id = $1", contrat_id
        )
        if c is None:
            raise HTTPException(404, "Contrat introuvable")
        if user.est_detaille and c["revendeur_detaille_id"] != user.revendeur_detaille_id:
            raise HTTPException(403, "Contrat hors périmètre")
        if user.est_detaille and body.partie != "REVENDEUR":
            raise HTTPException(
                403,
                "Le client (détaillant) ne peut signer que pour sa propre partie",
            )
        existing = await conn.fetchrow(
            """
            SELECT id FROM contrat_signature
            WHERE contrat_id = $1 AND partie = $2
            """,
            contrat_id,
            body.partie,
        )
        if existing is not None:
            deja = (
                "Vous avez déjà signé ce contrat"
                if user.est_detaille and body.partie == "REVENDEUR"
                else f"La partie {body.partie} a déjà signé ce contrat"
            )
            raise HTTPException(status.HTTP_409_CONFLICT, deja)
        try:
            row = await conn.fetchrow(
                """
                INSERT INTO contrat_signature
                  (contrat_id, partie, signataire_nom, fonction, signe_le, mode_signature)
                VALUES ($1,$2,$3,$4,$5,$6)
                RETURNING id, contrat_id, partie, signataire_nom, fonction, signe_le,
                          mode_signature, document_id
                """,
                contrat_id,
                body.partie,
                body.signataire_nom,
                body.fonction,
                signe,
                body.mode_signature,
            )
        except Exception as exc:
            msg = str(exc)
            if "contrat_signature_contrat_id_partie_key" in msg:
                deja = (
                    "Vous avez déjà signé ce contrat"
                    if user.est_detaille and body.partie == "REVENDEUR"
                    else f"La partie {body.partie} a déjà signé ce contrat"
                )
                raise HTTPException(status.HTTP_409_CONFLICT, deja) from exc
            raise HTTPException(400, msg) from exc
    return ContratSignatureOut(**dict(row))
