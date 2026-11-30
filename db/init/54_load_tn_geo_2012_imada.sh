#!/bin/bash
# Charge le référentiel INS 2012 (schéma tn_geo_2012) — imada = secteur / ville métier.
# Idempotent : recharge si moins de 2000 imadas présentes.
set -euo pipefail

if [[ -f /db/referentiel_geographique_tunisie_INS_2012_imada.sql ]]; then
  DIR=/db
else
  DIR="$(cd "$(dirname "$0")/.." && pwd)"
fi

PSQL=(psql -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}" --dbname "${POSTGRES_DB:-glacetrack}")
if [[ -n "${PGHOST:-}" ]]; then
  PSQL+=(--host "$PGHOST")
fi

SQL_FILE="$DIR/referentiel_geographique_tunisie_INS_2012_imada.sql"
if [[ ! -f "$SQL_FILE" ]]; then
  echo "Fichier introuvable: $SQL_FILE" >&2
  exit 1
fi

COUNT="$("${PSQL[@]}" -tAc "SELECT COALESCE((SELECT count(*)::text FROM tn_geo_2012.imada), '0')" 2>/dev/null || echo 0)"
COUNT="$(echo "$COUNT" | tr -d '[:space:]')"
if [[ "${COUNT:-0}" -ge 2000 ]]; then
  echo "tn_geo_2012 déjà chargé ($COUNT imadas) — skip."
  exit 0
fi

echo "Chargement référentiel INS 2012 (imada)…"
"${PSQL[@]}" -c "DROP SCHEMA IF EXISTS tn_geo_2012 CASCADE;"
"${PSQL[@]}" -f "$SQL_FILE"
echo "tn_geo_2012 chargé."
