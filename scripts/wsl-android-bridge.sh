#!/usr/bin/env bash
# Pont ADB WSL2 ↔ émulateur Android Windows (Android Studio).
#
# Problème : Flutter dans WSL ne voit que « Linux (desktop) » alors que
# l'émulateur tourne côté Windows.
#
# Usage (dans WSL, après démarrage de l'AVD dans Android Studio) :
#   source ./scripts/wsl-android-bridge.sh
#   flutter devices
#   cd mobile && flutter run -d emulator-5554 \
#     --dart-define=API_BASE=http://10.0.2.2:8001
#
# Une fois par session Windows (PowerShell) — démarrer le serveur adb
# en écoute sur toutes les interfaces :
#   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" kill-server
#   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -a -P 5037 start-server
#   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" devices
set -euo pipefail

if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "Ce script est destiné à WSL2 (environnement Windows détecté absent)."
  return 0 2>/dev/null || exit 0
fi

WIN_HOST="$(grep -m1 nameserver /etc/resolv.conf 2>/dev/null | awk '{print $2}')"
if [[ -z "${WIN_HOST}" ]]; then
  echo "Impossible de lire l'IP hôte Windows (/etc/resolv.conf)."
  return 1 2>/dev/null || exit 1
fi

# SDK Android Windows monté sous /mnt/c (chemin utilisateur courant)
WIN_USER="$(cmd.exe /c echo %USERNAME% 2>/dev/null | tr -d '\r' || true)"
if [[ -z "${WIN_USER}" ]]; then
  WIN_USER="$(ls /mnt/c/Users 2>/dev/null | grep -v Public | head -1 || true)"
fi
CANDIDATES=(
  "/mnt/c/Users/${WIN_USER}/AppData/Local/Android/Sdk"
  "/mnt/c/Android/Sdk"
  "${ANDROID_HOME:-}"
  "${ANDROID_SDK_ROOT:-}"
)
for p in "${CANDIDATES[@]}"; do
  if [[ -n "$p" && -d "$p" ]]; then
    export ANDROID_HOME="$p"
    export ANDROID_SDK_ROOT="$p"
    break
  fi
done

if [[ -n "${ANDROID_HOME:-}" && -d "${ANDROID_HOME}/platform-tools" ]]; then
  export PATH="${ANDROID_HOME}/platform-tools:${PATH}"
  echo "ANDROID_HOME=${ANDROID_HOME}"
else
  echo "! SDK Android Windows introuvable sous /mnt/c — installez platform-tools"
  echo "  ou exportez ANDROID_HOME manuellement."
fi

export ADB_SERVER_SOCKET="tcp:${WIN_HOST}:5037"
echo "ADB_SERVER_SOCKET=${ADB_SERVER_SOCKET}"
echo
echo "Vérification adb devices (serveur Windows)…"
if command -v adb >/dev/null 2>&1; then
  adb devices || true
else
  echo "! adb absent du PATH WSL — utilisez celui du SDK Windows monté."
fi
echo
echo "Ensuite :"
echo "  flutter devices"
echo "  cd mobile && flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001"
