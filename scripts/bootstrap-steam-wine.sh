#!/usr/bin/env bash
# SteamPocket Companion Script — Linux / UTM Guest Steam + Wine + Box64 + noVNC Display Bridge
# Usage: ./bootstrap-steam-wine.sh [STEAM_APP_ID] [RESOLUTION]
set -euo pipefail

STEAM_APP_ID="${1:-0}"
RESOLUTION="${2:-1280x720}"
DISPLAY_NUM=":1"
VNC_PORT="5901"
NOVNC_PORT="6080"
GAMEPAD_PORT="6081"
ARCH="$(uname -m)"

echo "============================================================"
echo " SteamPocket — Linux/UTM Wine + noVNC + Gamepad Köprüsü"
echo " Mimari: ${ARCH} | Çözünürlük: ${RESOLUTION} | AppID: ${STEAM_APP_ID}"
echo "============================================================"

if command -v apt-get >/dev/null 2>&1; then
  sudo apt-get update
  sudo apt-get install -y xvfb x11vnc novnc websockify python3 xdotool curl ca-certificates
  if [ "$ARCH" = "x86_64" ]; then
    sudo dpkg --add-architecture i386 || true
    sudo apt-get update
    sudo apt-get install -y wine64 wine32 || sudo apt-get install -y wine
  else
    echo "[Bilgi] ARM64 algılandı. Wine64 + Box64 ikililerinin PATH içinde kurulu olması gerekir."
  fi
fi

export DISPLAY="${DISPLAY_NUM}"
export WINEPREFIX="${WINEPREFIX:-$HOME/.steampocket-prefix}"
export WINEDEBUG="-all"
export WINEESYNC="1"

mkdir -p "$WINEPREFIX"

echo "[1/4] Sanal Xvfb ekranı başlatılıyor (${RESOLUTION})..."
pkill -f "Xvfb ${DISPLAY_NUM}" || true
Xvfb "${DISPLAY_NUM}" -screen 0 "${RESOLUTION}x24" +extension GLX +render -noreset &
sleep 1

echo "[2/4] x11vnc ve noVNC web akışı başlatılıyor (port ${NOVNC_PORT})..."
pkill -f "x11vnc.*${VNC_PORT}" || true
x11vnc -display "${DISPLAY_NUM}" -nopw -forever -shared -noxdamage -rfbport "${VNC_PORT}" &
sleep 1

pkill -f "websockify.*${NOVNC_PORT}" || true
websockify --web=/usr/share/novnc/ "${NOVNC_PORT}" "localhost:${VNC_PORT}" &

echo "[3/4] SteamPocket Gamepad WebSocket köprüsü başlatılıyor (port ${GAMEPAD_PORT})..."
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "${SCRIPT_DIR}/local-display-bridge.py" ]; then
  pkill -f "local-display-bridge.py" || true
  DISPLAY="${DISPLAY_NUM}" python3 "${SCRIPT_DIR}/local-display-bridge.py" --port "${GAMEPAD_PORT}" &
fi

echo ""
echo "============================================================"
echo " HAZIR! SteamPocket iOS uygulamasında şu adresleri kullanın:"
echo "   Display URL : http://127.0.0.1:${NOVNC_PORT}/vnc.html?autoconnect=1&resize=scale"
echo "   Gamepad WS  : ws://127.0.0.1:${GAMEPAD_PORT}/gamepad"
echo "============================================================"

echo "[4/4] Steam / Wine hedefi başlatılıyor..."
STEAM_EXE="$WINEPREFIX/drive_c/Program Files (x86)/Steam/steam.exe"
if [ -f "$STEAM_EXE" ]; then
  if [ "$STEAM_APP_ID" != "0" ]; then
    if [ "$ARCH" = "aarch64" ] && command -v box64 >/dev/null 2>&1; then
      box64 wine64 "$STEAM_EXE" -applaunch "$STEAM_APP_ID"
    else
      wine64 "$STEAM_EXE" -applaunch "$STEAM_APP_ID"
    fi
  else
    wine64 "$STEAM_EXE"
  fi
else
  echo "[Bilgi] $STEAM_EXE bulunamadı. noVNC ekranından SteamSetup.exe veya doğrudan bir .exe başlatabilirsiniz."
  wait
fi
