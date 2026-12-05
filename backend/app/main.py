from __future__ import annotations

from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .config import get_settings
from .db import close_pools, connect_pools
from .schema_patches import apply_schema_patches
from .routers import (
    audits,
    auth,
    carte,
    contrats,
    documents,
    referentiels,
    refrigerateurs,
    sync,
    terrain,
    utilisateurs,
)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    await connect_pools()
    await apply_schema_patches()
    yield
    await close_pools()


settings = get_settings()

app = FastAPI(
    title=settings.app_name,
    version=settings.app_version,
    description=(
        "API GLACETRACK v1 — gestion du parc de réfrigérateurs, "
        "visites terrain, audits, réclamations et synchronisation mobile offline."
    ),
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origin_list or ["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(auth.router, prefix="/api")
app.include_router(utilisateurs.router, prefix="/api")
app.include_router(referentiels.router, prefix="/api")
app.include_router(refrigerateurs.router, prefix="/api")
app.include_router(terrain.router, prefix="/api")
app.include_router(audits.router, prefix="/api")
app.include_router(contrats.router, prefix="/api")
app.include_router(documents.router, prefix="/api")
app.include_router(sync.router, prefix="/api")
app.include_router(carte.router, prefix="/api")


@app.get("/health")
async def health():
    return {"status": "ok", "service": "glacetrack-api", "version": settings.app_version}
