import pytest
from httpx import AsyncClient

from conftest import auth


@pytest.mark.asyncio
async def test_health(client: AsyncClient):
    r = await client.get("/health")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ok"
    assert body["version"]
    assert body["version"] != "0.0.0"


@pytest.mark.asyncio
async def test_login_ok(client: AsyncClient):
    r = await client.post(
        "/api/auth/login", json={"identifiant": "admin", "mot_de_passe": "admin123"}
    )
    assert r.status_code == 200
    data = r.json()
    assert "access_token" in data
    assert data["utilisateur"]["profil"] == "ADMIN_SOCIETE"


@pytest.mark.asyncio
async def test_login_ko(client: AsyncClient):
    r = await client.post(
        "/api/auth/login", json={"identifiant": "admin", "mot_de_passe": "wrong"}
    )
    assert r.status_code == 401


@pytest.mark.asyncio
async def test_me(client: AsyncClient, token_admin: str):
    r = await client.get("/api/auth/me", headers=auth(token_admin))
    assert r.status_code == 200
    assert r.json()["identifiant"] == "admin"
