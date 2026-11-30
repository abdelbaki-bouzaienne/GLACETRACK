#!/usr/bin/env bash
# GLACETRACK — démarrage laptop : DB + API + web (Docker) + app mobile Flutter.
#
# Usage :
#   ./scripts/dev-laptop.sh              # stack Docker + mobile si device dispo
#   ./scripts/dev-laptop.sh --no-mobile  # stack seule (web http://localhost:8080)
#   ./scripts/dev-laptop.sh --device android
#   ./scripts/dev-laptop.sh --device ios
#   ./scripts/dev-laptop.sh --device <id> --api-base http://192.168.1.20:8001
#
# Prérequis laptop :
#   - Docker + Compose (`docker compose` v2 OU `docker-compose` v1)
#   - Pour le mobile : Flutter 3.22+ + Android Studio / Xcode
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

NO_MOBILE=0
NO_BUILD=0
DEVICE=""
API_BASE=""
API_PORT=8001
# Rempli après détection : tableau bash ex. (docker compose) ou (docker-compose)
COMPOSE=()

usage() {
  sed -n '2,14p' "$0" | sed 's/^# \?//'
  exit 0
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-mobile) NO_MOBILE=1; shift ;;
    --no-build)  NO_BUILD=1; shift ;;
    --device)    DEVICE="${2:-}"; shift 2 ;;
    --api-base)  API_BASE="${2:-}"; shift 2 ;;
    -h|--help)   usage ;;
    *) echo "Option inconnue : $1 (voir --help)"; exit 1 ;;
  esac
done

log()  { printf '\n\033[1;36m==>\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m✗\033[0m %s\n' "$*"; exit 1; }

need() {
  command -v "$1" >/dev/null 2>&1 || die "Commande requise introuvable : $1"
}

compose() {
  "${COMPOSE[@]}" "$@"
}

# docker-compose 1.29 + Docker Engine récent : KeyError 'ContainerConfig' au recreate.
# Contournement : stop+rm AVANT up (sans -v → volumes DB conservés).
# Important : `rm -f` seul ignore les conteneurs encore running (« No stopped containers »).
compose_recreate() {
  local build_flag=()
  if [[ "${1:-}" == "--build" ]]; then
    build_flag=(--build)
    shift
  fi
  local services=("$@")
  if [[ "${COMPOSE[*]}" == *docker-compose* ]]; then
    warn "Compose v1 : stop+rm forcé (évite KeyError ContainerConfig)"
    # -s = stop avant rm ; -f = sans confirmation
    compose rm -fs "${services[@]}" >/dev/null 2>&1 || true
    # Filet : docker rm -f sur les IDs encore présents (noms projet_service_N)
    local ids
    ids="$(compose ps -aq "${services[@]}" 2>/dev/null || true)"
    if [[ -n "${ids}" ]]; then
      # shellcheck disable=SC2086
      docker rm -f ${ids} >/dev/null 2>&1 || true
    fi
  fi
  compose up -d "${build_flag[@]}" "${services[@]}"
}

# --- Prérequis Docker / Compose ---
need docker
if docker compose version >/dev/null 2>&1; then
  COMPOSE=(docker compose)
  ok "Compose : docker compose (plugin v2)"
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE=(docker-compose)
  ok "Compose : docker-compose (binaire classique)"
else
  die "Ni « docker compose » ni « docker-compose » trouvé.
Installe Docker Desktop, ou :
  sudo apt install docker-compose-plugin
  # ou
  sudo apt install docker-compose"
fi

# --- Stack DB / API / web ---
# 1) DB d'abord (init SQL long au 1er boot), 2) api+web ensuite
log "Démarrage PostgreSQL/PostGIS (1er boot = init SQL, patience…)"
if [[ "$NO_BUILD" -eq 1 ]]; then
  compose up -d db
else
  compose up -d --build db
fi

log "Attente fin d'init SQL (pg_isready + compte admin + colonnes email)"
DB_OK=0
for i in $(seq 1 120); do
  if compose exec -T db pg_isready -U postgres -d glacetrack >/dev/null 2>&1 \
    && compose exec -T db psql -U postgres -d glacetrack -tAc \
      "SELECT 1 FROM information_schema.columns WHERE table_name='utilisateur' AND column_name='email'" 2>/dev/null | grep -q 1 \
    && compose exec -T db psql -U postgres -d glacetrack -tAc \
      "SELECT 1 FROM utilisateur WHERE identifiant='admin'" 2>/dev/null | grep -q 1; then
    ok "Base initialisée (${i}×2s) — admin + email OK"
    DB_OK=1
    break
  fi
  if [[ $((i % 15)) -eq 0 ]]; then
    warn "Toujours en init DB… (${i}/120) — docker-compose logs --tail=30 db"
  fi
  sleep 2
done
if [[ "$DB_OK" -ne 1 ]]; then
  warn "DB pas prête — derniers logs :"
  compose logs --tail=80 db || true
  compose ps -a || true
  die "Timeout DB. Recréer le volume : docker-compose down -v && ./scripts/dev-laptop.sh --no-mobile"
fi

