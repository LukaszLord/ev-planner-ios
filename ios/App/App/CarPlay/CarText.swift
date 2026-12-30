// EV Planner – CarPlay: napisy ekranu auta – język, liczby i gotowe wiersze każdego ekranu.
// Ekrany (CarPlaySceneDelegate) tylko wstawiają te wiersze do szablonów Apple, dlatego całą treść da się sprawdzić bez auta.
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarText {
    let lang: String
    private let loc: Locale

    /// Język ustawiony w aplikacji; nieznany = pierwszy znany z listy języków telefonu, a gdy żadnego – angielski (jak na stronie).
    /// Języka auta nie bierzemy pod uwagę: w Android Auto skończyło się to angielskimi ekranami w polskim aucie.
    init(_ code: String?, phone: [String] = Locale.preferredLanguages) {
        lang = ([code].compactMap { $0 } + phone).map { String($0.lowercased().prefix(2)) }.first(where: CarStrings.languages.contains) ?? "en"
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
    func kw(_ x: CarStation) -> String { "\(Int(x.maxPowerKw.rounded())) kW" }
    /// Napis na pinezkę: cena „2,19”, a bez niej moc „150 kW”.
    func pin(_ x: CarStation, _ p: CarPrice) -> String { p.station(x).map { String(format: "%.2f", locale: loc, $0) } ?? kw(x) }
    /// Mniejszy wiersz pod ceną na pinezce: moc (28.12 Lukasz: „przy cenie razem moc”); nil = na pinezce jest już sama moc.
    func pinSub(_ x: CarStation, _ p: CarPrice) -> String? { p.station(x) == nil ? nil : kw(x) }
    /// Moc ładowarki na postoju. Jazda z telefonu jej nie podaje, wtedy ze stacji pobranej do zajętości; nil = nie wiemy.
    func kw(_ n: CarTrip.Stop, _ live: CarStation?) -> String? {
        let k = n.kw ?? live?.maxPowerKw ?? 0
        return k > 0 ? "\(Int(k.rounded())) kW" : nil
    }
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
        return x.oldHours.map { t + ", " + s("oldHours", $0) } ?? t
    }
    /// Postój: świeża zajętość z serwera, a bez niej z planu (z dopiskiem „wg planu”).
    func occupancy(_ p: CarTrip.Stop, _ live: CarStation?) -> String {
        if let live { return occupancy(live) }
        guard let f = p.free, let a = p.all, a > 0 else { return s("noOcc") }
        return s("free", f, a) + " (" + s("fromPlan") + ")"
    }

    /// Pinezka postoju: numer, a gdy znamy zajętość, także wolne miejsca: „2 · 3/4”.
    func stopPin(_ i: Int, _ live: CarStation?) -> String {
        guard let x = live, x.known > 0 else { return "\(i + 1)" }
        return "\(i + 1) · \(x.free)/\(x.known)"
    }
    /// „CCS: 2 z 4 · CHAdeMO: 0 z 1” – tylko szybkie i ze znanym stanem; jeden typ = sama nazwa, bo liczba jest już obok.
    func plugs(_ x: CarStation) -> String? {
        let dc = x.plugs.filter(\.dc)
        if dc.count == 1 { return dc[0].name }
        let all = dc.filter { $0.known > 0 }.map { s("plugFree", $0.name, $0.free, $0.known) }
        return all.isEmpty ? nil : all.joined(separator: " · ")
    }
    /// „całą dobę” / „otwarte do 22:00” / „zamknięte do pon. 06:00”; nil = rejestr nie podaje godzin.
    func hours(_ h: CarStation.Hours?) -> String? {
        guard let h, !h.stale() else { return nil }
        if h.always { return s("always") }
        guard var t = h.time else { return h.open ? nil : s("closed") }
        if !h.open, let d = h.day {
            var c = Calendar(identifier: .gregorian); c.locale = loc
            t = c.shortWeekdaySymbols[((d % 7) + 7) % 7] + " " + t // serwer: 1 = poniedziałek, tu: 0 = niedziela
        }
        return s(h.open ? "openTo" : "closedTo", t)
    }

    // ---------------- ekrany ----------------

    struct Row: Equatable { let title: String, detail: String }

    /// „Trasa”: następny postój, a gdy ładowań już nie ma – meta. Tytułem ekranu jest nazwa miejsca.
    /// Meta ma własny wiersz, bo na mapie postojów nie wolno jej pokazać (Apple: tylko ładowarki).
    func nextTitle(_ t: CarTrip) -> String { t.ahead.first?.name ?? t.to ?? s("dest") }
    /// Rady w jeździe trasą z auta mają własne wiersze, tuż pod baterią.
    func nextRows(_ t: CarTrip, live: CarStation?, now: Double) -> [Row] {
        let old = t.staleMinutes(now)
        let stale = old == 0 ? nil : s("stale", min(Double(old)))
        let soc = t.soc.map { s("socNow", CarText.pct($0)) + (t.socLive ? " " + s("fromCar") : "") }
        let end = CarText.join(t.left.map(km), t.arrival.map { s("arrival", CarText.clock($0)) })
        guard let n = t.ahead.first else {
            return [Row(title: s("dest"), detail: CarText.join(end, stale)),
                    Row(title: s("socThere"), detail: CarText.join(CarText.pct(t.arrivalSoc), soc, source(t, now)))]
                + advice(t) + [Row(title: s("charging"), detail: s("noMore"))]
        }
        let place = n.here ? s("here") : CarText.join(n.km.map { s("in", km($0)) }, n.min.map(min))
        var rows = [Row(title: s("next"), detail: CarText.join(place, stale)),
                    Row(title: s("socThere"), detail: CarText.join(CarText.pct(n.socIn), soc, source(t, now)))]
            + advice(t) + [
                    Row(title: s("charging"), detail: CarText.join(n.socOut.map { s("toPct", CarText.pct($0)) }, n.chargeMin.map(min), n.cost, n.price, kw(n, live))),
                    Row(title: s("occupancy"), detail: occupancy(n, live))]
        let dest = CarText.join(t.to, end, t.arrivalSoc.map { CarText.pct($0) })
        if !dest.isEmpty { rows.append(Row(title: s("dest"), detail: dest)) }
        return rows
    }

    /// Skąd jest procent baterii; nil = jazda z telefonu albo nie znamy baterii.
    func source(_ t: CarTrip, _ now: Double) -> String? {
        guard t.own, t.soc != nil, let src = t.socSrc else { return nil }
        let age = now - t.socAt
        if src == CarBattery.est || age > CarBattery.maxMs { return s("est") }
        return CarText.join(s("fromLink"), age >= 120_000 ? ago(t.socAt, now) : nil)
    }
    /// „12 min temu”
    func ago(_ at: Double, _ now: Double) -> String { s("ago", min(Swift.max(1, (now - at) / 60_000))) }

    private func advice(_ t: CarTrip) -> [Row] {
        guard t.own else { return [] }
        let slow = t.cap.map { s("cap", $0) } ?? (t.low ? s("low") : nil)
        return [slow, t.heat ? s("heat") : nil].compactMap { $0 }.map { Row(title: $0, detail: "") }
    }

    /// „Dane z auta”: co wiemy o baterii i skąd. why = klucz zdania, dlaczego „Połącz auto” nie daje procentu; nil = jeszcze pytamy.
    func dataRows(_ t: CarTrip?, soc: Double?, readAt: Double, why: String?, now: Double) -> [Row] {
        var r = [Row(title: s("batteryAa"), detail: s("notGiven")),
                 Row(title: s("batteryLink"), detail: soc.map { CarText.join(CarText.pct($0), ago(readAt, now)) } ?? why.map { s($0) } ?? "…")]
        if let t, let now0 = t.soc { r.append(Row(title: s("trip"), detail: CarText.join(s("socNow", CarText.pct(now0)), source(t, now) ?? (t.socLive ? s("fromCar") : nil)))) }
        return r
    }

    /// „Postoje”: tytuł „Postoje · 170 zł” i dwie linijki pod nazwą każdego postoju.
    func stopsTitle(_ t: CarTrip) -> String { CarText.join(s("stops"), t.total) }
    func stopLines(_ p: CarTrip.Stop, _ live: CarStation?) -> (String, String) {
        var charge: String?
        if let a = p.socIn, let b = p.socOut { charge = CarText.pct(a) + " → " + CarText.pct(b) }
        return (CarText.join(p.km.map(km), charge), CarText.join(p.cost, occupancy(p, live), p.chargeMin.map(min))) // czas na końcu: gdyby się nie zmieścił
    }

    /// Karta jednej ładowarki; wiersz „Ładowanie 10 → 80 %” tylko wtedy, gdy znamy koszt. nil = stacji nie udało się pobrać.
    func stationRows(_ x: CarStation?, _ p: CarPrice) -> [Row] {
        guard let x else { return [Row(title: s("noDetails"), detail: "")] }
        var rows = [Row(title: s("price"), detail: CarText.join(p.station(x).map { perKwh($0, p.sym) } ?? s("noPrice"), kw(x)))]
        if let ses = p.pick(x.sessionNet, x.sessionGross, x.country) {
            rows.append(Row(title: s("session"), detail: CarText.join(money0(ses, p.sym), x.sessionMinutes > 0 ? min(Double(x.sessionMinutes)) : nil)))
        }
        let way = CarText.join(x.distanceKm > 0 ? km(x.distanceKm) : nil, x.city, hours(x.hours))
        rows.append(Row(title: s("occupancy"), detail: CarText.join(occupancy(x), plugs(x))))
        if !way.isEmpty { rows.append(Row(title: s("way"), detail: way)) }
        return rows
    }

    /// Listy ładowarek: dwie linijki pod nazwą stacji. Obok mapy mieści się ok. 25 znaków (zdjęcie z 28.12), więc cena i zajętość stoją pierwsze. fromPlace = kilometry liczone od znalezionego miejsca, nie od auta.
    func nearbyLines(_ x: CarStation, _ p: CarPrice, fromPlace: Bool = false) -> (String, String) {
        let d = fromPlace ? s("fromPlace", km(x.distanceKm)) : km(x.distanceKm)
        return (CarText.join(p.station(x).map { perKwh($0, p.sym) } ?? s("noPrice"), d),
                CarText.join(x.shut ? hours(x.hours) : nil, occupancy(x), kw(x)))
    }

    /// Kłopot w tytule pustej listy. Mieszczą się tam ok. 22 znaki (zdjęcie z 30.12), więc krótko; pełne zdanie pokazuje okienko.
    func problemTitle(_ p: String) -> String {
        let none = s("noneShort")
        switch p {
        case "none": return none
        case "noneFilters", "nonePhone": return s("filters") + ": " + none.prefix(1).lowercased() + none.dropFirst()
        default: return s(p).components(separatedBy: ". ")[0]
        }
    }

    /// Tytuł listy: „W pobliżu · 30 km · od 150 kW · wolne”.
    func listTitle(_ k: CarList.Kind, _ f: CarFilters, shownKm: Int) -> String {
        // samo „Najtańsze”: z „Najtańsze stacje” promień już się nie mieścił
        let name: String, cheap = s("orderPrice").prefix(1).uppercased() + s("orderPrice").dropFirst()
        switch k {
        case .mine: return s("mine")
        case .place(let n, _, _): name = n
        case .cheap: name = cheap
        case .near: name = f.order == "price" ? cheap : s(f.order == "power" ? "strongest" : "nearby")
        }
        return CarText.join(name, "\(shownKm) km", f.power > 0 ? s("fromKw", f.power) : nil, f.onlyFree ? s("onlyFreeShort") : nil)
    }

    /// „1 postój”, „2 postoje”, „5 postojów”
    func halts(_ n: Int) -> String {
        let few = ["pl", "uk"].contains(lang) && 2...4 ~= n % 10 && !(12...14 ~= n % 100)
        let one = n == 1 || (lang == "uk" && n % 10 == 1 && n % 100 != 11) || (lang == "fr" && n == 0)
        return s(one ? "haltsOne" : few ? "haltsFew" : "haltsMany", n)
    }

    /// „CCS2 · Orlen · do 2,00 zł/kWh” – inne filtry z aplikacji na ekran Filtry.
    func phoneFilters(_ f: CarFilters.Phone, _ price: CarPrice) -> String {
        let types = [("ccs2", "CCS2"), ("chademo", "CHAdeMO"), ("type2", "Type 2")].filter { f.plugs.contains($0.0) }.map(\.1)
        let t = CarText.join(f.plugs.contains("current=ac") ? "AC" : nil, types.joined(separator: " · "), f.net, f.cable ? s("phCable") : nil, f.always ? "24/7" : nil,
                             f.maxPrice > 0 ? s("phMax", perKwh(f.maxPrice, price.sym)) : nil,
                             f.maxCost > 0 ? "10→80 %: " + s("phMax", money0(f.maxCost, price.sym)) : nil)
        return t.isEmpty ? s("phNone") : t
    }

    /// Pozycje do wyboru w Filtrach.
    func powerName(_ kw: Int) -> String { kw == 0 ? s("anyPower") : s("fromKw", kw) }
    func orderName(_ o: String) -> String { s(["price": "orderPrice", "power": "orderPower"][o] ?? "orderNear") }
}
