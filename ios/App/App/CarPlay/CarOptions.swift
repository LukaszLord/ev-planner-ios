// EV Planner – CarPlay: ustawienia planera zmieniane z ekranu auta (jak w Android Auto 1.1.7: PlanOptions.java).
// To te same ustawienia konta co w planerze w telefonie: liczby i omijanie w „planner”, przyczepa i bagażnik przy aktywnym aucie
// (Moje auta). Obiekt trzyma zmiany, których nie ma jeszcze na koncie. Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarOptions {
    /// Pytanie do serwera: adres, metoda, treść → kod HTTP i odpowiedź (CarApi.ask, w testach atrapa).
    typealias Ask = (String, String, [String: Any]?) async -> (code: Int, json: [String: Any]?)

    /// Liczby z zakresami i wartościami domyślnymi jak w planerze (PlannerPage.razor, PlannerDefaults).
    enum Num: CaseIterable {
        case goal, reserve, max, speed
        var key: String { switch self { case .goal: "targetSoc"; case .reserve: "reserveSoc"; case .max: "maxChargeSoc"; case .speed: "highwaySpeedKmh" } }
        /// Klucz tytułu wiersza (CarStrings).
        var title: String { switch self { case .goal: "goal"; case .reserve: "optReserve"; case .max: "optMax"; case .speed: "optSpeed" } }
        private var none: Double { switch self { case .goal: 15; case .reserve: 10; case .max: 100; case .speed: 130 } }
        private var range: ClosedRange<Double> { switch self { case .goal: 5...80; case .reserve: 3...40; case .max: 50...100; case .speed: 90...160 } }

        func of(_ me: [String: Any]) -> Double { CarJson.num(CarPlan.planner(me), key).map { clamp($0.rounded()) } ?? none }
        private func clamp(_ v: Double) -> Double { Swift.max(range.lowerBound, Swift.min(range.upperBound, v)) }
        /// Następna pełna piątka w górę albo w dół, w granicach.
        func step(_ v: Double, up: Bool) -> Double { clamp(CarOptions.five(v, up: up)) }
    }

    static func five(_ v: Double, up: Bool) -> Double { up ? (v / 5).rounded(.down) * 5 + 5 : (v / 5).rounded(.up) * 5 - 5 }

    static func flag(_ me: [String: Any], _ key: String) -> Bool { CarJson.flag(CarPlan.planner(me), key) }

    /// Aktywne auto z listy „Moje auta” (numer na liście), wybierane tak jak na serwerze (Garage.ActiveKey); nil = listy jeszcze nie ma.
    private static func car(_ me: [String: Any]) -> Int? {
        let s = CarPlan.settings(me), cars = s["vehicles"] as? [[String: Any]] ?? []
        guard let id = (s["vehicle"] as? [String: Any]).flatMap({ CarJson.str($0, "id") }) else { return nil }
        let same = cars.indices.filter { CarJson.str(cars[$0], "id") == id }
        return same.first { CarJson.str(cars[$0], "key") == CarJson.str(s, "activeVehicle") } ?? same.first
    }
    private static func load(_ me: [String: Any]) -> [String: Any] {
        guard let i = car(me), let cars = CarPlan.settings(me)["vehicles"] as? [[String: Any]] else { return [:] }
        return cars[i]["load"] as? [String: Any] ?? [:]
    }
    static func roof(_ me: [String: Any]) -> Bool { CarJson.flag(load(me), "roof") }
    /// „cargo”, „caravan” albo nil.
    static func trailer(_ me: [String: Any]) -> String? { CarJson.str(load(me), "trailer") }

    // ---------------- zmiany ----------------

    private var planner: [String: Any] = [:]
    private var load: [String: Any]?
    var isEmpty: Bool { planner.isEmpty && load == nil }

    /// Każda zmiana oddaje konto takie, jakie ma być widać od razu.
    mutating func set(_ me: [String: Any], _ key: String, _ value: Any) -> [String: Any] { planner[key] = value; return over(me) }
    mutating func setLoad(_ me: [String: Any], roof: Bool, trailer: String?) -> [String: Any] {
        load = ["roof": roof, "trailer": trailer.map { $0 as Any } ?? NSNull()]
        return over(me)
    }

    /// Konto z naniesionymi zmianami.
    func over(_ me: [String: Any]) -> [String: Any] {
        var r = me, s = CarPlan.settings(me)
        s["planner"] = CarPlan.planner(me).merging(planner) { $1 }
        r["settings"] = s
        guard let load else { return r }
        var cars = s["vehicles"] as? [[String: Any]] ?? []
        if let i = CarOptions.car(me) { cars[i]["load"] = load } else if let id = (s["vehicle"] as? [String: Any]).flatMap({ CarJson.str($0, "id") }) {
            cars = [["id": id, "key": id, "load": load]] // konto sprzed „Moich aut”: serwer zrobi ten sam wpis przy zapisie
        }
        s["vehicles"] = cars; r["settings"] = s
        return r
    }

    /// Zapis na koncie. Najpierw świeży odczyt, bo serwer podmienia cały „planner”, a telefon mógł go w międzyczasie zmienić.
    /// Wynik = konto po zapisie, nil = nie udało się (zmiany zostają i pójdą przy następnym liczeniu).
    func save(_ ask: Ask) async -> [String: Any]? {
        let a = await ask("/api/me", "GET", nil)
        guard a.code == 200, let me = a.json, !CarJson.flag(me, "guest") else { return nil }
        let next = over(me)
        if !planner.isEmpty {
            guard 200..<300 ~= (await ask("/api/me/settings", "PUT", ["planner": CarPlan.planner(next)])).code else { return nil }
        }
        if let load, let i = CarOptions.car(next), let key = (CarPlan.settings(next)["vehicles"] as? [[String: Any]]).flatMap({ CarJson.str($0[i], "key") }) {
            let part = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
            guard 200..<300 ~= (await ask("/api/me/garage/" + part, "PUT", ["load": load])).code else { return nil }
        }
        return next
    }
}

