from datetime import datetime, timezone
from uuid import uuid4

import pytest
from httpx import AsyncClient

from conftest import auth

APPAREIL_TUNIS = "eeeeeeee-eeee-eeee-eeee-eeeeeeeee001"
AFFECTATION_TUNIS = "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa001"


@pytest.mark.asyncio
async def test_register_appareil_normalizes_plateforme(client: AsyncClient, token_gros: str):
    code = f"T{uuid4().hex[:4].upper()}"
    r = await client.post(
        "/api/sync/appareils",
        headers=auth(token_gros),
        json={"code": code, "plateforme": "android", "libelle": "Test casing"},
    )
    assert r.status_code == 201, r.text
    assert r.json()["plateforme"] == "ANDROID"


@pytest.mark.asyncio
async def test_sync_pull(client: AsyncClient, token_gros: str):
    r = await client.get(
        "/api/sync/pull",
        headers=auth(token_gros),
        params={"appareil_id": APPAREIL_TUNIS},
    )
    assert r.status_code == 200
    data = r.json()
    assert "curseur" in data
    assert "point_vente" in data["tables"]
    assert len(data["tables"]["point_vente"]) == 2
    assert "modele_refrigerateur" in data["tables"]
    assert len(data["tables"]["modele_refrigerateur"]) >= 5
    familles = [
        m for m in data["tables"]["modele_refrigerateur"] if m.get("catalogue") is not False
    ]
    assert any(m.get("marque") == "Horizontal vitré" for m in familles)
    assert any(m.get("volume_max_litres") == 3000 for m in familles)
    assert "ville" in data["tables"]
    assert len(data["tables"]["ville"]) >= 1
    if data["tables"].get("refrigerateur"):
        sample = data["tables"]["refrigerateur"][0]
        assert "marque" in sample or sample.get("modele_id")


@pytest.mark.asyncio
async def test_sync_push_idempotent(client: AsyncClient, token_gros: str):
    cle = uuid4()
    payload = {
        "appareil_id": APPAREIL_TUNIS,
        "mutations": [
            {
                "cle": str(cle),
                "type": "visite.create",
                "payload": {
                    "id": str(uuid4()),
                    "affectation_id": "aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa001",
                    "lon": 10.1815,
                    "lat": 36.8065,
                    "precision_gps_m": 10,
                    "date_visite": datetime.now(timezone.utc).isoformat(),
                    "commentaire": "Sync test",
                },
            }
        ],
        "horloge_appareil": datetime.now(timezone.utc).isoformat(),
        "version_appli": "1.0.0-test",
    }
    r1 = await client.post("/api/sync/push", headers=auth(token_gros), json=payload)
    assert r1.status_code == 200, r1.text
    assert r1.json()["resultats"][0]["statut"] == "acceptee"

    r2 = await client.post("/api/sync/push", headers=auth(token_gros), json=payload)
    assert r2.status_code == 200
    assert r2.json()["resultats"][0]["statut"] == "deja_recue"


@pytest.mark.asyncio
async def test_create_reclamation(client: AsyncClient, token_gros: str):
    body = {
        "reference": f"R-TEST-{uuid4().hex[:8].upper()}",
        "affectation_id": AFFECTATION_TUNIS,
        "description": "Test réclamation API",
        "priorite": "NORMALE",
    }
    r = await client.post("/api/reclamations", headers=auth(token_gros), json=body)
    assert r.status_code == 201, r.text
    assert r.json()["statut"] == "OUVERTE"
