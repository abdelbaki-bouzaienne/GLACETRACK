# GLACETRACK v1

Gestion, géolocalisation et suivi des réfrigérateurs prêtés aux points de vente d’un glacier tunisien.

Réseau à deux niveaux : **revendeurs gros** (par zone) → **détaillants** → **points de vente**.

## Monorepo

| Dossier | Contenu |
|---|---|
| `db/` | Schéma PostgreSQL 16 + PostGIS **v2.1** (fichiers fournis tels quels) + init + seed |
| `backend/` | API FastAPI — auth JWT, CRUD v1, sync mobile, carte |
| `web/` | Admin React + MapLibre (carte du parc) |
| `mobile/` | Flutter Android/iOS, offline-first (SQLite + file de sync) |
| `docker-compose.yml` | Pilote complet (PostGIS + API + web) |

### Hors périmètre v1 (tables DB conservées, pas d’API ni d’écrans)

- Commandes / livraisons / stock vers les points de vente
- Portail détaillant

## Démarrage rapide (Docker Compose)

```bash
docker compose up --build
```

- API : http://localhost:8000/docs  
- Web : http://localhost:8080  
- PostgreSQL : `localhost:5432` / `postgres` / `postgres`

## Comptes de démonstration

| Identifiant | Mot de passe | Profil |
|---|---|---|
| `admin` | `admin123` | ADMIN_SOCIETE |
| `resp.societe` | `societe123` | RESPONSABLE_SOCIETE |
| `resp.rgtun01` | `gros123` | RESPONSABLE_REVENDEUR_GROS (Tunis) |
| `resp.rgnab01` | `gros123` | RESPONSABLE_REVENDEUR_GROS (Nabeul) |
| `auditeur` | `audit123` | AUDITEUR |
| `technicien` | `tech123` | TECHNICIEN |

## Backend (local)

```bash
# Base déjà initialisée (voir db/README.md)
cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
export DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5432/glacetrack
export DB_SOCIETE_URL=postgresql://app_societe:societe_dev@127.0.0.1:5432/glacetrack
export DB_GROS_URL=postgresql://app_gros:gros_dev@127.0.0.1:5432/glacetrack
uvicorn app.main:app --reload --port 8000

# Tests
PYTHONPATH=. pytest -q
```

Le backend ouvre **deux pools** SQL (`app_societe` / `app_gros`) et pose dans chaque transaction :

```sql
SELECT set_config('app.user_id', '<uuid>', true);
SELECT set_config('app.revendeur_gros_id', '<uuid>', true);  -- rôle gros
```

## Synchronisation mobile

- **Pull** : `GET /api/sync/pull?since=<curseur>&appareil_id=<uuid>` — tables du périmètre + recouvrement 2 min
- **Push** : `POST /api/sync/push` — lot de mutations `{cle, type, payload}` ; déduplication via `mutation_recue`

Types de mutations supportés en v1 : `visite.create`, `reclamation.create`, `point_vente.update`, `notification.lue`, `action_corrective.statut`.

## Web

```bash
cd web && npm install && npm run dev
# proxy Vite → http://127.0.0.1:8001 (VITE_DEV_PROXY_TARGET)
```

Si le front Docker (`:8080`) parle à un uvicorn sur l’hôte (`:8001`), nginx utilise
`API_UPSTREAM=http://host.docker.internal:8001` (défaut Compose). Le backend autorise
CORS `http://localhost:8080`.

## Mobile

Voir `mobile/README.md` (`flutter create .` puis `flutter run`).
