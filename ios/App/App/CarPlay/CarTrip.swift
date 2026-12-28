// EV Planner – CarPlay: trwająca jazda podana przez stronę (live.js, carPush → wtyczka EvCar.setTrip).
// Ten sam zapis (v: 1) czyta Android Auto (android/…/car/TripData.java) – zmiany pól robić w obu miejscach.
// Brak danych = nil, nigdy 0 ani pusty napis. active: false = jazdy nie ma.
// Kwoty postojów (cost, price, total) to gotowe napisy, bo waluta i sposób liczenia ceny są ustawieniem na stronie.
// Plik używa tylko Foundation, żeby dało się go testować bez telefonu (ci/testy-carplay/main.swift).

import Foundation

struct CarTrip: Codable {
    /// Jeden postój na ładowanie.
    struct Stop: Codable {
        var id = 0                  // numer stacji w EV Plannerze (0 = nieznany)
        var name = ""
        var lat = 0.0, lon = 0.0
        var km: Double?, min: Double?            // droga i czas jazdy, które zostały do postoju
        var socIn: Double?, socOut: Double?      // bateria po dojeździe i do ilu ładować (%)
        var chargeMin: Double?                   // czas ładowania (min)
        var cost: String?, price: String?        // „99 zł”, „2,19 zł/kWh”
        var free: Int?, all: Int?                // wolne / wszystkie w chwili liczenia planu
        var done = false, here = false           // już za nami / auto właśnie tu stoi
        // tylko trasa z auta (CarBattery): moc, prąd zmienny, od kiedy auto przy niej stoi (ms od 1970)
        var kw: Double?, ac = false, since: Double?
    }

    var at = 0.0                    // kiedy policzone (ms od 1970)
    var active = false
    var own = false                 // trasa wyznaczona w aucie: kilometry liczy telefon z GPS (CarOwnTrip), nie strona
    var lang: String?, to: String?, total: String?
    var toLat: Double?, toLon: Double?           // meta
    var lat: Double?, lon: Double?               // auto
    var left: Double?               // km do mety
    var arrival: Double?            // przyjazd do mety (ms od 1970)
    var arrivalSoc: Double?, soc: Double?
    var socLive = false             // bateria odczytana z auta
    var stops: [Stop] = []
    // tylko trasa z auta (CarBattery): skąd bateria i kiedy odczytana, „nie przekraczaj”, czy brakuje zapasu, ładowarka z przypomnieniem o grzaniu
    var socSrc: String?, socAt = 0.0, cap: Int?, low = false, heatId: Int?

    /// Po tylu ms bez wieści od strony piszemy „dane sprzed X min”.
    static let staleMs = 3 * 60_000.0
    /// Po tylu ms jazda się nie liczy (telefon zamknął aplikację i nikt jej nie zakończył).
    static let deadMs = 12 * 3_600_000.0

    static func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    /// nil = to nie są dane jazdy (zły JSON albo inna wersja zapisu).
    static func parse(_ json: String?) -> CarTrip? {
        guard let o = CarJson.object(json), CarJson.num(o, "v") == 1 else { return nil }
        var t = CarTrip()
        t.at = CarJson.num(o, "at") ?? 0
        t.active = CarJson.flag(o, "active")
        t.lang = CarJson.str(o, "lang"); t.to = CarJson.str(o, "to"); t.total = CarJson.str(o, "total")
        t.toLat = CarJson.num(o, "toLat"); t.toLon = CarJson.num(o, "toLon")
        t.lat = CarJson.num(o, "lat"); t.lon = CarJson.num(o, "lon")
        t.left = CarJson.num(o, "left"); t.arrival = CarJson.num(o, "arrival")
        t.arrivalSoc = CarJson.num(o, "arrivalSoc"); t.soc = CarJson.num(o, "soc")
        t.socLive = CarJson.flag(o, "socLive")
        for s in o["stops"] as? [[String: Any]] ?? [] {
            // bez nazwy albo miejsca nie ma czego pokazać
            guard let name = CarJson.str(s, "name"), let lat = CarJson.num(s, "lat"), let lon = CarJson.num(s, "lon") else { continue }
            var x = Stop()
            x.id = CarJson.int(s, "id") ?? 0; x.name = name; x.lat = lat; x.lon = lon
            x.km = CarJson.num(s, "km"); x.min = CarJson.num(s, "min")
            x.socIn = CarJson.num(s, "socIn"); x.socOut = CarJson.num(s, "socOut"); x.chargeMin = CarJson.num(s, "chargeMin")
            x.cost = CarJson.str(s, "cost"); x.price = CarJson.str(s, "price")
            x.free = CarJson.int(s, "free"); x.all = CarJson.int(s, "all")
            x.done = CarJson.flag(s, "done"); x.here = CarJson.flag(s, "here")
            t.stops.append(x)
        }
        return t
    }

    /// Czy jazda trwa: strona tak mówi i odezwała się w ostatnich 12 godzinach.
    func running(_ now: Double) -> Bool { active && now - at < CarTrip.deadMs }

    /// Ile minut mają dane; 0 = świeże (młodsze niż 3 min).
    func staleMinutes(_ now: Double) -> Int { now - at < CarTrip.staleMs ? 0 : Int((now - at) / 60_000) }

    /// Postoje jeszcze przed autem (ten, na którym auto stoi, też się liczy).
    var ahead: [Stop] { stops.filter { !$0.done } }

    /// Przypomnienie „Włącz grzanie baterii” dla najbliższej ładowarki.
    var heat: Bool { ahead.first.map { $0.id > 0 && !$0.here && $0.id == heatId } ?? false }

    /// Punkty dla nawigacji: postoje, które jeszcze czekają (bez tego, na którym auto stoi), i meta.
    var route: [[Double]] {
        let end: [[Double]] = if let la = toLat, let lo = toLon { [[la, lo]] } else { [] }
        return ahead.filter { !$0.here }.map { [$0.lat, $0.lon] } + end
    }

    /// Adres otwierający Mapy Apple. Całą trasę z postojami przyjmują od iOS 18.4 (whole); starsze dostają tylko najbliższy punkt.
    /// https://developer.apple.com/documentation/mapkit/unified-map-urls
    static func mapsUrl(_ points: [[Double]], whole: Bool) -> String? {
        func at(_ p: [Double]) -> String { String(format: "%.6f,%.6f", p[0], p[1]) }
        guard let first = points.first, let last = points.last else { return nil }
        if !whole || points.count == 1 { return "maps://?daddr=\(at(first))&dirflg=d" }
        return "https://maps.apple.com/directions?destination=\(at(last))" + points.dropLast().map { "&waypoint=\(at($0))" }.joined() + "&mode=driving"
    }
}

/// Odczyt pól z JSON-a: null, brak pola, zły typ i pusty napis dają nil.
enum CarJson {
    static func object(_ json: String?) -> [String: Any]? {
        guard let d = json?.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }
    static func num(_ o: [String: Any], _ k: String) -> Double? {
        guard let d = (o[k] as? NSNumber)?.doubleValue, d.isFinite else { return nil }
        return d
    }
    static func int(_ o: [String: Any], _ k: String) -> Int? {
        guard let d = num(o, k), abs(d) < 1e15 else { return nil }
        return Int(d)
    }
    static func flag(_ o: [String: Any], _ k: String) -> Bool { (o[k] as? NSNumber)?.boolValue ?? false }
    static func str(_ o: [String: Any], _ k: String) -> String? {
        guard let s = (o[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
