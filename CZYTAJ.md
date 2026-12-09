# EV Planner: aplikacja na iPhone'a (Capacitor)

Ta sama „skorupka” co na Androidzie: aplikacja otwiera https://ev.firefly-poland.pl (tę samą stronę co PWA) i dokłada:
- lokalizację w tle (śledzenie trasy przy zablokowanym ekranie / obok innej nawigacji; niebieski pasek stanu iPhone'a),
- mowę natywną iOS (komunikaty w języku aplikacji: PL / EN / UA), słyszalną obok muzyki i nawigacji.

Zmiany w aplikacji (mapa, planer, śledzenie) idą zwykłym deploy\wyslij.ps1 i są w telefonie od razu.
Nową wersję na iPhone'a budujemy tylko przy zmianie skorupki (wtyczki, ikona, uprawnienia).

## Gdzie co jest
- capacitor.config.json – adres strony, dopisek do User-Agenta "EvPlannerIOS/1" (strona po nim poznaje aplikację)
- ios/App/App/Info.plist – teksty zgód na lokalizację, praca w tle (location + audio)
- ios/App/App/AppDelegate.swift – ustawienie dźwięku dla komunikatów głosowych
- ios/App/App/Assets.xcassets – ikona (1024×1024, piorun na turkusowym tle) i ekran startowy
- ios/App/App/SceneDelegate.swift – okno aplikacji + linki z widżetów (evplanner://stacja/ID → strona /?stacja=ID)
- ios/App/EVPlannerWidgets/ – widżety na ekran początkowy i ekran blokady (WidgetKit, iOS 17+):
  „Najtaniej w okolicy” (koszt sesji 10→80 % i oszczędność względem najbliższej ładowarki) oraz
  „Moje stacje” (stacje wybierane w edycji widżetu). Dane z publicznego /api/stations.
- ios/App/scripts/dodaj-widzety.rb – skrypt, którym dopisano cel widżetów do App.xcodeproj (jednorazowy)
- .github/workflows/ios.yml – budowa w chmurze GitHuba (Mac z Xcode 26) i wysyłka do TestFlight
- ci/ExportOptions.plist – ustawienia eksportu (App Store Connect, wysyłka od razu)

## Budowanie (bez Maca)
Repozytorium na GitHubie (prywatne) › Actions › „iPhone: zbuduj i wyślij do TestFlight” › Run workflow.
- upload = false (domyślnie): plik EV-Planner.ipa bez podpisu (do pobrania w Actions). Wgrywanie na własny iPhone
  z Windowsa: Sideloadly + zwykłe Apple ID (bez płatnego konta). Działa 7 dni, potem wgrać ponownie.
  Na iPhonie trzeba włączyć Tryb dewelopera (Ustawienia › Prywatność i ochrona › Tryb dewelopera).
- upload = true: podpis i wysyłka do TestFlight (wymaga płatnego Apple Developer i sekretów).
Sekrety potrzebne do wysyłki są opisane na górze pliku .github/workflows/ios.yml.
Lokalnie na Macu (gdyby kiedyś był): npm ci && npx cap sync ios && npx cap open ios.

Wtyczki: @capacitor-community/background-geolocation (MIT), @capacitor-community/text-to-speech (MIT), Capacitor (MIT).

## Adapter OBD Bluetooth (etap „Połącz auto”, 9.12.2026)
Wtyczka @capacitor-community/bluetooth-le 8.4.0 (MIT, Swift Package w ios/App/CapApp-SPM/Package.swift).
- Info.plist: NSBluetoothAlwaysUsageDescription – tekst zgody na Bluetooth (bez niego iOS zamyka aplikację).
  Bez trybu pracy w tle dla Bluetootha: odczyt tylko przy otwartej aplikacji.
- Strona (js/obd.js na serwerze) wybiera adapter OBD (ELM327 BLE) i wysyła tylko polecenia ODCZYTU procentu baterii.
- NIESPRAWDZONE na prawdziwym iPhonie, adapterze i aucie.
