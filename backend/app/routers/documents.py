from __future__ import annotations

from typing import Annotated
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from fastapi.responses import FileResponse

from ..db import acquire_with_context, pool_for_profil
from ..deps import CurrentUser, get_current_user
from ..schemas import DocumentOut, PieceJointeOut
from ..services.storage import abs_path_for_db, resolve_path, save_bytes

router = APIRouter(tags=["documents"])

ALLOWED_CATEGORIES = {
    "FACADE",
    "INTERIEUR",
    "EMPLACEMENT",
    "REFRIGERATEUR",
    "PLAQUE",
    "AUDIT",
    "REPARATION",
    "AVANT",
    "APRES",
    "PREUVE_CORRECTION",
    "CONTRAT",
    "AUTRE",
}

LINK_FIELDS = (
    "point_vente_id",
    "refrigerateur_id",
    "visite_id",
    "audit_id",
    "resultat_id",
    "action_corrective_id",
    "reclamation_id",
    "intervention_id",
    "contrat_id",
)


@router.post("/documents/upload", response_model=PieceJointeOut, status_code=201)
async def upload_piece_jointe(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    file: UploadFile = File(...),
    categorie: str = Form("AUTRE"),
    point_vente_id: str | None = Form(None),
    refrigerateur_id: str | None = Form(None),
    audit_id: str | None = Form(None),
    resultat_id: str | None = Form(None),
    reclamation_id: str | None = Form(None),
    intervention_id: str | None = Form(None),
    contrat_id: str | None = Form(None),
):
    """Upload photo/fichier + rattachement à exactement un objet métier."""
    if categorie not in ALLOWED_CATEGORIES:
        raise HTTPException(400, f"Catégorie invalide : {categorie}")
    links = {
        "point_vente_id": point_vente_id,
        "refrigerateur_id": refrigerateur_id,
        "visite_id": None,
        "audit_id": audit_id,
        "resultat_id": resultat_id,
        "action_corrective_id": None,
        "reclamation_id": reclamation_id,
        "intervention_id": intervention_id,
        "contrat_id": contrat_id,
    }
    filled = [k for k, v in links.items() if v]
    if len(filled) != 1:
        raise HTTPException(400, "Indiquer exactement un rattachement métier")

    raw = await file.read()
    if not raw:
        raise HTTPException(400, "Fichier vide")
    if len(raw) > 12 * 1024 * 1024:
        raise HTTPException(400, "Fichier trop volumineux (max 12 Mo)")

    mime = file.content_type or "application/octet-stream"
    name = file.filename or "fichier.bin"
    rel, digest, size = save_bytes(raw, name, mime)
    chemin = abs_path_for_db(rel)

    doc_id = uuid4()
    pj_id = uuid4()
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        try:
            await conn.execute(
                """
                INSERT INTO document
                  (id, nom_fichier, type_mime, taille_octets, chemin_stockage,
                   empreinte_sha256, cree_par)
                VALUES ($1,$2,$3,$4,$5,$6,$7)
                """,
                doc_id,
                name[:255],
                mime[:100],
                size,
                chemin,
                digest,
                user.id,
            )
            row = await conn.fetchrow(
                """
                INSERT INTO piece_jointe
                  (id, document_id, categorie, point_vente_id, refrigerateur_id,
                   visite_id, audit_id, resultat_id, action_corrective_id,
                   reclamation_id, intervention_id, contrat_id, prise_par)
                VALUES ($1,$2,$3,$4::uuid,$5::uuid,$6::uuid,$7::uuid,$8::uuid,
                        $9::uuid,$10::uuid,$11::uuid,$12::uuid,$13)
                RETURNING id, document_id, categorie, point_vente_id, refrigerateur_id,
                          visite_id, audit_id, resultat_id, action_corrective_id,
                          reclamation_id, intervention_id, contrat_id, prise_le,
                          prise_par, updated_at, version
                """,
                pj_id,
                doc_id,
                categorie,
                links["point_vente_id"],
                links["refrigerateur_id"],
                links["visite_id"],
                links["audit_id"],
                links["resultat_id"],
                links["action_corrective_id"],
                links["reclamation_id"],
                links["intervention_id"],
                links["contrat_id"],
                user.id,
            )
        except Exception as exc:
            raise HTTPException(400, f"Enregistrement impossible : {exc}") from exc

    # Liste GET enrichit prise_par_nom via JOIN ; ici nom d'affichage login.
    return PieceJointeOut(
        **dict(row),
        prise_par_nom=user.identifiant,
        nom_fichier=name,
        type_mime=mime,
        taille_octets=size,
        empreinte_sha256=digest,
    )


