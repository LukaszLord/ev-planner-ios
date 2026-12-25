#!/bin/bash
# EV Planner: uruchamia aplikację w symulatorze iPhone'a z ekranem CarPlay i robi zdjęcia (ios.yml, zadanie symulator).
# Użycie: ci/symulator-carplay.sh ŚCIEŻKA/App.app
# Zdjęcia trafiają do dziennika jako base64 między znacznikami „ZDJECIE nazwa … KONIEC” (plików z Actions Claude nie pobierze).
set -u
APP="$1"; ID=pl.evplanner.app; OUT="${RUNNER_TEMP:-/tmp}/zdjecia"; mkdir -p "$OUT"

# zdjęcie zmniejszone do 1200 px i wypisane do dziennika
pokaz() {
  [ -s "$1" ] || { echo "brak zdjęcia $1"; return; }
  sips -s format jpeg -s formatOptions 70 -Z "${3:-1200}" "$1" --out "$OUT/$2.jpg" >/dev/null
  echo "ZDJECIE $2"; base64 -b 3000 -i "$OUT/$2.jpg"; echo "KONIEC $2"
}

# 1. Symulator z włączonym ekranem CarPlay
UDID=$(xcrun simctl list devices available -j | python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for k in sorted(d) if 'iOS' in k for x in d[k] if 'iPhone' in x['name']][-1])")
defaults write com.apple.iphonesimulator CarPlay -bool YES
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -1
open -a Simulator --args -CurrentDeviceUDID "$UDID"; sleep 15

# 2. Aplikacja: zgoda na lokalizację, pozycja pod Łodzią
xcrun simctl install "$UDID" "$APP" || exit 1
xcrun simctl privacy "$UDID" grant location-always $ID
xcrun simctl location "$UDID" set 51.90,19.60
xcrun simctl launch "$UDID" $ID; sleep 15
xcrun simctl io "$UDID" screenshot "$OUT/telefon.png"; pokaz "$OUT/telefon.png" telefon 700

# 3. Okno CarPlay z menu Symulatora i zdjęcia
osascript -e 'tell application "Simulator" to activate' -e 'delay 1' \
  -e 'tell application "System Events" to tell process "Simulator" to click menu item "CarPlay" of menu 1 of menu item "External Displays" of menu 1 of menu bar item "I/O" of menu bar 1' 2>&1
sleep 12
xcrun simctl io "$UDID" enumerate
xcrun simctl io "$UDID" screenshot --display=external "$OUT/auto.png"; pokaz "$OUT/auto.png" auto
screencapture -x "$OUT/ekran.png"; pokaz "$OUT/ekran.png" ekran 1600
osascript -e 'tell application "System Events" to tell process "Simulator" to get {name, position, size} of windows' 2>&1

# 4. Awarie aplikacji, jeśli były
ls ~/Library/Logs/DiagnosticReports/ 2>/dev/null | grep -i '^App' && head -c 6000 ~/Library/Logs/DiagnosticReports/App*.ips
exit 0
