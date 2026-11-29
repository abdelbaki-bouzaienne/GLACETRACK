#!/bin/bash
# Installe le schéma tn_geo (référentiel administratif Tunisie) puis
# synchronise vers les tables GLACETRACK (gouvernorat / délégation / ville).
set -euo pipefail

if [[ -f /db/referentiel_geographique_tunisie_postgresql.sql ]]; then
  DIR=/db
else
  DIR="$(cd "$(dirname "$0")/.." && pwd)"
fi

PSQL=(psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-glacetrack}")
if [[ -n "${PGHOST:-}" ]]; then
  PSQL+=(--host "$PGHOST")
fi

"${PSQL[@]}" -f "$DIR/referentiel_geographique_tunisie_postgresql.sql"
"${PSQL[@]}" -f "$(dirname "$0")/46_bridge_tn_geo_vers_glace.sql"
