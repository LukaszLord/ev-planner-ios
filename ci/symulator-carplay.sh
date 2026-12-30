#!/bin/bash
# EV Planner: uruchamia aplikację w symulatorze iPhone'a z ekranem CarPlay i robi zdjęcia (ios.yml, zadanie symulator).
# Użycie: ci/symulator-carplay.sh ŚCIEŻKA/App.app
# Zdjęcia trafiają do dziennika jako base64 między znacznikami „ZDJECIE nazwa … KONIEC” (plików z Actions Claude nie pobierze).
set -u
APP="$1"; ID=pl.evplanner.app; OUT="${RUNNER_TEMP:-/tmp}/zdjecia"; mkdir -p "$OUT"
KLIK="$OUT/klik"; swiftc "$(dirname "$0")/klik.swift" -o "$KLIK"

# zdjęcie zmniejszone i wypisane do dziennika: pokaz plik nazwa [najdłuższy bok]
pokaz() {
  [ -s "$1" ] || { echo "brak zdjęcia $2"; return; }
  sips -s format jpeg -s formatOptions 70 -Z "${3:-1200}" "$1" --out "$OUT/$2.jpg" >/dev/null
  echo "ZDJECIE $2"; base64 -b 3000 -i "$OUT/$2.jpg"; echo "KONIEC $2"
}
ekran() { screencapture -x -C "$OUT/$1.png"; pokaz "$OUT/$1.png" "$1" 1600; }
# osascript potrafi czekać bez końca na zgodę systemu, dlatego z limitem czasu
skrypt() { perl -e 'alarm 20; exec @ARGV' osascript -e "$1" 2>&1; }

