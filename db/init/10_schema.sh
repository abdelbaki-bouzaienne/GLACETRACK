#!/bin/bash
# Applique le schéma v2.1 consolidé puis la migration sync (ordre obligatoire).
set -euo pipefail

# En Docker : scripts montés dans /docker-entrypoint-initdb.d, SQL dans /db
# En local : scripts dans db/init/, SQL dans db/
if [[ -f /db/schema_reseau_glace_v2_1.sql ]]; then
  DIR=/db
else
  DIR="$(cd "$(dirname "$0")/.." && pwd)"
fi

psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-glacetrack}" \
  -f "$DIR/schema_reseau_glace_v2_1.sql"
psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-glacetrack}" \
  -f "$DIR/migration_v2_vers_v2_1.sql"
