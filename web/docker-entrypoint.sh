#!/bin/sh
set -eu
# Défaut : API sur l'hôte (uvicorn local publié sur 8001). En stack Compose complète :
#   API_UPSTREAM=http://api:8000
: "${API_UPSTREAM:=http://host.docker.internal:8001}"
export API_UPSTREAM
envsubst '${API_UPSTREAM}' < /etc/nginx/templates/default.conf.template > /etc/nginx/conf.d/default.conf
exec nginx -g 'daemon off;'
