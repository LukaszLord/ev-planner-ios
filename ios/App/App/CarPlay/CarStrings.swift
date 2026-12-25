// EV Planner – CarPlay: teksty ekranu auta w 6 językach aplikacji.
// Przeniesione z Android Auto (android/…/res/values*/strings_auto.xml), żeby oba auta mówiły tak samo; zmiany robić w obu miejscach.
// Różnice: „Brak zgody na lokalizację” bez polecenia „potwierdź na telefonie” (Apple zabrania kazać sięgać po telefon)
// oraz tekst tylko dla CarPlay: searching.
// %1$@ = napis, %1$ld = liczba (wstawia je CarText.s).

enum CarStrings {
    /// Języki, w których są teksty.
    static let languages = ["pl", "en", "uk", "de", "fr", "nl"]

    /// klucz → język → tekst
    static let all: [String: [String: String]] = [
        "trip": ["pl": "Trasa", "en": "Route", "uk": "Маршрут", "de": "Route", "fr": "Trajet", "nl": "Route"],
        "nearby": ["pl": "W pobliżu", "en": "Nearby", "uk": "Поруч", "de": "In der Nähe", "fr": "À proximité", "nl": "In de buurt"],
        "cheapest": ["pl": "Najtańsze", "en": "Cheapest", "uk": "Найдешевші", "de": "Günstigste", "fr": "Moins chères", "nl": "Goedkoopste"],
        "stops": ["pl": "Postoje", "en": "Stops", "uk": "Зупинки", "de": "Stopps", "fr": "Arrêts", "nl": "Stops"],
        "drive": ["pl": "Jedź", "en": "Go", "uk": "Їхати", "de": "Los", "fr": "Y aller", "nl": "Rijden"],
        "next": ["pl": "Następny postój", "en": "Next stop", "uk": "Наступна зупинка", "de": "Nächster Stopp", "fr": "Prochain arrêt", "nl": "Volgende stop"],
        "socThere": ["pl": "Bateria na miejscu", "en": "Battery on arrival", "uk": "Батарея на місці", "de": "Akku bei Ankunft", "fr": "Batterie à l’arrivée", "nl": "Accu bij aankomst"],
        "charging": ["pl": "Ładowanie", "en": "Charging", "uk": "Заряджання", "de": "Laden", "fr": "Recharge", "nl": "Laden"],
        "occupancy": ["pl": "Wolne miejsca", "en": "Free chargers", "uk": "Вільні місця", "de": "Freie Plätze", "fr": "Places libres", "nl": "Vrije plekken"],
        "price": ["pl": "Cena", "en": "Price", "uk": "Ціна", "de": "Preis", "fr": "Prix", "nl": "Prijs"],
        "session": ["pl": "Ładowanie 10 → 80 %", "en": "Charging 10 → 80 %", "uk": "Заряджання 10 → 80 %", "de": "Laden 10 → 80 %", "fr": "Recharge 10 → 80 %", "nl": "Laden 10 → 80 %"],
        "power": ["pl": "Moc", "en": "Power", "uk": "Потужність", "de": "Leistung", "fr": "Puissance", "nl": "Vermogen"],
        "dest": ["pl": "Meta", "en": "Destination", "uk": "Фініш", "de": "Ziel", "fr": "Destination", "nl": "Bestemming"],
        "destLabel": ["pl": "M", "en": "D", "uk": "Ф", "de": "Z", "fr": "D", "nl": "B"],
        "in": ["pl": "za %1$@", "en": "in %1$@", "uk": "через %1$@", "de": "in %1$@", "fr": "dans %1$@", "nl": "over %1$@"],
        "here": ["pl": "jesteś na miejscu", "en": "you are here", "uk": "ви на місці", "de": "du bist da", "fr": "vous êtes arrivé", "nl": "je bent er"],
        "socNow": ["pl": "teraz %1$@", "en": "now %1$@", "uk": "зараз %1$@", "de": "jetzt %1$@", "fr": "actuellement %1$@", "nl": "nu %1$@"],
        "fromCar": ["pl": "(z auta)", "en": "(from car)", "uk": "(з авто)", "de": "(vom Auto)", "fr": "(de la voiture)", "nl": "(van de auto)"],
        "toPct": ["pl": "do %1$@", "en": "to %1$@", "uk": "до %1$@", "de": "bis %1$@", "fr": "jusqu’à %1$@", "nl": "tot %1$@"],
        "noMore": ["pl": "Bez ładowania do mety", "en": "No more charging before destination", "uk": "Без заряджання до фінішу", "de": "Kein Laden mehr bis zum Ziel", "fr": "Plus de recharge avant l’arrivée", "nl": "Niet meer laden tot de bestemming"],
        "arrival": ["pl": "przyjazd %1$@", "en": "arrival %1$@", "uk": "прибуття %1$@", "de": "Ankunft %1$@", "fr": "arrivée %1$@", "nl": "aankomst %1$@"],
        "socLeft": ["pl": "na miejscu zostanie %1$@", "en": "%1$@ left on arrival", "uk": "на місці залишиться %1$@", "de": "%1$@ bei Ankunft", "fr": "%1$@ à l’arrivée", "nl": "%1$@ over bij aankomst"],
        "stale": ["pl": "dane sprzed %1$@", "en": "data from %1$@ ago", "uk": "дані %1$@ тому", "de": "Daten von vor %1$@", "fr": "données d’il y a %1$@", "nl": "gegevens van %1$@ geleden"],
        "free": ["pl": "wolne %1$ld z %2$ld", "en": "%1$ld of %2$ld free", "uk": "вільно %1$ld з %2$ld", "de": "%1$ld von %2$ld frei", "fr": "%1$ld sur %2$ld libres", "nl": "%1$ld van %2$ld vrij"],
        "allBusy": ["pl": "wszystkie zajęte", "en": "all busy", "uk": "усі зайняті", "de": "alle belegt", "fr": "toutes occupées", "nl": "alle bezet"],
        "noOcc": ["pl": "brak danych o zajętości", "en": "no occupancy data", "uk": "немає даних про зайнятість", "de": "keine Belegungsdaten", "fr": "occupation inconnue", "nl": "geen bezettingsgegevens"],
        "broken": ["pl": "niedostępna", "en": "out of service", "uk": "недоступна", "de": "außer Betrieb", "fr": "hors service", "nl": "buiten gebruik"],
        "offDays": ["pl": "wyłączona od %1$ld dni", "en": "off for %1$ld days", "uk": "вимкнена %1$ld дн.", "de": "seit %1$ld Tagen außer Betrieb", "fr": "hors service depuis %1$ld jours", "nl": "al %1$ld dagen buiten gebruik"],
        "oldHours": ["pl": "stan sprzed %1$ld h", "en": "status from %1$ld h ago", "uk": "стан %1$ld год тому", "de": "Stand vor %1$ld h", "fr": "état d’il y a %1$ld h", "nl": "status van %1$ld uur geleden"],
        "missing": ["pl": "zniknęła z rejestru", "en": "gone from the registry", "uk": "зникла з реєстру", "de": "aus dem Register verschwunden", "fr": "disparue du registre", "nl": "verdwenen uit het register"],
        "fromPlan": ["pl": "wg planu", "en": "from the plan", "uk": "за планом", "de": "laut Plan", "fr": "selon le plan", "nl": "volgens plan"],
        "noPrice": ["pl": "brak ceny", "en": "no price", "uk": "немає ціни", "de": "kein Preis", "fr": "prix inconnu", "nl": "geen prijs"],
        "none": ["pl": "Brak szybkich ładowarek w promieniu 100 km", "en": "No fast chargers within 100 km", "uk": "Немає швидких зарядок у радіусі 100 км", "de": "Keine Schnelllader im Umkreis von 100 km", "fr": "Aucune borne rapide dans un rayon de 100 km", "nl": "Geen snelladers binnen 100 km"],
        "noNet": ["pl": "Brak połączenia z internetem", "en": "No internet connection", "uk": "Немає з’єднання з інтернетом", "de": "Keine Internetverbindung", "fr": "Pas de connexion internet", "nl": "Geen internetverbinding"],
        "noPosition": ["pl": "Nie znam pozycji auta. Spróbuj za chwilę.", "en": "Car position unknown. Try again in a moment.", "uk": "Позиція авто невідома. Спробуйте за мить.", "de": "Position unbekannt. Versuche es gleich noch einmal.", "fr": "Position inconnue. Réessayez dans un instant.", "nl": "Positie onbekend. Probeer het zo opnieuw."],
        "noPermission": ["pl": "Brak zgody na lokalizację", "en": "No location permission", "uk": "Немає дозволу на геолокацію", "de": "Keine Standortfreigabe", "fr": "Localisation non autorisée", "nl": "Geen toestemming voor locatie"],
        "noNav": ["pl": "Nie udało się otworzyć nawigacji", "en": "Could not open navigation", "uk": "Не вдалося відкрити навігацію", "de": "Navigation konnte nicht geöffnet werden", "fr": "Impossible d’ouvrir la navigation", "nl": "Navigatie openen is niet gelukt"],
        "min": ["pl": "%1$ld min", "en": "%1$ld min", "uk": "%1$ld хв", "de": "%1$ld min", "fr": "%1$ld min", "nl": "%1$ld min"],
        "hmin": ["pl": "%1$ld h %2$02ld min", "en": "%1$ld h %2$02ld min", "uk": "%1$ld год %2$02ld хв", "de": "%1$ld h %2$02ld min", "fr": "%1$ld h %2$02ld min", "nl": "%1$ld u %2$02ld min"],
        "searching": ["pl": "Szukam ładowarek…", "en": "Looking for chargers…", "uk": "Шукаю зарядки…", "de": "Suche Ladestationen…", "fr": "Recherche de bornes…", "nl": "Laders zoeken…"],
    ]
}