log "Démarrage API + web"
if [[ "$NO_BUILD" -eq 1 ]]; then
  compose_recreate api web
else
  compose_recreate --build api web
fi

log "Attente santé API sur http://127.0.0.1:${API_PORT}/health"
for i in $(seq 1 60); do
  if curl -sf "http://127.0.0.1:${API_PORT}/health" >/dev/null 2>&1; then
    ok "API prête"
    break
  fi
  if [[ "$i" -eq 60 ]]; then
    warn "API pas joignable sur :${API_PORT}"
    warn "Port occupé ?  sudo lsof -i :${API_PORT}"
    compose logs --tail=60 api || true
    compose ps -a || true
    die "Timeout API"
  fi
  sleep 2
done

ok "Web  → http://localhost:8080"
ok "API  → http://localhost:${API_PORT}/docs"
ok "DB   → localhost:5433  (postgres / postgres)"
echo
echo "Comptes démo :"
echo "  technicien / tech123   auditeur / audit123"
echo "  client.rd01 / client123   resp.rgtun01 / gros123"
echo "  admin / admin123   resp.societe / societe123"

if [[ "$NO_MOBILE" -eq 1 ]]; then
  log "Stack seule (mobile ignoré : --no-mobile)"
  exit 0
fi

# --- Flutter ---
log "Préparation app mobile"
if ! command -v flutter >/dev/null 2>&1; then
  for candidate in \
    "$HOME/flutter/bin/flutter" \
    "$HOME/development/flutter/bin/flutter" \
    /opt/flutter/bin/flutter \
    /tmp/flutter/bin/flutter
  do
    if [[ -x "$candidate" ]]; then
      export PATH="$(dirname "$candidate"):$PATH"
      ok "Flutter trouvé : $candidate"
      break
    fi
  done
fi

if ! command -v flutter >/dev/null 2>&1; then
  warn "Flutter introuvable — stack web/API/DB tourne déjà (http://localhost:8080)."
  echo
  echo "Install Flutter (Ubuntu / Debian) puis relance ce script :"
  echo "  cd ~"
  echo "  git clone https://github.com/flutter/flutter.git -b stable --depth 1"
  echo "  echo 'export PATH=\"\$HOME/flutter/bin:\$PATH\"' >> ~/.bashrc"
  echo "  source ~/.bashrc"
  echo "  flutter doctor"
  echo "  # Android : Android Studio + SDK + émulateur (ou téléphone USB + débogage)"
  echo "  ./scripts/dev-laptop.sh --device android"
  echo
  echo "Doc : mobile/README.md"
  exit 0
fi

flutter config --no-analytics >/dev/null 2>&1 || true
(
  cd "$ROOT/mobile"
  flutter pub get
)

# Choisir device
pick_device() {
  if [[ -n "$DEVICE" ]]; then
    echo "$DEVICE"
    return
  fi
  # Préférer un id android / ios réel listé par flutter devices
  local line id
  line="$(flutter devices --machine 2>/dev/null | python3 -c '
import json,sys
try:
  devices=json.load(sys.stdin)
except Exception:
  sys.exit(0)
prefer=("android","ios")
# physical / emulator android-ios first
for p in prefer:
  for d in devices:
    plat=(d.get("targetPlatform") or "")
    if p in plat and d.get("id"):
      print(d["id"]); sys.exit(0)
for d in devices:
  if d.get("id") and d.get("targetPlatform") not in ("web-javascript","linux","darwin","windows"):
    print(d["id"]); sys.exit(0)
' 2>/dev/null || true)"
  if [[ -n "$line" ]]; then
    echo "$line"
    return
  fi
  echo ""
}

DEV_ID="$(pick_device)"
if [[ -z "$DEV_ID" ]]; then
  warn "Aucun appareil Android/iOS détecté."
  flutter devices || true
  echo
  if grep -qi microsoft /proc/version 2>/dev/null; then
    warn "WSL2 détecté : l'émulateur Android Studio (Windows) n'est pas visible ici."
    echo "  1) PowerShell Windows :"
    echo "       adb kill-server && adb -a -P 5037 start-server && adb devices"
    echo "  2) WSL :"
    echo "       source ./scripts/wsl-android-bridge.sh"
    echo "       cd mobile && flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001"
    echo "  Doc : mobile/README.md (section WSL2)"
  else
    warn "Démarre un émulateur Android (Android Studio → Device Manager) ou branche un téléphone,"
    warn "puis : ./scripts/dev-laptop.sh --device android"
  fi
  warn "Stack web/API/DB reste disponible."
  exit 0
fi

# API_BASE selon la plateforme
if [[ -z "$API_BASE" ]]; then
  case "$DEV_ID" in
    *android*|*emulator*)
      API_BASE="http://10.0.2.2:${API_PORT}"
      ;;
    *)
      # iOS simu / device physique : localhost OK pour simu ; device USB → IP LAN
      API_BASE="http://127.0.0.1:${API_PORT}"
      ;;
  esac
fi

log "Lancement Flutter sur « $DEV_ID » (API_BASE=$API_BASE)"
cd "$ROOT/mobile"
exec flutter run -d "$DEV_ID" --dart-define="API_BASE=${API_BASE}"
