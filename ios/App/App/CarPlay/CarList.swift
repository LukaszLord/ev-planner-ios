// EV Planner – CarPlay: zasady list ładowarek i filtrów (te same co w Android Auto 1.1.16: Filters.java, NearbyScreen.java).
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

/// Filtry „W pobliżu”: ustawiane w aucie, a od 1.1.10 także przychodzące z mapy w aplikacji (jak Filters.java w Android Auto).
/// Wygrywa ostatnia zmiana: z aplikacji przechodzą tylko te pola, które zmieniły się tam od poprzedniego razu, więc moc ustawiona w aucie
/// zostaje, dopóki kierowca nie ruszy mocy w aplikacji. Promień jest tylko w aucie. Filtry z auta nie wracają do aplikacji.
struct CarFilters: Equatable {
    static let radii = [10, 20, 30, 50, 100]
    static let powers = [0, 50, 100, 150, 250] // 0 = każda szybka (DC)
    static let orders = ["distance", "price", "power"]
    /// Zwykłe pytanie auta: szybkie ładowanie.
    static let dc = "&current=dc"

    var radius = 30, power = 0, order = "distance", onlyFree = false
    /// Pozostałe filtry z aplikacji (złącza, sieć, maks. cena…) można w aucie wyłączyć jednym przełącznikiem.
    var phoneOn = true
    private(set) var phone = Phone()

    /// Zapis w telefonie (bez filtrów z aplikacji, te trzyma osobno CarTripStore).
    var saved: String { "\(radius)|\(power)|\(order)|\(onlyFree)|\(phoneOn)" }
    /// Zmiana czegokolwiek zmienia napis; po nim lista poznaje, że ma się ułożyć od nowa.
    var key: String { "\(radius)|\(power)|\(order)|\(onlyFree)|" + plugs + rest }

    /// Odczyt zapisu; brak albo nieznana wartość = domyślna. phone = ostatni filtr z konta.
    init(_ saved: String? = nil, phone filter: [String: Any]? = nil) {
        if let filter { phone = Phone(filter) }
        let p = (saved ?? "").components(separatedBy: "|")
        guard p.count == 4 || p.count == 5 else { return } // cztery pola: zapis sprzed przełącznika
        if let r = Int(p[0]), CarFilters.radii.contains(r) { radius = r }
        if let k = Int(p[1]), 0...1000 ~= k { power = k } // z aplikacji może przyjść moc spoza listy auta, np. 200 kW
        if CarFilters.orders.contains(p[2]) { order = p[2] }
        onlyFree = p[3] == "true"
        phoneOn = p.count == 4 || p[4] == "true"
    }

    /// Moce do wyboru w aucie razem z tą, która przyszła z aplikacji.
    var powerChoices: [Int] { Set(CarFilters.powers + [power]).sorted() }

    /// Które złącza; cena stacji jest z tych samych złączy, dlatego ta część idzie do każdego pytania o stacje.
    var plugs: String { phoneOn ? phone.plugs : CarFilters.dc }
    /// Które stacje: sieć, całą dobę, maks. cena i maks. koszt (w walucie i sposobie liczenia z aplikacji, jak na jej mapie).
    var rest: String { phoneOn ? phone.rest : "" }
    /// Czy lista jest zawężona filtrami z aplikacji (poza mocą, wolnymi i kolejnością).
    var narrowed: Bool { plugs != CarFilters.dc || !rest.isEmpty }

    /// Filtr odczytany z konta; true = w aucie coś się przez to zmieniło.
    mutating func account(_ filter: [String: Any]) -> Bool {
        let now = Phone(filter), was = phone, before = key
        guard now != was else { return false }
        phone = now
        if now.minKw != was.minKw { power = now.minKw }
        if now.onlyFree != was.onlyFree { onlyFree = now.onlyFree }
        if now.order != was.order { order = now.order }
        if now.plugs != was.plugs || now.rest != was.rest { phoneOn = true } // ruszone w aplikacji: znowu działają
        return key != before
    }

    /// Filtr, którego aplikacja naprawdę używa na mapie. W trybie Smart mapa nie ma filtrów i pokazuje szybkie ładowarki od 50 kW
    /// (SmartPick.MapFilter na stronie), a zapisane filtry trybu Pełnego czekają nietknięte; auto widzi to samo. nil = konto nic nie mówi.
    static func shown(_ me: [String: Any]) -> [String: Any]? {
        guard let s = me["settings"] as? [String: Any] else { return nil }
        let smart = CarJson.str(s, "appMode").map { $0 == "smart" } ?? CarJson.flag(me, "smartDefault")
        return smart ? ["minKw": 50, "current": "dc"] : s["filter"] as? [String: Any]
    }

    /// Filtr mapy z aplikacji (StationFilter na koncie), już przełożony na pytanie do serwera.
    struct Phone: Equatable {
        var minKw = 0, onlyFree = false, order = "distance", plugs = CarFilters.dc, rest = ""
        var cable = false, always = false, net = "", maxPrice = 0.0, maxCost = 0.0
        /// Czy w aplikacji jest ustawione coś ponad moc, wolne i kolejność.
        var any: Bool { plugs != CarFilters.dc || !rest.isEmpty }

        init() { }
        init(_ f: [String: Any]) {
            func num(_ k: String) -> Double { max(0, CarJson.num(f, k) ?? 0) }
            minKw = Int(min(1000, num("minKw")).rounded()); onlyFree = CarJson.flag(f, "availableOnly")
            let o = CarJson.str(f, "sort") ?? ""
            order = o == "time" ? "power" : CarFilters.orders.contains(o) ? o : "distance" // „najszybsze ładowanie” to w aucie „najmocniejsze”
            cable = CarJson.flag(f, "withCable"); always = CarJson.flag(f, "open24h")
            net = (CarJson.str(f, "operator") ?? "").trimmingCharacters(in: .whitespaces)
            maxPrice = num("maxPrice"); maxCost = num("maxSessionCost")

            let ccs = CarJson.flag(f, "ccs2"), cha = CarJson.flag(f, "chademo"), t2 = CarJson.flag(f, "type2"), current = CarJson.str(f, "current")
            // auto pokazuje szybkie ładowanie; wolne tylko wtedy, gdy kierowca wybrał w aplikacji samo AC albo samo Type 2
            let ac = current == "ac" || (t2 && !ccs && !cha && current != "dc")
            let types = (ac ? [t2 ? "type2" : nil] : [ccs ? "ccs2" : nil, cha ? "chademo" : nil]).compactMap { $0 }
            plugs = "&current=" + (ac ? "ac" : "dc") + (types.isEmpty ? "" : "&connectors=" + types.joined(separator: ",")) + (cable ? "&withCable=true" : "")
            rest = (always ? "&open24h=true" : "") + (net.isEmpty ? "" : "&operator=" + (net.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""))
                + (maxPrice > 0 ? "&maxPrice=\(maxPrice)" : "") + (maxCost > 0 ? "&maxSessionCost=\(maxCost)" : "")
        }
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
        return f.narrowed ? "nonePhone" : f.power > 0 || f.onlyFree ? "noneFilters" : "none"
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
