"""Pools asyncpg : un pool par rôle SQL (app_societe / app_gros)."""
from __future__ import annotations

from contextlib import asynccontextmanager
from typing import Any, AsyncIterator
from uuid import UUID

import asyncpg

from .config import get_settings

_pool_admin: asyncpg.Pool | None = None
_pool_societe: asyncpg.Pool | None = None
_pool_gros: asyncpg.Pool | None = None


async def connect_pools() -> None:
    global _pool_admin, _pool_societe, _pool_gros
    settings = get_settings()
    _pool_admin = await asyncpg.create_pool(settings.database_url, min_size=1, max_size=5)
    _pool_societe = await asyncpg.create_pool(settings.db_societe_url, min_size=1, max_size=10)
    _pool_gros = await asyncpg.create_pool(settings.db_gros_url, min_size=1, max_size=10)


async def close_pools() -> None:
    global _pool_admin, _pool_societe, _pool_gros
    for pool in (_pool_admin, _pool_societe, _pool_gros):
        if pool is not None:
            await pool.close()
    _pool_admin = _pool_societe = _pool_gros = None


def pool_for_profil(profil: str) -> asyncpg.Pool:
    from .security import is_profil_gros

    if is_profil_gros(profil):
        assert _pool_gros is not None
        return _pool_gros
    assert _pool_societe is not None
    return _pool_societe


def admin_pool() -> asyncpg.Pool:
    assert _pool_admin is not None
    return _pool_admin


def societe_pool() -> asyncpg.Pool:
    assert _pool_societe is not None
    return _pool_societe


async def set_session_context(
    conn: asyncpg.Connection,
    *,
    user_id: UUID,
    revendeur_gros_id: UUID | None = None,
) -> None:
    await conn.execute("SELECT set_config('app.user_id', $1, true)", str(user_id))
    if revendeur_gros_id is not None:
        await conn.execute(
            "SELECT set_config('app.revendeur_gros_id', $1, true)",
            str(revendeur_gros_id),
        )


@asynccontextmanager
async def acquire_with_context(
    pool: asyncpg.Pool,
    *,
    user_id: UUID,
    revendeur_gros_id: UUID | None = None,
) -> AsyncIterator[asyncpg.Connection]:
    async with pool.acquire() as conn:
        async with conn.transaction():
            await set_session_context(
                conn, user_id=user_id, revendeur_gros_id=revendeur_gros_id
            )
            yield conn


def record_to_dict(record: asyncpg.Record | None) -> dict[str, Any] | None:
    if record is None:
        return None
    return dict(record)


def records_to_list(records: list[asyncpg.Record]) -> list[dict[str, Any]]:
    return [dict(r) for r in records]


def geom_to_lonlat(geom: Any) -> dict[str, float] | None:
    """Convertit un geography WKB (asyncpg) en {lon, lat} via ST_X/ST_Y côté SQL préféré."""
    return None  # utilisé uniquement si le SQL extrait déjà lon/lat
