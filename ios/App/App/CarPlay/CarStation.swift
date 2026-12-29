// EV Planner – CarPlay: ładowarka z /api/stations (te same pola i zasady co w Android Auto 1.1.1: WidgetData.parse, CarPrice).
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarStation {
    var id = 0
    var name = "", city: String?, country: String?
    var lat = 0.0, lon = 0.0
    var maxPowerKw = 0.0, distanceKm = 0.0
    var priceNet: Double?, priceGross: Double?       // zł/kWh z ładowarki albo najniższa z cennika
    var realNet: Double?, realGross: Double?         // cena „realna” (za kWh w baterii)
    var sessionNet: Double?, sessionGross: Double?   // koszt ładowania 10 → 80 %
    var sessionMinutes = 0
    // zajętość jak w Czuwaniu: na stacji z szybkim DC tylko stanowiska DC (wolny słupek AC nic kierowcy nie da)
    var free = 0, known = 0, broken = 0
    var offDays: Int?        // cała stacja wyłączona od N dni
    var oldHours: Int?       // wolne tylko ze stanem bez zmian od N godzin
    var missing = false      // zniknęła z rejestru i nikt nie potwierdził, że działa
    // karta ładowarki
    var favorite = false     // jest w Moich stacjach
    var hours: Hours?        // nil = rejestr nie podaje godzin
    var plugs: [Plug] = []

    /// Wolne miejsca jednego typu złącza.
    struct Plug { var name = "", dc = false, free = 0, known = 0 }

    /// Godziny otwarcia: time i day (1 = poniedziałek) = kiedy najbliższa zmiana.
    struct Hours {
        var always = false, open = false
        var time: String?, day: Int?
        var changesAt: Date?
        /// Stan z serwera jest prawdą tylko do najbliższej zmiany.
        func stale(_ now: Date = Date()) -> Bool { changesAt.map { $0 <= now } ?? false }
    }
    /// Na pewno zamknięta w tej chwili.
    var shut: Bool { hours.map { !$0.always && !$0.open && !$0.stale() } ?? false }

    static func parse(_ o: [String: Any]) -> CarStation {
        var s = CarStation()
        s.id = CarJson.int(o, "id") ?? 0
        s.name = CarJson.str(o, "name") ?? ""; s.city = CarJson.str(o, "city"); s.country = CarJson.str(o, "country")
        s.lat = CarJson.num(o, "lat") ?? 0; s.lon = CarJson.num(o, "lon") ?? 0
        s.maxPowerKw = CarJson.num(o, "maxPowerKw") ?? 0; s.distanceKm = CarJson.num(o, "distanceKm") ?? 0
        s.priceGross = CarJson.num(o, "chargerPricePerKwhGross"); s.priceNet = CarJson.num(o, "chargerPricePerKwh")
        if s.priceGross == nil { s.priceGross = CarJson.num(o, "minPricePerKwhGross"); s.priceNet = CarJson.num(o, "minPricePerKwh") }
        s.realNet = CarJson.num(o, "myPricePerKwh"); s.realGross = CarJson.num(o, "myPricePerKwhGross")
        if let w = o["watch"] as? [String: Any] {
            s.free = CarJson.int(w, "free") ?? 0; s.known = CarJson.int(w, "known") ?? 0; s.broken = CarJson.int(w, "down") ?? 0
        } else { // starszy serwer: wszystkie stanowiska
            s.free = CarJson.int(o, "availablePoints") ?? 0; s.known = CarJson.int(o, "totalPoints") ?? 0
            s.broken = CarJson.int(o, "outOfOrderPoints") ?? 0
        }
        s.offDays = CarJson.int(o, "offDays"); s.oldHours = CarJson.int(o, "freeOldHours")
        s.missing = CarJson.str(o, "missingSince") != nil && CarJson.str(o, "confirmedAt") == nil
        if let x = o["session80"] as? [String: Any] {
            s.sessionNet = CarJson.num(x, "cost"); s.sessionGross = CarJson.num(x, "costGross")
            s.sessionMinutes = CarJson.int(x, "minutes") ?? 0
        }
        s.favorite = CarJson.flag(o, "favorite")
        if let h = o["hours"] as? [String: Any] {
            s.hours = Hours(always: CarJson.flag(h, "always"), open: CarJson.flag(h, "open"), time: CarJson.str(h, "time"),
                            day: CarJson.int(h, "day"), changesAt: date(CarJson.str(h, "changesAt")))
        }
        for x in o["plugs"] as? [[String: Any]] ?? [] {
            let cur = CarJson.str(x, "current") ?? ""
            s.plugs.append(Plug(name: ["Ccs2": "CCS", "Type2": "Type 2", "Chademo": "CHAdeMO", "Schuko": "Schuko"][CarJson.str(x, "type") ?? ""] ?? cur.uppercased(),
                                dc: cur.lowercased() == "dc", free: CarJson.int(x, "free") ?? 0, known: CarJson.int(x, "known") ?? 0))
        }
        return s
    }

    static func parseList(_ d: Data) -> [CarStation]? {
        ((try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]])?.map(parse)
    }

    /// Data z serwera (ISO 8601 z przesunięciem, ułamki sekund różnej długości); nil = nie do odczytania.
    static func date(_ iso: String?) -> Date? {
        guard let x = iso?.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        return f.date(from: x)
    }

    /// Stan do koloru: zielony = wolne, żółty = zajęte, czerwony = nie działa, szary = nie wiadomo, stary stan albo zamknięta.
    enum State { case free, busy, broken, unknown }
    var state: State {
        if missing || offDays != nil || known <= 0 || oldHours != nil || shut { return .unknown }
        if broken >= known { return .broken }
        return free > 0 ? .free : .busy
    }

    /// Bez stacji wyłączonych i zniknionych z rejestru; onlyFree = wolne na pewno: bez starego stanu i bez zamkniętych.
    static func usable(_ list: [CarStation], max: Int, onlyFree: Bool = false) -> [CarStation] {
        Array(list.filter { $0.offDays == nil && !$0.missing && !$0.name.isEmpty
            && (!onlyFree || ($0.free > 0 && $0.oldHours == nil && !$0.shut)) }.prefix(max))
    }

    /// Stacja z listy po nowym odczycie: zajętość i ceny świeże, nazwa, kilometry i kolejność zostają.
    func refreshed(_ x: CarStation) -> CarStation {
        var s = withPrices(of: x)
        s.free = x.free; s.known = x.known; s.broken = x.broken; s.offDays = x.offDays; s.oldHours = x.oldHours; s.missing = x.missing; s.hours = x.hours
        return s
    }

    /// Ceny, koszt sesji i moc z innego odczytu tej samej stacji (jak w Android Auto 1.1.9: lista i karta mają mówić to samo).
    func withPrices(of x: CarStation) -> CarStation {
        var s = self
        s.priceNet = x.priceNet; s.priceGross = x.priceGross; s.realNet = x.realNet; s.realGross = x.realGross
        s.sessionNet = x.sessionNet; s.sessionGross = x.sessionGross; s.sessionMinutes = x.sessionMinutes; s.maxPowerKw = x.maxPowerKw
        return s
    }
}

