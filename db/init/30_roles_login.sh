#!/bin/bash
# Rend les rôles applicatifs connectables (LOGIN) avec un mot de passe par environnement.
set -euo pipefail

: "${APP_SOCIETE_PASSWORD:=societe_dev}"
: "${APP_GROS_PASSWORD:=gros_dev}"
: "${POSTGRES_USER:=postgres}"
: "${POSTGRES_DB:=glacetrack}"

PSQL=(psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB")
if [[ -n "${PGHOST:-}" ]]; then
  PSQL+=(--host "$PGHOST")
fi

"${PSQL[@]}" <<-SQL
	ALTER ROLE app_societe LOGIN PASSWORD '${APP_SOCIETE_PASSWORD}';
	ALTER ROLE app_gros    LOGIN PASSWORD '${APP_GROS_PASSWORD}';
	GRANT CONNECT ON DATABASE ${POSTGRES_DB} TO app_societe, app_gros;
SQL
