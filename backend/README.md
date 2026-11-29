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

## Tests

```bash
PYTHONPATH=. pytest -q
```