@router.get("/documents/{document_id}/download")
async def download_document(
    document_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            """
            SELECT id, nom_fichier, type_mime, chemin_stockage
            FROM document WHERE id = $1
            """,
            document_id,
        )
    if row is None:
        raise HTTPException(404, "Document introuvable")
    path = resolve_path(row["chemin_stockage"])
    if not path.is_file():
        raise HTTPException(404, "Fichier absent du stockage")
    mime = row["type_mime"] or "application/octet-stream"
    return FileResponse(
        path,
        media_type=mime,
        filename=row["nom_fichier"],
        content_disposition_type="inline" if mime.startswith("image/") else "attachment",
    )


@router.get("/pieces-jointes", response_model=list[PieceJointeOut])
async def list_pieces_jointes(
    user: Annotated[CurrentUser, Depends(get_current_user)],
    refrigerateur_id: UUID | None = None,
    point_vente_id: UUID | None = None,
    audit_id: UUID | None = None,
    resultat_id: UUID | None = None,
    contrat_id: UUID | None = None,
    reclamation_id: UUID | None = None,
    intervention_id: UUID | None = None,
):
    filters = {
        "refrigerateur_id": refrigerateur_id,
        "point_vente_id": point_vente_id,
        "audit_id": audit_id,
        "resultat_id": resultat_id,
        "contrat_id": contrat_id,
        "reclamation_id": reclamation_id,
        "intervention_id": intervention_id,
    }
    active = [(k, v) for k, v in filters.items() if v is not None]
    if len(active) != 1:
        raise HTTPException(400, "Filtrer sur exactement un rattachement")
    col, val = active[0]
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        rows = await conn.fetch(
            f"""
            SELECT p.id, p.document_id, p.categorie, p.point_vente_id, p.refrigerateur_id,
                   p.visite_id, p.audit_id, p.resultat_id, p.action_corrective_id,
                   p.reclamation_id, p.intervention_id, p.contrat_id, p.prise_le,
                   p.prise_par, p.updated_at, p.version,
                   d.nom_fichier, d.type_mime, d.taille_octets, d.empreinte_sha256,
                   u.nom_complet AS prise_par_nom
            FROM piece_jointe p
            JOIN document d ON d.id = p.document_id
            LEFT JOIN utilisateur u ON u.id = p.prise_par
            WHERE p.{col} = $1 AND p.supprime_le IS NULL
            ORDER BY p.prise_le DESC
            """,
            val,
        )
    return [PieceJointeOut(**dict(r)) for r in rows]


@router.get("/documents/{document_id}", response_model=DocumentOut)
async def get_document(
    document_id: UUID, user: Annotated[CurrentUser, Depends(get_current_user)]
):
    async with acquire_with_context(
        pool_for_profil(user.profil),
        user_id=user.id,
        revendeur_gros_id=user.revendeur_gros_id,
    ) as conn:
        row = await conn.fetchrow(
            """
            SELECT id, nom_fichier, type_mime, taille_octets, chemin_stockage,
                   empreinte_sha256, cree_le, cree_par
            FROM document WHERE id = $1
            """,
            document_id,
        )
    if row is None:
        raise HTTPException(404, "Document introuvable")
    return DocumentOut(**dict(row))
