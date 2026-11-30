#!/usr/bin/env bash
# Cron wrapper — digests GLACETRACK
# Exemple : 0 7 * * * cd /opt/glacetrack/backend && ./scripts/run_digests.sh --daily
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export PYTHONPATH="${PYTHONPATH:-$ROOT}"
if [[ -f "$ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi
exec python3 -m app.digests "$@"