# 1. Najnowszy iPhone w symulatorze
UDID=$(xcrun simctl list devices available -j | python3 -c "import json,sys,re
d=json.load(sys.stdin)['devices']; k=max((k for k in d if 'iOS' in k and any('iPhone' in x['name'] for x in d[k])), key=lambda k:[int(n) for n in re.findall(r'\d+',k)])
print([x['udid'] for x in d[k] if 'iPhone' in x['name']][0]); print(k,file=sys.stderr)")
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b | tail -1

# 2. Serwer próbny z przykładowymi danymi; aplikacja: zgoda na lokalizację, pozycja w Warszawie
python3 "$(dirname "$0")/serwer-probny.py" > "$OUT/serwer.log" 2>&1 &
SERWER=$!
xcrun simctl install "$UDID" "$APP" || exit 1
xcrun simctl privacy "$UDID" grant location-always $ID
xcrun simctl location "$UDID" set 52.2297,21.0122
defaults write com.apple.iphonesimulator CarPlay -bool YES
open -a Simulator --args -CurrentDeviceUDID "$UDID"; sleep 12

# 3. Ekran CarPlay z menu Symulatora
skrypt 'tell application "Simulator" to activate'
skrypt 'tell application "System Events" to tell process "Simulator" to get name of menu items of menu 1 of menu bar item "I/O" of menu bar 1'
skrypt 'tell application "System Events" to tell process "Simulator" to get name of menu items of menu 1 of menu item "External Displays" of menu 1 of menu bar item "I/O" of menu bar 1'
skrypt 'tell application "System Events" to tell process "Simulator" to click menu item "CarPlay" of menu 1 of menu item "External Displays" of menu 1 of menu bar item "I/O" of menu bar 1'
# okno auta bywa gotowe po kilku sekundach albo po minucie, zależnie od maszyny
rog() { skrypt 'tell application "System Events" to tell process "Simulator" to get position of (first window whose name contains "CarPlay")' | tr -d ' '; }
for i in $(seq 1 30); do ROG=$(rog); [[ "$ROG" =~ ^-?[0-9]+,-?[0-9]+$ ]] && break; sleep 5; done
[[ "$ROG" =~ ^-?[0-9]+,-?[0-9]+$ ]] || { echo "okno CarPlay się nie pojawiło: $ROG"; ekran bez-okna-carplay; exit 0; }
sleep 25
skrypt 'tell application "System Events" to tell process "Simulator" to get {name, position, size} of windows'
xcrun simctl io "$UDID" enumerate | head -60
xcrun simctl io "$UDID" screenshot --display=external "$OUT/auto.png"; pokaz "$OUT/auto.png" auto

# 4. Zdjęcia kolejnych ekranów. Najpierw trzeba otworzyć EV Planner na ekranie auta (stuknięcie w ikonę).
xcrun simctl spawn "$UDID" defaults write $ID evp_car_lang pl
xcrun simctl location "$UDID" clear; xcrun simctl location "$UDID" set 52.2297,21.0122 # podłączenie ekranu auta potrafi wrócić do San Francisco
# ikona EV Planner leży 127 × 201 punktów od rogu okna „… – CarPlay” (sprawdzone na zdjęciu z 27.12, iOS 26.5)
ROG=$(rog)
echo "okno CarPlay: $ROG"
X=$(( ${ROG%,*} + 127 )); Y=$(( ${ROG#*,} + 201 ))
otwarta() { grep -q pokaz "$OUT/serwer.log"; }
# Dotyk ekranu auta w Symulatorze czasem w ogóle nie działa (28.12 nie reagowała nawet ikona „Settings” Apple), dlatego kilka prób:
# okno na wierzch i stuknięcie, a po dwóch nieudanych – odłączenie i ponowne podłączenie ekranu, potem Symulator od nowa.
wyswietlacz() { skrypt "tell application \"System Events\" to tell process \"Simulator\" to click menu item \"$1\" of menu 1 of menu item \"External Displays\" of menu 1 of menu bar item \"I/O\" of menu bar 1"; }
for proba in 1 2 3 4 5 6; do
  otwarta && break
  if [ $proba = 3 ]; then echo "ekran auta od nowa"; wyswietlacz Disabled; sleep 8; wyswietlacz CarPlay; sleep 30; fi
  if [ $proba = 5 ]; then
    echo "Symulator od nowa"; skrypt 'tell application "Simulator" to quit'; sleep 8; xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" -b | tail -1
    open -a Simulator --args -CurrentDeviceUDID "$UDID"; sleep 15; [[ "$(rog)" =~ ^-?[0-9]+,-?[0-9]+$ ]] || wyswietlacz CarPlay; sleep 40
    xcrun simctl location "$UDID" set 52.2297,21.0122
  fi
  R=$(rog); [[ "$R" =~ ^-?[0-9]+,-?[0-9]+$ ]] && { X=$(( ${R%,*} + 127 )); Y=$(( ${R#*,} + 201 )); }
  skrypt 'tell application "System Events" to tell process "Simulator" to perform action "AXRaise" of (first window whose name contains "CarPlay")'
  "$KLIK" $(( X + 173 )) $(( Y - 187 )); sleep 1 # pasek tytułu: okno staje się aktywne
  echo "stuknięcie $proba: $X $Y"
  if [ $(( proba % 2 )) = 1 ]; then "$KLIK" $X $Y; else skrypt "tell application \"System Events\" to tell process \"Simulator\" to click at {$X, $Y}"; fi
  for i in 1 2 3 4 5; do otwarta && break; sleep 4; done
done
co() { curl -s -G --data-urlencode "co=$1" "http://localhost:8123/rob" >/dev/null; sleep "${2:-6}"; }
foto() { xcrun simctl io "$UDID" screenshot --display=external "$OUT/$1.png"; pokaz "$OUT/$1.png" "$1"; }
# bez aplikacji na ekranie auta: zdjęcie, próba uruchomienia na telefonie i dziennik systemu, żeby było wiadomo dlaczego
if ! otwarta; then
  echo "aplikacja nie otworzyła się na ekranie auta"; ekran po-stuknieciu
  xcrun simctl spawn "$UDID" launchctl list | grep -i evplanner
  "$KLIK" $(( X + 247 )) $(( Y - 92 )); sleep 5; ekran proba-ustawienia # czy stuka się w ogóle cokolwiek
  xcrun simctl launch "$UDID" $ID; sleep 12; xcrun simctl io "$UDID" screenshot "$OUT/telefon.png"; pokaz "$OUT/telefon.png" telefon 900
  xcrun simctl spawn "$UDID" launchctl list | grep -i evplanner
  "$KLIK" $(( X - 74 )) $(( Y + 73 )); sleep 3; "$KLIK" $X $Y; sleep 12; ekran po-uruchomieniu-na-telefonie
  xcrun simctl spawn "$UDID" log show --last 4m --style compact --predicate '(process == "App") OR ((process == "CarPlay" OR process == "SpringBoard") AND eventMessage CONTAINS "evplanner")' 2>/dev/null | grep -iE 'error|fault|exception|terminat|crash|scene|launch|evplanner' | cut -c1-400 | tail -80
  ls -la ~/Library/Logs/DiagnosticReports/
fi
if grep -q pokaz "$OUT/serwer.log"; then
  foto 01-w-poblizu
  # czy pinezki z cenami rysują się po chwili i po przybliżeniu (przycisk + na mapie); okno pokazuje ekran 800 × 480 w połowie wielkości
  sleep 15; foto 01b-po-chwili
  minus() { "$KLIK" $(( X + 276 )) $(( Y + 77 )); sleep 5; }
  plus() { "$KLIK" $(( X + 276 )) $(( Y + 32 )); sleep 5; }
  plus; foto 01c-plus; plus; foto 01d-plus-plus; plus; foto 01e-plus-3
  minus; minus; minus; minus; foto 01f-minus; minus; foto 01g-minus-2; plus; plus
  co menu; foto 02-menu
  co "stuknij Wyznacz trasę"; foto 03-cel
  co pierwszy 6; foto 04-warianty          # iOS 26: bez wiersza „Szukaj miejsca”
  co "stuknij Bateria na start"; foto 05-bateria; co wstecz 6
  co "stuknij Więcej opcji"; foto 06-wiecej-opcji
  co "stuknij Przyczepa"; foto 07-przyczepa; co wstecz; co wstecz 6
  co "stuknij Najtańsza"; foto 08-wariant
  co postoje-wariantu; foto 09-postoje-wariantu; co wstecz
  co jedz 6; foto 10-trasa
  co malo; foto 11-trasa-za-malo-baterii
  co dane; foto 12-dane-z-auta; co wstecz
  co postoje; foto 13-postoje
  co w-dol; foto 14-w-poblizu-w-jezdzie
  co karta; foto 15-karta
  co w-dol; co menu; co "stuknij Najtańsze" 6; foto 16-najtansze
  co w-dol; co menu; co "stuknij Filtry"; foto 17-filtry
  # filtr zmieniony w aplikacji: otwarty ekran Filtry i lista mają się zmienić same (konto pytane co 15 s)
  konto() { curl -s -G --data-urlencode "filter=$1" "http://localhost:8123/konto" >/dev/null; sleep "${2:-20}"; }
  konto '{"minKw":100,"ccs2":true,"maxPrice":2.8,"sort":"price"}'; foto 18-filtry-z-aplikacji
  co "stuknij Inne filtry"; foto 18b-inne-filtry-wylaczone; co "stuknij Inne filtry"
  co w-dol 8; foto 19-lista-po-filtrach-z-aplikacji
  konto '{"minKw":250}' 24; foto 19b-dwie-daleko-od-siebie # pojedyncze pinezki, bez łączenia w grupę
  konto '{"minKw":50,"operator":"Nieznana"}' 24; foto 20-nic-nie-pasuje
fi
tail -40 "$OUT/serwer.log"; kill $SERWER

# 5. Awarie aplikacji, jeśli były
for f in ~/Library/Logs/DiagnosticReports/{App,EV}*.ips; do [ -f "$f" ] && head -c 6000 "$f"; done
exit 0
