#!/usr/bin/env bash
# Pont ADB WSL2 ↔ émulateur Android Windows.
#   source ./scripts/wsl-android-bridge.sh
#
# Si Connection refused partout : installez Flutter sous Windows et lancez
# depuis Android Studio (SDK path C:\...\flutter) — voir mobile/README.md.
#
# Sûr à sourcer.

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  echo "À lancer avec :  source ./scripts/wsl-android-bridge.sh"
  exit 0
fi

if ! grep -qi microsoft /proc/version 2>/dev/null; then
  echo "WSL2 non détecté."
  return 0
fi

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
  echo "! adb introuvable"
  return 0
fi

unset ADB_SERVER_SOCKET
adb kill-server >/dev/null 2>&1 || true
adb start-server >/dev/null 2>&1 || true

NS_HOST="$(grep -m1 '^nameserver' /etc/resolv.conf 2>/dev/null | awk '{print $2}')"
# Hôtes à sonder : localhost (mirrored) + IP hôte Windows (NAT)
HOSTS=("127.0.0.1")
if [[ -n "${NS_HOST}" && "${NS_HOST}" != "127.0.0.1" ]]; then
  HOSTS+=("${NS_HOST}")
fi
# Parfois l'IP Windows est aussi sur eth0 gateway
GW="$(ip route show default 2>/dev/null | awk '{print $3; exit}')"
if [[ -n "${GW}" && "${GW}" != "127.0.0.1" ]]; then
  HOSTS+=("${GW}")
fi

PORTS=(5555 5557 5559)
CONNECTED=0
for host in "${HOSTS[@]}"; do
  for port in "${PORTS[@]}"; do
    echo "adb connect ${host}:${port} …"
    out="$(adb connect "${host}:${port}" 2>&1 || true)"
    echo "  → ${out}"
    if echo "$out" | grep -qiE 'connected|already connected'; then
      CONNECTED=1
    fi
  done
done

echo
echo "adb devices :"
adb devices 2>&1 || true
echo

DEV="$(adb devices 2>/dev/null | awk '/\tdevice$/{print $1; exit}')"
if [[ -n "${DEV}" ]]; then
  echo "OK — device : ${DEV}"
  echo "  flutter run -d ${DEV} --dart-define=API_BASE=http://10.0.2.2:8001"
  return 0
fi

echo "! WSL ne peut pas atteindre les ports 5555/5557 de l'émulateur Windows."
echo
echo "=== Chemin recommandé (Android Studio + Flutter Windows) ==="
echo "1) Télécharger Flutter Windows : https://docs.flutter.dev/get-started/install/windows"
echo "   Extraire vers  C:\\src\\flutter"
echo "2) PowerShell :"
echo '     [System.Environment]::SetEnvironmentVariable("Path", $env:Path + ";C:\src\flutter\bin", "User")'
echo "3) Android Studio → Settings → Flutter → Flutter SDK path ="
echo "     C:\\src\\flutter"
echo "   (PAS \\\\wsl$\\... — cause « Dart SDK / device daemon » + UNC)"
echo "4) Additional run args : --dart-define=API_BASE=http://10.0.2.2:8001"
echo "5) Run ▶ sur Medium Phone"
echo
echo "Optionnel .wslconfig (Windows) pour faciliter le pont plus tard :"
echo "  %UserProfile%\\.wslconfig  →"
echo "    [wsl2]"
echo "    networkingMode=mirrored"
echo "  puis : wsl --shutdown  (PowerShell) et rouvrir WSL"
return 0
