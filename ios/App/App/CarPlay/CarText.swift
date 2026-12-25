// EV Planner – CarPlay: napisy ekranu auta – język, liczby i gotowe wiersze każdego ekranu.
// Ekrany (CarPlaySceneDelegate) tylko wstawiają te wiersze do szablonów Apple, dlatego całą treść da się sprawdzić bez auta.
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarText {
    let lang: String
    private let loc: Locale

    /// Język ustawiony w aplikacji (podaje go strona); nil = język telefonu; nieobsługiwany = polski, jak w Android Auto.
    init(_ code: String?) {
        let c = String((code ?? Locale.preferredLanguages.first ?? "pl").lowercased().prefix(2))
        lang = CarStrings.languages.contains(c) ? c : "pl"
        loc = Locale(identifier: lang)
    }

    /// Tekst z CarStrings; brak klucza widać jako sam klucz (wyłapuje to test).
    func s(_ key: String, _ a: CVarArg...) -> String {
        let t = CarStrings.all[key]?[lang] ?? key
        return a.isEmpty ? t : String(format: t, locale: loc, arguments: a)
    }

    // ---------------- liczby ----------------

    static func pct(_ v: Double?) -> String { v.map { "\(Int($0.rounded())) %" } ?? "–" }
    /// 38 min / 1 h 05 min
    func min(_ v: Double) -> String {
        let m = Int(Swift.max(0, v.rounded()))
        return m < 60 ? s("min", m) : s("hmin", m / 60, m % 60)
    }
    /// 0,8 km / 62 km
    func km(_ v: Double) -> String {
        let d = Swift.max(0, v)
        return d < 10 ? String(format: "%.1f km", locale: loc, d) : "\(Int(d.rounded())) km"
    }
    func money0(_ v: Double, _ sym: String) -> String { "\(Int(v.rounded())) \(sym)" }
    func perKwh(_ v: Double, _ sym: String) -> String { String(format: "%.2f", locale: loc, v) + " \(sym)/kWh" }
    /// Sama liczba na pinezkę: „2,19”.
    func pin(_ v: Double?) -> String { v.map { String(format: "%.2f", locale: loc, $0) } ?? "?" }
    /// 15:40 w strefie telefonu
    static func clock(_ ms: Double, zone: TimeZone = .current) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
    /// Łączy znane części kropką; nil i puste pomija.
    static func join(_ p: String?...) -> String { p.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }

    // ---------------- zajętość ----------------

    /// „wolne 3 z 4” / „wszystkie zajęte” / „niedostępna” / „wyłączona od 5 dni” / „brak danych o zajętości”
    func occupancy(_ x: CarStation) -> String {
        if x.missing { return s("missing") }
        if let d = x.offDays { return s("offDays", d) }
        if x.known <= 0 { return s("noOcc") }
        if x.broken >= x.known { return s("broken") }
        if x.free <= 0 { return s("allBusy") }
        let t = s("free", x.free, x.known)
        return x.oldHours.map { t + " (" + s("oldHours", $0) + ")" } ?? t
    }
    /// Postój: świeża zajętość z serwera, a bez niej z planu (z dopiskiem „wg planu”).
    func occupancy(_ p: CarTrip.Stop, _ live: CarStation?) -> String {
        if let live { return occupancy(live) }
        guard let f = p.free, let a = p.all, a > 0 else { return s("noOcc") }
        return s("free", f, a) + " (" + s("fromPlan") + ")"
    }

    // ---------------- ekrany ----------------

    struct Row: Equatable { let title: String, detail: String }

    /// Zakładka „Trasa”: następny postój, a gdy ładowań już nie ma – meta. Tytułem ekranu jest nazwa miejsca.
    func nextTitle(_ t: CarTrip) -> String { t.ahead.first?.name ?? t.to ?? s("dest") }
    func nextRows(_ t: CarTrip, live: CarStation?, now: Double) -> [Row] {
        let old = t.staleMinutes(now)
        let stale = old == 0 ? nil : s("stale", min(Double(old)))
        let soc = t.soc.map { s("socNow", CarText.pct($0)) + (t.socLive ? " " + s("fromCar") : "") }
        guard let n = t.ahead.first else {
            return [Row(title: s("dest"), detail: CarText.join(t.left.map(km), t.arrival.map { s("arrival", CarText.clock($0)) }, stale)),
                    Row(title: s("socThere"), detail: CarText.join(CarText.pct(t.arrivalSoc), soc)),
                    Row(title: s("charging"), detail: s("noMore"))]
        }
        let place = n.here ? s("here") : CarText.join(n.km.map { s("in", km($0)) }, n.min.map(min))
        return [Row(title: s("next"), detail: CarText.join(place, stale)),
                Row(title: s("socThere"), detail: CarText.join(CarText.pct(n.socIn), soc)),
                Row(title: s("charging"), detail: CarText.join(n.socOut.map { s("toPct", CarText.pct($0)) }, n.chargeMin.map(min), n.cost, n.price)),
                Row(title: s("occupancy"), detail: occupancy(n, live))]
    }

    /// Zakładka „Postoje”: nagłówek „Postoje · 170 zł” i wiersze. CarPlay ma jedną linijkę szczegółów, więc zajętość
    /// i km są na początku (koniec bywa ucinany).
    func stopsHeader(_ t: CarTrip) -> String { CarText.join(s("stops"), t.total) }
    func stopLine(_ p: CarTrip.Stop, _ live: CarStation?) -> String {
        var charge: String?
        if let a = p.socIn, let b = p.socOut { charge = CarText.pct(a) + " → " + CarText.pct(b) }
        return CarText.join(p.km.map(km), occupancy(p, live), charge, p.chargeMin.map(min), p.cost)
    }
    func destLine(_ t: CarTrip) -> String {
        CarText.join(t.left.map(km), t.arrival.map { s("arrival", CarText.clock($0)) }, t.arrivalSoc.map { s("socLeft", CarText.pct($0)) })
    }

    /// Karta jednej ładowarki.
    func stationRows(_ x: CarStation?, _ p: CarPrice) -> [Row] {
        guard let x else { return ["price", "session", "occupancy", "power"].map { Row(title: s($0), detail: "–") } }
        let ses = p.pick(x.sessionNet, x.sessionGross, x.country)
        return [Row(title: s("price"), detail: p.station(x).map { perKwh($0, p.sym) } ?? s("noPrice")),
                Row(title: s("session"), detail: ses.map { CarText.join(money0($0, p.sym), x.sessionMinutes > 0 ? min(Double(x.sessionMinutes)) : nil) } ?? "–"),
                Row(title: s("occupancy"), detail: occupancy(x)),
                Row(title: s("power"), detail: CarText.join("\(Int(x.maxPowerKw.rounded())) kW", x.city))]
    }

    /// „W pobliżu” i „Najtańsze”: dwie linijki pod nazwą stacji.
    func nearbyLines(_ x: CarStation, _ p: CarPrice) -> (String, String) {
        (CarText.join(km(x.distanceKm), p.station(x).map { perKwh($0, p.sym) } ?? s("noPrice")),
         CarText.join(occupancy(x), "\(Int(x.maxPowerKw.rounded())) kW"))
    }
}
