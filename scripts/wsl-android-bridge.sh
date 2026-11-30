#!/usr/bin/env bash
# Pont ADB WSL2 ↔ émulateur Android Windows (Android Studio).
#
#   source ./scripts/wsl-android-bridge.sh
#   flutter devices
#   cd mobile && flutter run -d emulator-5554 \
#     --dart-define=API_BASE=http://10.0.2.2:8001
#
# AVANT (PowerShell Windows — obligatoire) :
#   $adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
#   & $adb kill-server
#   & $adb -a -P 5037 start-server
#   & $adb devices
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

# SDK Android (WSL ou Windows monté)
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

# Candidats hôte pour le serveur adb Windows :
# - 127.0.0.1 : mode réseau « mirrored » WSL récent
# - nameserver /etc/resolv.conf : mode NAT classique
NS_HOST="$(grep -m1 '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print $2}')"
HOSTS=("127.0.0.1")
if [[ -n "${NS_HOST}" && "${NS_HOST}" != "127.0.0.1" ]]; then
  HOSTS+=("${NS_HOST}")
fi

unset ADB_SERVER_SOCKET
CHOSEN=""
for h in "${HOSTS[@]}"; do
  echo "Essai serveur adb Windows sur ${h}:5037 …"
  export ADB_SERVER_SOCKET="tcp:${h}:5037"
  if adb devices >/tmp/glacetrack-adb-devices.txt 2>/tmp/glacetrack-adb-err.txt; then
    if grep -Eq 'emulator-|device$' /tmp/glacetrack-adb-devices.txt 2>/dev/null \
      || grep -q $'\tdevice' /tmp/glacetrack-adb-devices.txt 2>/dev/null; then
      CHOSEN="$h"
      break
    fi
    # Connexion OK mais liste vide → serveur joignable quand même
    if grep -q 'List of devices' /tmp/glacetrack-adb-devices.txt 2>/dev/null \
      && ! grep -qi 'cannot connect\|Connection refused\|failed to connect' /tmp/glacetrack-adb-err.txt 2>/dev/null; then
      CHOSEN="$h"
      break
    fi
  fi
  # Échec : essayer le suivant
  unset ADB_SERVER_SOCKET
done

if [[ -z "${CHOSEN}" ]]; then
  unset ADB_SERVER_SOCKET
  echo
  echo "! Impossible de joindre le serveur adb Windows (Connection refused)."
  echo "  Ouvrez PowerShell Windows et lancez EXACTEMENT :"
  echo
  echo '    $adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"'
  echo '    & $adb kill-server'
  echo '    & $adb -a -P 5037 start-server'
  echo '    & $adb devices'
  echo
  echo "  Vous devez voir emulator-5554. Puis dans WSL :"
  echo "    source ./scripts/wsl-android-bridge.sh"
  echo
  echo "  Alternative plus simple : lancer Flutter depuis PowerShell Windows :"
  echo '    cd \\wsl$\Ubuntu\home\$env:USERNAME\projet\GLACETRACK\mobile'
  echo "    flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001"
  return 0
fi

export ADB_SERVER_SOCKET="tcp:${CHOSEN}:5037"
echo "ADB_SERVER_SOCKET=${ADB_SERVER_SOCKET}"
echo
echo "adb devices :"
cat /tmp/glacetrack-adb-devices.txt 2>/dev/null || adb devices
echo
echo "Ensuite :"
echo "  flutter devices"
echo "  cd ~/projet/GLACETRACK/mobile"
echo "  flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001"
return 0
