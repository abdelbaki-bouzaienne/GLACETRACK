import os
from uuid import uuid4

import pytest
from httpx import AsyncClient

from conftest import auth


@pytest.mark.asyncio
async def test_list_zones(client: AsyncClient, token_admin: str):
    r = await client.get("/api/zones", headers=auth(token_admin))
    assert r.status_code == 200
    codes = {z["code"] for z in r.json()}
    assert "Z-NORD-EST" in codes
    assert "Z-CAP-BON" in codes
    assert "Z-NORD-OUEST" in codes
    assert "Z-CENTRE-EST" in codes
    assert "Z-CENTRE-OUEST" in codes
    assert "Z-SUD-EST" in codes
    assert "Z-SUD-OUEST" in codes


@pytest.mark.asyncio
async def test_list_points_vente(client: AsyncClient, token_admin: str):
    r = await client.get("/api/points-vente", headers=auth(token_admin))
    assert r.status_code == 200
    assert len(r.json()) >= 4
    assert r.json()[0]["position"] is not None


@pytest.mark.asyncio
async def test_gros_villes_limitees_au_perimetre(client: AsyncClient, token_gros: str):
    r = await client.get("/api/villes", headers=auth(token_gros))
    assert r.status_code == 200
    assert len(r.json()) >= 1
    # Toutes les villes listées doivent permettre une création PdV (pas de ville hors zone).
    assert all(v.get("id") for v in r.json())


@pytest.mark.asyncio
async def test_create_point_vente_gros(client: AsyncClient, token_gros: str):
    villes = await client.get("/api/villes", headers=auth(token_gros))
    clients = await client.get("/api/revendeurs-detailles", headers=auth(token_gros))
    assert villes.status_code == 200 and clients.status_code == 200
    assert villes.json() and clients.json()
    code = f"PV-T-{uuid4().hex[:6].upper()}"
    r = await client.post(
        "/api/points-vente",
        headers=auth(token_gros),
        json={
            "code": code,
            "nom": "Test mobile PdV",
            "type_point_vente": "SUPERMARCHE",
            "ville_id": villes.json()[0]["id"],
            "revendeur_detaille_id": clients.json()[0]["id"],
            "adresse": "Rue test",
            "telephone": "71111111",
            "position": {"lon": 10.18, "lat": 36.80},
        },
    )
    assert r.status_code == 201, r.text
    assert r.json()["code"] == code


@pytest.mark.asyncio
async def test_create_point_vente_hors_perimetre_lisible(
    client: AsyncClient, token_gros: str, token_admin: str
):
    """Une ville hors périmètre ne doit plus renvoyer Internal Server Error."""
    # Ville quelconque côté admin ; si elle n'est pas dans le périmètre gros → 403/400.
    all_villes = await client.get("/api/villes", headers=auth(token_admin))
    gros_villes = await client.get("/api/villes", headers=auth(token_gros))
    assert all_villes.status_code == 200 and gros_villes.status_code == 200
    gros_ids = {v["id"] for v in gros_villes.json()}
    hors = next((v for v in all_villes.json() if v["id"] not in gros_ids), None)
    if hors is None:
        pytest.skip("aucune ville hors périmètre dans le jeu de test")
    clients = await client.get("/api/revendeurs-detailles", headers=auth(token_gros))
    assert clients.json()
    r = await client.post(
        "/api/points-vente",
        headers=auth(token_gros),
        json={
            "code": f"PV-X-{uuid4().hex[:6].upper()}",
            "nom": "Hors périmètre",
            "type_point_vente": "EPICERIE",
            "ville_id": hors["id"],
            "revendeur_detaille_id": clients.json()[0]["id"],
        },
    )
    assert r.status_code in (400, 403), r.text
    assert "Internal Server Error" not in r.text
    assert r.json().get("detail")


@pytest.mark.asyncio
async def test_rls_gros_voit_son_perimetre(client: AsyncClient, token_gros: str):
    r = await client.get("/api/points-vente", headers=auth(token_gros))
    assert r.status_code == 200
    # Tunis : 2 PV
    assert len(r.json()) == 2
    assert all(pv["code"].startswith("PV-TUN") for pv in r.json())


@pytest.mark.asyncio
async def test_list_refrigerateurs_et_qr(client: AsyncClient, token_admin: str):
    r = await client.get("/api/refrigerateurs", headers=auth(token_admin))
    assert r.status_code == 200
    frigos = r.json()
    assert len(frigos) >= 5
    assert frigos[0]["qr_payload"].startswith("GLACETRACK:FRIGO:")
    frigo_id = frigos[0]["id"]
    qr = await client.get(f"/api/refrigerateurs/{frigo_id}/qr.png", headers=auth(token_admin))
    assert qr.status_code == 200
    assert qr.headers["content-type"] == "image/png"


@pytest.mark.asyncio
async def test_carte_parc(client: AsyncClient, token_admin: str):
    r = await client.get("/api/carte/parc", headers=auth(token_admin))
    assert r.status_code == 200
    points = r.json()
    assert len(points) >= 4
    assert "lon" in points[0] and "lat" in points[0]
    assert points[0].get("zone_nom")


@pytest.mark.asyncio
async def test_carte_points_vente(client: AsyncClient, token_admin: str):
    r = await client.get("/api/carte/points-vente", headers=auth(token_admin))
    assert r.status_code == 200
    pvs = r.json()
    assert len(pvs) >= 4
    assert pvs[0]["nb_total"] >= 1
    assert "refrigerateurs" in pvs[0]
    assert pvs[0].get("zone_nom")


@pytest.mark.asyncio
async def test_affectations_actives(client: AsyncClient, token_admin: str):
    r = await client.get("/api/affectations", headers=auth(token_admin))
    assert r.status_code == 200
    assert len(r.json()) >= 4


@pytest.mark.asyncio
async def test_gros_modifie_frigo_sans_proprietaire(client: AsyncClient, token_gros: str):
    """Un frigo visible par affectation mais sans revendeur_gros_id se met à jour.

    Avant le correctif, le WITH CHECK RLS renvoyait HTTP 500
    « new row violates row-level security policy ».
    """
    import asyncpg

    listed = await client.get("/api/refrigerateurs", headers=auth(token_gros))
    assert listed.status_code == 200, listed.text
    frigos = [f for f in listed.json() if f.get("point_vente_id")]
    assert frigos, "le gros de test n'a aucun frigo affecté"
    frigo = frigos[0]

    conn = await asyncpg.connect(os.environ["DATABASE_URL"])
    try:
        await conn.execute(
            "UPDATE refrigerateur SET revendeur_gros_id = NULL WHERE id = $1::uuid",
            frigo["id"],
        )
    finally:
        await conn.close()

    fresh = await client.get(
        f"/api/refrigerateurs/{frigo['id']}", headers=auth(token_gros)
    )
    assert fresh.status_code == 200, fresh.text
    body = fresh.json()
    assert body["numero_serie"]
    patch = await client.patch(
        f"/api/refrigerateurs/{frigo['id']}",
        headers=auth(token_gros),
        json={
            "etat": body["etat"],
            "modele_id": body["modele_id"],
            "version": body["version"],
        },
    )
    assert patch.status_code == 200, patch.text
    saved = patch.json()
    assert saved["numero_serie"] == body["numero_serie"]
    assert saved["marque"]
    assert saved["revendeur_gros_id"]