/// Teksty „Bateria na mecie” i „Więcej opcji”.
extension CarText {
    static let trailers: [String?] = [nil, "cargo", "caravan"]
    func trailerName(_ t: String?) -> String { s(t == "cargo" ? "optCargo" : t == "caravan" ? "optCaravan" : "optNone") }

    /// Omijanie jako jeden wybór: nic, drogi płatne, promy, oba (numer = płatne 1 + promy 2).
    var avoidNames: [String] { [s("optNone"), s("optTolls"), s("optFerries"), s("optTolls") + ", " + s("optFerries")] }
    static func avoid(_ me: [String: Any]) -> Int { (CarOptions.flag(me, "avoidTolls") ? 1 : 0) + (CarOptions.flag(me, "avoidFerries") ? 2 : 0) }

    /// „min. 20 %”, „90 %”, „130 km/h (z przyczepą 80 km/h)”; maxKmh = z ilu najwyżej liczył planer przy przyczepie.
    func number(_ n: CarOptions.Num, _ me: [String: Any]?, maxKmh: Double? = nil) -> String {
        guard let me else { return "…" }
        let v = n.of(me)
        if n == .goal { return s("goalMin", CarText.pct(v)) }
        if n != .speed { return CarText.pct(v) }
        let kmh = s("optKmh", Int(v))
        guard CarOptions.trailer(me) != nil, let maxKmh else { return kmh }
        return kmh + " " + s("optWithTrailer", s("optKmh", Int(maxKmh.rounded())))
    }
    /// „%” albo „km/h” na przyciski − 5 i + 5.
    func unit(_ n: CarOptions.Num) -> String { n == .speed ? String(s("optKmh", 0).dropFirst(2)) : "%" }

    /// Pod „Więcej opcji”: co jest włączone; gdy nic, to co tam jest.
    func optionsLine(_ me: [String: Any]?) -> String {
        guard let me else { return "…" }
        let a = CarText.avoid(me)
        let on = CarText.join(CarOptions.roof(me) ? s("optRoof") : nil, CarOptions.trailer(me) == nil ? nil : s("optTrailer"), a == 0 ? nil : s("optAvoid") + ": " + avoidNames[a])
        return on.isEmpty ? s("optSub") : on
    }
}

/// Czy na koncie zmieniło się coś, od czego zależą ceny albo policzona trasa (jak TripStore.askPrice w Android Auto 1.1.11). Pierwszy odczyt
/// niczego nie zgłasza: jest z czym porównać dopiero następny.
struct CarAccount {
    private var prices: String?, planner: String?

    /// prices = serwer policzy inne ceny (abonamenty, wybrane auto), plan = trasa wyjdzie inaczej (też inne auto, bagażnik, przyczepa, ustawienia planera).
    mutating func read(_ me: [String: Any]) -> (prices: Bool, plan: Bool) {
        let s = CarPlan.settings(me)
        let p = CarAccount.print([s["subscriptions"], s["activeVehicle"], s["vehicle"]])
        let r = CarAccount.print([CarPlan.planner(me), CarOptions.roof(me), CarOptions.trailer(me)])
        let price = prices != nil && prices != p, plan = planner != nil && planner != r
        prices = p; planner = r
        return (price, price || plan)
    }
    /// Ekran auta sam zapisał ustawienia planera: następny odczyt to nowy punkt odniesienia, a nie zmiana z aplikacji.
    mutating func saved() { planner = nil }

    /// Napis do porównania; kolejność pól nie ma znaczenia.
    private static func print(_ a: [Any?]) -> String {
        (try? JSONSerialization.data(withJSONObject: a.map { $0 ?? NSNull() }, options: .sortedKeys)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}
