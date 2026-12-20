# GLACETRACK v1

Gestion, géolocalisation et suivi des réfrigérateurs prêtés aux points de vente d’un glacier tunisien.

Réseau à deux niveaux : **revendeurs gros** (par zone) → **détaillants** → **points de vente**.

## Monorepo

| Dossier | Contenu |
|---|---|
| `db/` | Schéma PostgreSQL 16 + PostGIS **v2.1** + init (RLS Walid 48–51) + seed Tunisie |
| `backend/` | API FastAPI — auth JWT, CRUD, sync mobile, carte, documents, PDF contrats |
| `web/` | Admin React + MapLibre (rôles société / gros / détaillant / tech / auditeur) |
| `mobile/` | Flutter Android/iOS — squelette offline (sync) ; **écrans terrain = étape suivante** |
| `docker-compose.yml` | Pilote (PostGIS + API + web) |

### Hors périmètre v1 (tables DB conservées, pas d’API ni d’écrans)

- Commandes / livraisons / stock vers les points de vente
- PWA détaillant **séparée** (le détaillant utilise le **web admin** pour réclamations / engagements)
- Infra cible non déployée en pilote : Keycloak, MinIO, Redis/Celery, OSRM self-hosted (stockage fichiers **local** `data/uploads`, JWT custom, OSRM public)

## Démarrage rapide (laptop)

Tout-en-un (DB + API + web Docker, puis mobile Flutter si un device est dispo) :

```bash
chmod +x scripts/dev-laptop.sh
./scripts/dev-laptop.sh                 # stack + mobile
./scripts/dev-laptop.sh --no-mobile     # stack seule
./scripts/dev-laptop.sh --device android
```

Ou Docker Compose seul :

```bash
docker compose up --build
```

- API : http://localhost:8001/docs  
- Web : http://localhost:8080  
- PostgreSQL : `localhost:5433` / `postgres` / `postgres`

## Comptes de démonstration

| Identifiant | Mot de passe | Profil |
|---|---|---|
| `admin` | `admin123` | ADMIN_SOCIETE |
| `resp.societe` | `societe123` | RESPONSABLE_SOCIETE |
| `resp.rgtun01` | `gros123` | RESPONSABLE_REVENDEUR_GROS (Tunis) |
| `resp.rgnab01` | `gros123` | RESPONSABLE_REVENDEUR_GROS (Nabeul) |
| `client.rd01` | `client123` | RESPONSABLE_REVENDEUR_DETAILLE |
| `auditeur` | `audit123` | AUDITEUR |
| `technicien` | `tech123` | TECHNICIEN |

## Fonctionnalités web (pilote)

- Matrice de navigation / droits par rôle
- CRUD réseau (clients, PdV, conservateurs, affectations) + FilterBar
- Carte F/M/P + itinéraire GPS→PdV
- Audits : planification gros + **réalisation** (critères / résultats / actions / photos)
- Réclamations : validation gros, 0/1/N interventions, clôture conditionnelle
- Contrats d’engagement : CRUD, **signatures écran**, **PDF** (SHA-256)
- Fiche conservateur : **QR**, photos, **historique réparations**
- Upload photos/fichiers (`POST /api/documents/upload` → stockage local)

## Backend (local)

```bash
cd backend
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
export DATABASE_URL=postgresql://postgres:postgres@127.0.0.1:5433/glacetrack
export DB_SOCIETE_URL=postgresql://app_societe:societe_dev@127.0.0.1:5433/glacetrack
export DB_GROS_URL=postgresql://app_gros:gros_dev@127.0.0.1:5433/glacetrack
export UPLOAD_DIR=data/uploads
uvicorn app.main:app --reload --port 8001
```

## Synchronisation mobile

- **Pull** : `GET /api/sync/pull?since=<curseur>&appareil_id=<uuid>`
- **Push** : `POST /api/sync/push` — mutations `{cle, type, payload}`

Types v1 : `visite.create`, `reclamation.create`, `point_vente.update`, `notification.lue`, `action_corrective.statut`.

## Web

```bash
cd web && npm install && npm run dev
# proxy Vite → http://127.0.0.1:8001
```

## Mobile

Voir `mobile/README.md` (tech / auditeur / détaillant offline-first).  
Lancement recommandé : `./scripts/dev-laptop.sh --device android` (émulateur ou téléphone).

## Mise à jour (API + web + APK)

Le web, l’API et l’APK doivent porter la même version (`VERSION` à la racine, visible à la connexion et sur `/health`).  
Checklist : [`docs/mise-a-jour.md`](docs/mise-a-jour.md). Un rebuild APK seul ne suffit pas.
