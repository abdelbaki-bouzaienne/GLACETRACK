#!/usr/bin/env bash
# Pont ADB WSL2 ↔ émulateur Android Windows (Android Studio).
#
#   source ./scripts/wsl-android-bridge.sh
#   flutter devices
#   cd mobile && flutter run -d emulator-5554 \
#     --dart-define=API_BASE=http://10.0.2.2:8001
#
# Stratégie (réseau WSL « mirrored » / NAT) :
#   1) serveur adb LOCAL WSL + « adb connect 127.0.0.1:5555 »
#      (port adb de emulator-5554 — pas besoin de adb -a côté Windows)
#   2) sinon ADB_SERVER_SOCKET vers le serveur Windows
#
# Sûr à sourcer : pas de set -e, pas d'exit du shell parent.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "À lancer avec :  source ./scripts/wsl-android-bridge.sh"
  exit 0
fi

if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "WSL2 non détecté — ce pont n'est pas nécessaire."
  return 0
fi

# SDK Android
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
  "$HOME/android-sdk"
  "/mnt/c/Users/${WIN_USER}/AppData/Local/Android/Sdk"
  "/mnt/c/Android/Sdk"
)
for p in "${CANDIDATES[@]}"; do
  if [[ -n "$p" && -x "$p/platform-tools/adb" ]]; then
    export ANDROID_HOME="$p"
    export ANDROID_SDK_ROOT="$p"
    export PATH="${ANDROID_HOME}/platform-tools:${PATH}"
    echo "ANDROID_HOME=${ANDROID_HOME}"
    break
  fi
done

if ! command -v adb >/dev/null 2>&1; then
  echo "! adb introuvable. Installez platform-tools ou exportez ANDROID_HOME."
  return 0
fi

# Ne pas forcer le serveur Windows — on utilise d'abord un serveur local WSL
unset ADB_SERVER_SOCKET

echo "Démarrage serveur adb local (WSL)…"
adb kill-server >/dev/null 2>&1 || true
adb start-server >/dev/null 2>&1 || true

# emulator-5554 → port adb 5555 ; emulator-5556 → 5557 ; etc.
PORTS=(5555 5557 5559)
CONNECTED=0
for port in "${PORTS[@]}"; do
  echo "adb connect 127.0.0.1:${port} …"
  out="$(adb connect "127.0.0.1:${port}" 2>&1 || true)"
  echo "  → ${out}"
  if echo "$out" | grep -qiE 'connected|already connected'; then
    CONNECTED=1
  fi
done

echo
echo "adb devices :"
adb devices 2>&1 || true
echo

if adb devices 2>/dev/null | grep -Eq 'emulator-|127\.0\.0\.1:[0-9]+\s+device'; then
  echo "OK — émulateur visible depuis WSL."
  echo
  echo "Ensuite :"
  echo "  flutter devices"
  echo "  cd ~/projet/GLACETRACK/mobile"
  # device id peut être emulator-5554 ou 127.0.0.1:5555
  DEV="$(adb devices 2>/dev/null | awk '/\tdevice$/{print $1; exit}')"
  echo "  flutter run -d ${DEV:-emulator-5554} --dart-define=API_BASE=http://10.0.2.2:8001"
  return 0
fi

echo "! Émulateur toujours invisible."
echo "  Vérifiez dans PowerShell Windows :  adb devices  → emulator-5554 device"
echo "  L'AVD doit être démarré (Android Studio Device Manager)."
echo
echo "  Contournement : Run depuis Android Studio (bouton ▶ vert) ou PowerShell :"
echo '    cd \\wsl$\Ubuntu\home\abouzayen\projet\GLACETRACK\mobile'
echo "    # si flutter Windows installé :"
echo "    flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001"
return 0
