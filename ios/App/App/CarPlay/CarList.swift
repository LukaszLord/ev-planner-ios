// EV Planner – CarPlay: zasady list ładowarek i filtrów (te same co w Android Auto 1.1.1: Filters.java, NearbyScreen.java).
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

/// Filtry ustawiane w aucie.
struct CarFilters: Equatable {
    static let radii = [10, 20, 30, 50, 100]
    static let powers = [0, 50, 100, 150, 250] // 0 = każda szybka (DC)
    static let orders = ["distance", "price", "power"]

    var radius = 30, power = 0, order = "distance", onlyFree = false

    /// Zapis w telefonie; każda zmiana filtra zmienia ten napis, po nim lista poznaje, że ma się ułożyć od nowa.
    var key: String { "\(radius)|\(power)|\(order)|\(onlyFree)" }

    /// Odczyt zapisu; brak albo nieznana wartość = domyślna.
    init(_ key: String? = nil) {
        let p = (key ?? "").components(separatedBy: "|")
        guard p.count == 4 else { return }
        if let r = Int(p[0]), CarFilters.radii.contains(r) { radius = r }
        if let k = Int(p[1]), CarFilters.powers.contains(k) { power = k }
        if CarFilters.orders.contains(p[2]) { order = p[2] }
        onlyFree = p[3] == "true"
    }
}

enum CarList {
    /// W pobliżu, Najtańsze, Moje stacje, okolica miejsca z „Szukaj miejsca”.
    enum Kind: Equatable {
        case near, cheap, mine
        case place(String, Double, Double)
        /// Czy lista jedzie za autem (Moje stacje i okolica znalezionego miejsca stoją).
        var follows: Bool { self == .near || self == .cheap }
    }

    /// Tyle pinezek mieści szablon Apple.
    static let maxPins = 12
    /// Gdy w wybranym promieniu nic nie ma, szukamy do tylu km i piszemy to w tytule.
    static let farKm = 100
    /// Tyle stacji bierzemy z serwera, żeby po odrzuceniu nieczynnych i zajętych było z czego wybrać.
    static let take = 60

    /// Po ilu km jazdy lista układa się od nowa.
    static func swapKm(_ shownKm: Int) -> Double { max(5, Double(shownKm) / 4) }

    /// Napis zamiast listy (klucz CarStrings); nil = lista jest. code = kod HTTP, 0 = brak sieci, nil = nie znamy pozycji.
    static func problem(_ k: Kind, code: Int?, empty: Bool, allowed: Bool, _ f: CarFilters) -> String? {
        guard let code else { return allowed ? "noPosition" : "noPermission" }
        if k == .mine && code == 401 { return "login" }
        if code != 200 { return "noNet" }
        if !empty { return nil }
        if k == .mine { return "mineEmpty" }
        return f.power > 0 || f.onlyFree ? "noneFilters" : "none"
    }

    /// Odległość w linii prostej (km), jak na serwerze.
    static func km(_ la1: Double, _ lo1: Double, _ la2: Double, _ lo2: Double) -> Double {
        let r = Double.pi / 180
        let h = pow(sin((la2 - la1) * r / 2), 2) + cos(la1 * r) * cos(la2 * r) * pow(sin((lo2 - lo1) * r / 2), 2)
        return 2 * 6371 * asin(min(1, h.squareRoot()))
    }
}

/// Miejsce z wyszukiwarki adresów.
struct CarSpot {
    let name: String, detail: String?, lat: Double, lon: Double

    static func parseList(_ d: Data) -> [CarSpot]? {
        ((try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]]).map(parse)
    }
    static func parse(_ a: [[String: Any]]) -> [CarSpot] {
        a.compactMap {
            guard let n = CarJson.str($0, "name"), let la = CarJson.num($0, "lat"), let lo = CarJson.num($0, "lon") else { return nil }
            return CarSpot(name: n, detail: CarJson.str($0, "detail"), lat: la, lon: lo)
        }
    }
}
