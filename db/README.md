# Base de données GLACETRACK

Schéma PostgreSQL 16 + PostGIS v2.1, fourni **tel quel** (ne pas le réécrire).

## Fichiers

| Fichier | Rôle |
|---|---|
| `schema_reseau_glace_v2_1.sql` | Schéma consolidé v2.1 (tables, RLS, fonctions, vues) |
| `migration_v2_vers_v2_1.sql` | Migration v2 → v2.1 (sync hors-ligne : `appareil`, `mutation_recue`, index) |
| `tests_reseau_glace_v2_1.sql` | Suite de tests SQL (ROLLBACK en fin) |
| `referentiel_geographique_tunisie_postgresql.sql` | Schéma `tn_geo` + 24 gouvernorats INS (fourni tel quel) |
| `referentiel_geographique_tunisie_INS_2012_imada.sql` | Schéma `tn_geo_2012` : 24 gouvernorats, 264 délégations, 2084 imadas (INS déc. 2012) |
| `init/00_extensions.sql` | Extensions (déjà créées par le schéma ; garde-fou Docker) |
| `init/10_schema.sh` | Applique schéma + migration dans l'ordre |
| `init/30_roles_login.sh` | Rend `app_societe` / `app_gros` connectables |
| `init/40_auth_backend.sql` | Table `utilisateur_auth` (condensats JWT) — additif backend |
| `init/45_referentiel_tn.sh` | Charge `tn_geo` puis le pont vers le schéma métier |
| `init/46_bridge_tn_geo_vers_glace.sql` | Sync `governorate→gouvernorat`, `delegation→delegation`, `imada→ville` |
| `init/47_seed_tn_geo_echantillon.sql` | Échantillon INS Tunis/Nabeul (délégations + imadas) |
| `init/48_rls_gestion_reseaux.sql` | Droits gros CRUD clients/PdV/conservateurs/affectations + validation réclamations |
| `init/50_seed_demo.sql` | Jeu de données de démonstration Tunisie |
| `init/54_load_tn_geo_2012_imada.sh` | Charge le dump INS 2012 (`tn_geo_2012`) |
| `init/55_sync_tn_geo_2012_vers_ville.sql` | Déduplique imadas → `tn_geo` → sync `ville` (zone provisoire, puis `57`) |
| `init/56_dedupe_gouvernorats_tunis_nabeul.sql` | Supprime doublons `TN-11`/`TN-21` → codes INS `11`/`15` |
| `init/57_zones_sept_regions.sql` | 7 zones régionales + réaffectation villes / gros par gouvernorat |
| `init/58_supprimer_zone.sql` | Soft-delete zone (`supprimer_zone`) : ferme affectations puis `actif=false` |
| `init/59_affecter_ville_zone.sql` | Réaffectation immédiate ville ↔ zone (`affecter_ville_zone`) |
| `init/60_purge_zones_test_et_supprimer_zone.sql` | Soft-delete/purge zone + suppression zones test |
| `init/61_affectation_livraison_confirm_execute.sql` | Confirmé / exécuté livraison affectation (gros) |
| `init/62_utilisateur_email.sql` | Colonne `utilisateur.email` + seed démo |
| `init/63_utilisateur_telephone_prefs.sql` | Téléphone + prefs digests (`email_format`, `email_prefs`) |

## Initialisation manuelle

```bash
# Créer la base
sudo -u postgres createdb glacetrack
sudo -u postgres psql -d glacetrack -c "CREATE EXTENSION IF NOT EXISTS postgis;"
sudo -u postgres psql -d glacetrack -c "CREATE EXTENSION IF NOT EXISTS btree_gist;"

# Schéma + migration (ordre obligatoire)
psql -v ON_ERROR_STOP=1 -d glacetrack -f schema_reseau_glace_v2_1.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f migration_v2_vers_v2_1.sql

# Compléments backend + référentiel geo + seed
APP_SOCIETE_PASSWORD=societe_dev APP_GROS_PASSWORD=gros_dev \
  POSTGRES_DB=glacetrack ./init/30_roles_login.sh
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/40_auth_backend.sql
POSTGRES_DB=glacetrack ./init/45_referentiel_tn.sh
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/47_seed_tn_geo_echantillon.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/48_rls_gestion_reseaux.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/50_seed_demo.sql
POSTGRES_DB=glacetrack ./init/54_load_tn_geo_2012_imada.sh
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/55_sync_tn_geo_2012_vers_ville.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/56_dedupe_gouvernorats_tunis_nabeul.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/57_zones_sept_regions.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/58_supprimer_zone.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/59_affecter_ville_zone.sql
psql -v ON_ERROR_STOP=1 -d glacetrack -f init/60_purge_zones_test_et_supprimer_zone.sql

# Tests SQL (optionnel — tout est annulé)
psql -v ON_ERROR_STOP=1 -d glacetrack -f tests_reseau_glace_v2_1.sql
```

Avec Docker Compose, le dossier `init/` est monté dans `docker-entrypoint-initdb.d` : l'initialisation est automatique au premier démarrage.

## Comptes de démonstration

| Identifiant | Mot de passe | Profil |
|---|---|---|
| `admin` | `admin123` | ADMIN_SOCIETE |
| `resp.societe` | `societe123` | RESPONSABLE_SOCIETE |
| `resp.rgtun01` | `gros123` | RESPONSABLE_REVENDEUR_GROS (Tunis) |
| `resp.rgnab01` | `gros123` | RESPONSABLE_REVENDEUR_GROS (Nabeul) |
| `auditeur` | `audit123` | AUDITEUR |
| `technicien` | `tech123` | TECHNICIEN |
| `client.rd01` | `client123` | RESPONSABLE_REVENDEUR_DETAILLE (Épiceries du Centre) |

## Contexte de session (RLS)

Le backend pose dans **chaque** transaction :

```sql
SELECT set_config('app.user_id', '<uuid>', true);
SELECT set_config('app.revendeur_gros_id', '<uuid>', true);  -- rôle app_gros uniquement
```
