# Backend GLACETRACK (FastAPI)

## Modules API (`/api`)

- Auth JWT (`/auth/login`, `/auth/me`)
- Utilisateurs
- Référentiels : zones, gouvernorats, délégations, villes, revendeurs, points de vente
- Parc : modèles, réfrigérateurs (+ QR PNG), affectations
- Terrain : visites, réclamations, interventions
- Audits : modèles, critères, audits, résultats, actions correctives
- Contrats
- Sync mobile : appareils, pull, push
- Carte : `/carte/parc`

**Non exposé en v1** : commandes, livraisons, stock, portail détaillant.

## Digests e-mail (cron)

```bash
PYTHONPATH=. python -m app.digests --list
PYTHONPATH=. python -m app.digests --daily --dry-run
PYTHONPATH=. python -m app.digests --all --force-weekly
./scripts/run_digests.sh --daily
```

Configurer `MAIL_*` / `SMTP_*` / `WEB_PUBLIC_URL` (voir `.env.example`).  
Catalogue métier : digests documentés dans le store Project (`docs/emails-automatiques.md`).

## Tests

```bash
PYTHONPATH=. pytest -q
```