/// „Jedna cena wszędzie” także w aucie: ta sama cena co na mapie w telefonie (z ładowarki albo realna, brutto / netto /
/// po odliczeniach, zł albo €). Ustawienia podaje strona (pole price w setTrip). Kopia wzoru: pickPln w live.js, CarPrice.java.
/// Bez ustawień (jazdy jeszcze nie było): brutto w złotych.
struct CarPrice: Equatable {
    var gross = true, real = false
    var sym = "zł", rate = 1.0
    var tax = false, vatPayer = false
    var incomeRate = 0.0, vatShare = 0.5, costShare = 0.75
    var taxCountry: String?, taxMode = "mixed"
    var netCostIn: Set<String> = []

    /// json = cały zapis jazdy; nil = strona nie podała sposobu liczenia (zostaje poprzedni).
    static func parse(_ json: String?) -> CarPrice? {
        guard let o = CarJson.object(json)?["price"] as? [String: Any] else { return nil }
        var p = CarPrice()
        p.gross = o["gross"] is NSNumber ? CarJson.flag(o, "gross") : true
        p.real = CarJson.str(o, "kind") == "real"
        if let c = o["cur"] as? [String: Any], let r = CarJson.num(c, "rate"), r > 0 { p.rate = r; p.sym = CarJson.str(c, "sym") ?? "zł" }
        if let t = o["tax"] as? [String: Any] {
            p.tax = true
            p.vatPayer = CarJson.flag(t, "vatPayer")
            p.incomeRate = min(max(CarJson.num(t, "rate") ?? 0, 0), 50)
            let full = CarJson.str(t, "mode") == "business"
            p.taxMode = full ? "business" : "mixed"
            p.vatShare = CarJson.num(t, "vatShare") ?? (full ? 1 : 0.5)
            p.costShare = CarJson.num(t, "costShare") ?? (full ? 1 : 0.75)
            p.taxCountry = CarJson.str(t, "country")
            p.netCostIn = Set((t["netCostIn"] as? [String] ?? []).map { $0.uppercased() })
        }
        return p
    }

