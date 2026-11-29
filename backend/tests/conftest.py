from __future__ import annotations

import os

import pytest
import pytest_asyncio
from asgi_lifespan import LifespanManager
from httpx import ASGITransport, AsyncClient

os.environ.setdefault(
    "DATABASE_URL", "postgresql://postgres:postgres@127.0.0.1:5432/glacetrack"
)
os.environ.setdefault(
    "DB_SOCIETE_URL", "postgresql://app_societe:societe_dev@127.0.0.1:5432/glacetrack"
)
os.environ.setdefault(
    "DB_GROS_URL", "postgresql://app_gros:gros_dev@127.0.0.1:5432/glacetrack"
)
os.environ.setdefault("JWT_SECRET", "test-secret-glacetrack")

from app.config import get_settings  # noqa: E402
from app.main import app  # noqa: E402

get_settings.cache_clear()


@pytest_asyncio.fixture
async def client():
    async with LifespanManager(app):
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as ac:
            yield ac


@pytest_asyncio.fixture
async def token_admin(client: AsyncClient) -> str:
    r = await client.post(
        "/api/auth/login", json={"identifiant": "admin", "mot_de_passe": "admin123"}
    )
    assert r.status_code == 200, r.text
    return r.json()["access_token"]


@pytest_asyncio.fixture
async def token_gros(client: AsyncClient) -> str:
    r = await client.post(
        "/api/auth/login",
        json={"identifiant": "resp.rgtun01", "mot_de_passe": "gros123"},
    )
    assert r.status_code == 200, r.text
    return r.json()["access_token"]


def auth(token: str) -> dict[str, str]:
    return {"Authorization": f"Bearer {token}"}
