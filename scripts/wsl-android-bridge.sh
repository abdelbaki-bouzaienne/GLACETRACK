#!/usr/bin/env bash
# Pont ADB WSL2 ↔ émulateur Android Windows (Android Studio).
#
# IMPORTANT : à charger avec « source » (ne doit PAS tuer le terminal).
#
#   source ./scripts/wsl-android-bridge.sh
#   flutter devices
#   cd mobile && flutter run -d emulator-5554 \
#     --dart-define=API_BASE=http://10.0.2.2:8001
#
# Une fois par session Windows (PowerShell) :
#   $adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
#   & $adb kill-server
#   & $adb -a -P 5037 start-server
#   & $adb devices
#
# Sûr à sourcer : pas de « set -e », pas de « exit » (seulement return).

# Détecter si on est sourcé (sinon rappeler d'utiliser source)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "À lancer avec :  source ./scripts/wsl-android-bridge.sh"
  echo "(ne pas exécuter directement — ça n'exporter pas le PATH du terminal)"
  exit 0
fi

if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "WSL2 non détecté — ce pont n'est pas nécessaire."
  return 0
fi

WIN_HOST="$(grep -m1 '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print $2}')"
if [[ -z "${WIN_HOST}" ]]; then
  echo "! Impossible de lire l'IP hôte Windows (/etc/resolv.conf)."
  return 0
fi

# SDK Android Windows monté sous /mnt/c
WIN_USER=""
if command -v cmd.exe >/dev/null 2>&1; then
  WIN_USER="$(cmd.exe /c "echo %USERNAME%" 2>/dev/null | tr -d '\r' | tr -d ' ')"
fi
if [[ -z "${WIN_USER}" && -d /mnt/c/Users ]]; then
  WIN_USER="$(ls /mnt/c/Users 2>/dev/null | grep -Ev '^(Public|Default|All Users|desktop.ini)$' | head -1)"
fi

CANDIDATES=(
  "${ANDROID_HOME:-}"
  "${ANDROID_SDK_ROOT:-}"
  "/mnt/c/Users/${WIN_USER}/AppData/Local/Android/Sdk"
  "/mnt/c/Android/Sdk"
)
for p in "${CANDIDATES[@]}"; do
  if [[ -n "$p" && -d "$p/platform-tools" ]]; then
    export ANDROID_HOME="$p"
    export ANDROID_SDK_ROOT="$p"
    export PATH="${ANDROID_HOME}/platform-tools:${PATH}"
    echo "ANDROID_HOME=${ANDROID_HOME}"
    break
  fi
done

if [[ -z "${ANDROID_HOME:-}" ]]; then
  echo "! SDK Android Windows introuvable sous /mnt/c"
  echo "  Exemple : export ANDROID_HOME=/mnt/c/Users/<vous>/AppData/Local/Android/Sdk"
fi

export ADB_SERVER_SOCKET="tcp:${WIN_HOST}:5037"
echo "ADB_SERVER_SOCKET=${ADB_SERVER_SOCKET}"
echo

if command -v adb >/dev/null 2>&1; then
  echo "adb devices :"
  adb devices 2>/dev/null || echo "! adb devices a échoué — démarrez le serveur Windows (adb -a -P 5037 start-server)"
else
  echo "! adb absent du PATH — ajoutez platform-tools du SDK Windows"
fi

echo
echo "Ensuite (le terminal reste ouvert) :"
echo "  flutter devices"
echo "  cd ~/projet/GLACETRACK/mobile"
echo "  flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001"
return 0