    /// Ustawienia cen prosto z konta (GET /api/me), tak jak liczy je UserContext.Price na stronie i CarPrice.account w Android Auto 1.1.9:
    /// auto pokazuje „po odliczeniach”, netto albo € od pierwszego połączenia. Realna cena i odliczenia tylko wtedy, gdy konto może
    /// z nich korzystać. rates = GET /api/rates (potrzebne tylko dla euro). Wynik ma pola jak price ze strony;
    /// nil = nie wiemy (gość, błąd, brak kursu), zostaje to, co było.
    static func account(_ me: [String: Any]?, _ rates: [String: Any]?) -> [String: Any]? {
        guard let me, !CarJson.flag(me, "guest"), let s = me["settings"] as? [String: Any] else { return nil }
        func yes(_ o: [String: Any], _ k: String) -> Bool { o[k] is NSNumber ? CarJson.flag(o, k) : true } // brak pola = tak
        let p = s["prices"] as? [String: Any] ?? [:], t = s["tax"] as? [String: Any] ?? [:]
        let all = !yes(me, "loginEnabled") || CarJson.str(me, "guestLevel") == "full" || (me["access"] as? [String: Any]).map { CarJson.flag($0, "active") } == true
        func can(_ f: String) -> Bool { all || ((me["features"] as? [String: Any])?[f] as? [String: Any]).map { CarJson.flag($0, "allowed") } == true }
        var o: [String: Any] = ["gross": yes(s, "gross"), "kind": can("real-price") && CarJson.str(p, "kind") == "real" ? "real" : "charger"]
        let mode = CarJson.str(t, "mode") ?? ""
        if can("tax"), CarJson.flag(p, "afterTax"), ["mixed", "business"].contains(mode) {
            var cc = (CarJson.str(t, "country") ?? "PL").uppercased()
            let abroad = ["DE", "NL"].contains(cc), full = mode == "business" || abroad // zasady krajów: TaxCountries.cs
            if !abroad { cc = "PL" } // nieznany kraj = Polska, jak na stronie
            o["tax"] = ["mode": mode, "vatPayer": yes(t, "vatPayer"), "rate": CarJson.num(t, "incomeTaxPercent") ?? 0, "vatShare": full ? 1 : 0.5,
                        "costShare": full ? 1 : 0.75, "country": cc, "netCostIn": abroad ? [] : eu] as [String: Any]
        }
        if CarJson.str(p, "currency")?.uppercased() == "EUR" {
            guard let r = rates?["rates"] as? [String: Any], let eur = CarJson.num(r, "EUR"), eur > 0 else { return nil } // bez kursu nie zgadujemy
            o["cur"] = ["code": "EUR", "sym": "€", "rate": eur] as [String: Any]
        }
        return o
    }
    /// Kraje UE bez Polski: przy rozliczeniu w Polsce VAT z tych krajów nie jest kosztem (TaxCountries.NetCostCountries).
    private static let eu = "AT BE BG CY CZ DE DK EE ES FI FR GR HR HU IE IT LT LU LV MT NL PT RO SE SI SK".components(separatedBy: " ")

    /// Ten sam sposób liczenia dla serwera (PriceBasis.ToQuery na stronie): „Najtańsze” układa się według ceny, którą widać.
    var query: String {
        var q = real ? "&priceKind=real" : ""
        if tax {
            q += "&tax=" + taxMode + (vatPayer ? "" : "&taxVat=false") + (incomeRate > 0 ? "&taxPit=\(incomeRate)" : "")
            if let c = taxCountry, c != "PL" { q += "&taxCountry=" + c }
        } else if !gross { q += "&gross=false" }
        return rate == 1 ? q : q + "&rate=\(rate)"
    }

    /// Kwota do pokazania z pary netto / brutto w zł; country = kraj stacji. nil = nie znamy ceny.
    func pick(_ net: Double?, _ g: Double?, _ country: String?) -> Double? {
        guard let pln = pickPln(net, g, country?.uppercased()) else { return nil }
        return CarPrice.round2(pln / rate)
    }

    private func pickPln(_ net: Double?, _ g: Double?, _ cc: String?) -> Double? {
        guard tax else { return gross ? g : net }
        guard let net, let g else { return nil }
        if let cc, let home = taxCountry, cc != home { // VAT zapłacony za granicą nie wraca
            let base = vatPayer && netCostIn.contains(cc) ? min(net, g) : g
            return CarPrice.round2(g - base * costShare * incomeRate / 100)
        }
        let vatBack = vatPayer ? max(0, g - net) * vatShare : 0
        return CarPrice.round2(g - vatBack - (g - vatBack) * costShare * incomeRate / 100)
    }

    /// Cena za kWh stacji wg ustawień z telefonu (brak realnej = z ładowarki, jak na mapie).
    func station(_ s: CarStation) -> Double? {
        if real, let r = pick(s.realNet, s.realGross, s.country) { return r }
        return pick(s.priceNet, s.priceGross, s.country)
    }

    static func round2(_ v: Double) -> Double { (v * 100 + 1e-6).rounded() / 100 }
}
