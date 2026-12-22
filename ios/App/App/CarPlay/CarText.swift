// STAN 22.12.2026: szkielet ODŁOŻONY, niekompilowany i niepodpięty do projektu Xcode (co dalej: ev-planner/carplay/STAN-odlozone-2026-12-22.md).
// EV Planner – CarPlay: wszystkie teksty ekranu auta w językach aplikacji (PL, EN, UK, DE, FR, NL)
// i składanie linijek („za 62 km · 21 % → 70 % · 19 min · 99 zł”).
// Zasada Apple: na ekranie auta nie wolno kazać kierowcy sięgać po telefon – żaden tekst tutaj tego nie robi.
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarText {
    let lang: String

    /// Język z trasy (ustawiony w aplikacji); gdy go nie ma – język telefonu; nieobsługiwany – angielski.
    init(_ code: String?) {
        let c = String((code ?? Locale.preferredLanguages.first ?? "pl").lowercased().prefix(2))
        lang = CarText.known.contains(c) ? c : "en"
    }
    static let known = ["pl", "en", "uk", "de", "fr", "nl"]

    /// Wybór tekstu w kolejności jak w `known`.
    private func t(_ pl: String, _ en: String, _ uk: String, _ de: String, _ fr: String, _ nl: String) -> String {
        switch lang {
        case "pl": return pl
        case "uk": return uk
        case "de": return de
        case "fr": return fr
        case "nl": return nl
        default: return en
        }
    }

    // --- zakładki i nagłówki ---
    var tabStop: String { t("Postój", "Next stop", "Зупинка", "Stopp", "Arrêt", "Stop") }
    var tabTrip: String { t("Trasa", "Route", "Маршрут", "Route", "Trajet", "Route") }
    var tabNearby: String { t("Ładowarki", "Chargers", "Зарядки", "Ladesäulen", "Bornes", "Laadpalen") }
    var nextStop: String { t("Następny postój", "Next stop", "Наступна зупинка", "Nächster Stopp", "Prochain arrêt", "Volgende stop") }
    var destination: String { t("Cel", "Destination", "Ціль", "Ziel", "Destination", "Bestemming") }
    // --- pola karty postoju ---
    var distance: String { t("Odległość", "Distance", "Відстань", "Entfernung", "Distance", "Afstand") }
    var arriveWith: String { t("Dojedziesz z", "Arrive with", "Доїдете з", "Ankunft mit", "Arrivée avec", "Aankomst met") }
    var chargeTo: String { t("Ładuj do", "Charge to", "Зарядити до", "Laden bis", "Charger jusqu'à", "Laden tot") }
    var cost: String { t("Koszt", "Cost", "Вартість", "Kosten", "Coût", "Kosten") }
    var freeNow: String { t("Wolne teraz", "Free now", "Вільно зараз", "Jetzt frei", "Libres", "Nu vrij") }
    var arrival: String { t("przyjazd", "arrival", "прибуття", "Ankunft", "arrivée", "aankomst") }
    var left: String { t("zostanie", "left", "залишиться", "Rest", "reste", "over") }
    // --- przyciski ---
    var go: String { t("Jedź", "Go", "Їхати", "Los", "Y aller", "Rijden") }
    // --- stany ---
    var noTrip: String { t("Brak trasy w toku", "No route in progress", "Немає активного маршруту", "Keine aktive Route", "Aucun trajet en cours", "Geen actieve route") }
    var noTripHint: String {
        t("Ładowarki w pobliżu są w zakładce Ładowarki", "Nearby chargers are in the Chargers tab", "Зарядки поруч – у вкладці Зарядки",
          "Ladesäulen in der Nähe: Reiter Ladesäulen", "Bornes proches : onglet Bornes", "Laadpalen in de buurt: tab Laadpalen")
    }
    var noMoreStops: String { t("Bez ładowania do celu", "No charging before arrival", "Без зарядки до цілі", "Kein Laden bis zum Ziel", "Sans recharge jusqu'à l'arrivée", "Niet laden tot bestemming") }
    var allBusy: String { t("wszystkie zajęte", "all in use", "усі зайняті", "alle belegt", "toutes occupées", "alles bezet") }
    var down: String { t("nie działa", "out of service", "не працює", "außer Betrieb", "hors service", "buiten gebruik") }

    /// „3 z 4”
    func outOf(_ free: Int, _ all: Int) -> String {
        "\(free) " + t("z", "of", "з", "von", "sur", "van") + " \(all)"
    }
    /// „wolne 3 z 4” / „wszystkie zajęte”
    func freeLine(_ free: Int, _ all: Int) -> String {
        free == 0 ? allBusy : t("wolne", "free", "вільно", "frei", "libres", "vrij") + " " + outOf(free, all)
    }
    /// „za 62 km”
    func inKm(_ km: Double) -> String {
        t("za", "in", "через", "in", "dans", "over") + " " + CarText.km(km, lang)
    }
    /// „stan sprzed 5 min”
    func stale(_ min: Int) -> String {
        t("stan sprzed \(min) min", "as of \(min) min ago", "дані \(min) хв тому", "Stand vor \(min) min", "il y a \(min) min", "\(min) min geleden")
    }

    // --- formatowanie liczb ---
    /// Przecinek dziesiętny wszędzie poza angielskim.
    static func dec(_ v: Double, _ places: Int, _ lang: String) -> String {
        let s = String(format: "%.\(places)f", v)
        return lang == "en" ? s : s.replacingOccurrences(of: ".", with: ",")
    }
    static func km(_ v: Double, _ lang: String) -> String { v < 10 ? dec(v, 1, lang) + " km" : "\(Int(v.rounded())) km" }
    static func pct(_ v: Double) -> String { "\(Int(v.rounded())) %" }

    // --- gotowe linijki (pomijają to, czego nie wiemy) ---
    /// Wiersz listy postojów: „za 62 km · 21 % → 70 % · 19 min · 99 zł · wolne 3 z 4”.
    func stopLine(_ s: CarStop) -> String {
        var p: [String] = []
        if s.status == "down" { p.append(down) }            // awaria na początku, żeby nie została ucięta
        if let k = s.km { p.append(inKm(k)) }
        if let a = s.socIn, let b = s.socOut { p.append(CarText.pct(a) + " → " + CarText.pct(b)) }
        if let m = s.chargeMin { p.append("\(m) min") }
        if let c = s.cost { p.append(c) }
        if s.status != "down", let f = s.free, let a = s.all, a > 0 { p.append(freeLine(f, a)) }
        return p.joined(separator: " · ")
    }

    /// Nagłówek listy: „Kraków → Gdańsk · przyjazd 15:40 · 170 zł · stan sprzed 5 min”.
    func tripHeader(_ t: CarTrip, now: Date = Date()) -> String {
        var p = [[t.from, t.to].compactMap { $0 }.joined(separator: " → ")].filter { !$0.isEmpty }
        if let a = t.arrival { p.append(arrival + " " + a) }
        if let c = t.total { p.append(c) }
        if t.isStale(now: now), let m = t.ageMinutes(now: now) { p.append(stale(m)) }
        return p.joined(separator: " · ")
    }

    /// Wiersz celu: „przyjazd 15:40 · zostanie 14 %”.
    func destinationLine(_ t: CarTrip) -> String {
        var p: [String] = []
        if let a = t.arrival { p.append(arrival + " " + a) }
        if let s = t.arrivalSoc { p.append(left + " " + CarText.pct(s)) }
        return p.joined(separator: " · ")
    }

    /// Pola karty postoju (tytuł, wartość) – tylko znane.
    func stopFields(_ s: CarStop) -> [(String, String)] {
        var f: [(String, String)] = []
        if let k = s.km {
            f.append((distance, CarText.km(k, lang) + (s.min.map { " · \($0) min" } ?? "")))
        }
        if let a = s.socIn { f.append((arriveWith, CarText.pct(a))) }
        if let b = s.socOut { f.append((chargeTo, CarText.pct(b) + (s.chargeMin.map { " · \($0) min" } ?? ""))) }
        let money = [s.cost, s.price].compactMap { $0 }.joined(separator: " · ")
        if !money.isEmpty { f.append((cost, money)) }
        if s.status == "down" { f.append((freeNow, down)) }
        else if let fr = s.free, let a = s.all, a > 0 { f.append((freeNow, fr == 0 ? allBusy : outOf(fr, a))) }
        return f
    }
}
