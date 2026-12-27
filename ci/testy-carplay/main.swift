// EV Planner – testy treści ekranu auta (CarPlay) bez auta i bez telefonu: dane jazdy, zajętość, ceny, napisy.
// Uruchamia je .github/workflows/ios.yml (zadanie symulator). Na Macu ręcznie, z folderu ci/testy-carplay:
//   P=../../ios/App/App/CarPlay; swiftc main.swift $P/CarStrings.swift $P/CarTrip.swift $P/CarStation.swift $P/CarList.swift $P/CarText.swift -o /tmp/t && /tmp/t
// jazda-ze-strony.json to prawdziwy zapis z live.js (ten sam plik, na którym sprawdzany jest Android Auto).

import Foundation

var ok = 0, bad = 0
func check(_ name: String, _ cond: Bool, _ info: Any = "") {
    if cond { ok += 1 } else { bad += 1; print("BŁĄD \(name): \(info)") }
}
func eq<T: Equatable>(_ name: String, _ a: T, _ b: T) { check(name, a == b, "jest \(a), ma być \(b)") }
func json(_ o: [String: Any]) -> String { String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8)! }

let now = 1_800_000_000_000.0
let pl = CarText("pl")

// ---------------- CP01: zapis z prawdziwej strony (kwoty mają od strony twardą spację \u{A0}) ----------------
let real = CarTrip.parse(try! String(contentsOfFile: "jazda-ze-strony.json", encoding: .utf8))!
check("CP01 jedzie", real.running(real.at) && real.active && real.staleMinutes(real.at) == 0)
eq("CP01 tytuł", pl.nextTitle(real), "Hub Płońsk (trasa W-G)")
eq("CP01 wiersze", pl.nextRows(real, live: nil, now: real.at), [
    .init(title: "Następny postój", detail: "za 65 km · 46 min"),
    .init(title: "Bateria na miejscu", detail: "20 % · teraz 35 %"),
    .init(title: "Ładowanie", detail: "do 67 % · 22 min · 112\u{A0}zł · 2,47\u{A0}zł/kWh"),
    .init(title: "Wolne miejsca", detail: "wolne 2 z 2 (wg planu)"),
    .init(title: "Meta", detail: "Gdańsk · 284 km · przyjazd \(CarText.clock(real.arrival!)) · 15 %")])
eq("CP01 postoje", pl.stopsTitle(real), "Postoje · 112\u{A0}zł")
let sl = pl.stopLines(real.ahead[0], nil)
eq("CP01 postój", sl.0, "65 km · 20 % → 67 % · 22 min"); eq("CP01 postój 2", sl.1, "112\u{A0}zł · wolne 2 z 2 (wg planu)")
check("CP01 bez pozycji", real.lat == nil && real.lon == nil)

// ---------------- CP02: jazda z dwoma postojami ----------------
func stop(_ id: Int, _ name: String, _ km: Double, _ more: [String: Any] = [:]) -> [String: Any] {
    ["id": id, "name": name, "lat": 51.9, "lon": 19.6, "km": km, "min": 38, "socIn": 21, "socOut": 70, "chargeMin": 19, "cost": "99 zł",
     "price": "2,19 zł/kWh", "free": 3, "all": 4, "done": false, "here": false].merging(more) { $1 }
}
func trip(_ stops: [[String: Any]], _ more: [String: Any] = [:]) -> CarTrip {
    CarTrip.parse(json((["v": 1, "at": now, "lang": "pl", "active": true, "from": "Kraków", "to": "Gdańsk", "toLat": 54.35, "toLon": 18.65,
        "lat": 51.5, "lon": 19.5, "left": 402, "arrival": now + 3_600_000, "arrivalSoc": 14, "soc": 58, "socLive": true, "total": "170 zł",
        "stops": stops] as [String: Any]).merging(more) { $1 }))!
}
let green = stop(7, "GreenWay Stryków", 62), orlen = stop(8, "Orlen Charge Lubicz", 226)
var t = trip([green, orlen])
eq("CP02 bateria z auta", pl.nextRows(t, live: nil, now: now)[1].detail, "21 % · teraz 58 % (z auta)")
eq("CP02 ile postojów", t.ahead.count, 2)
t = trip([stop(7, "GreenWay Stryków", 0, ["done": true]), orlen])
eq("CP02 miniony postój znika", pl.nextTitle(t), "Orlen Charge Lubicz")
t = trip([stop(7, "GreenWay Stryków", 0, ["here": true]), orlen])
eq("CP02 na miejscu", pl.nextRows(t, live: nil, now: now)[0].detail, "jesteś na miejscu")

// ---------------- CP03: bez ładowań do mety ----------------
t = trip([stop(7, "GreenWay Stryków", 0, ["done": true])])
eq("CP03 tytuł = meta", pl.nextTitle(t), "Gdańsk")
eq("CP03 wiersze", pl.nextRows(t, live: nil, now: now), [
    .init(title: "Meta", detail: "402 km · przyjazd \(CarText.clock(now + 3_600_000))"),
    .init(title: "Bateria na miejscu", detail: "14 % · teraz 58 % (z auta)"),
    .init(title: "Ładowanie", detail: "Bez ładowania do mety")])

// ---------------- CP04: wiek danych i koniec jazdy ----------------
t = trip([green])
eq("CP04 2 min = świeże", t.staleMinutes(now + 2 * 60_000), 0)
eq("CP04 stare", pl.nextRows(t, live: nil, now: now + 5 * 60_000)[0].detail, "za 62 km · 38 min · dane sprzed 5 min")
eq("CP04 godziny", pl.nextRows(t, live: nil, now: now + 65 * 60_000)[0].detail, "za 62 km · 38 min · dane sprzed 1 h 05 min")
check("CP04 12 h ciszy kończy", t.running(now + 12 * 3_600_000 - 1) && !t.running(now + 12 * 3_600_000))
check("CP04 koniec", !trip([green], ["active": false]).running(now))
check("CP04 sam koniec bez pól", CarTrip.parse(#"{"v":1,"at":1,"active":false}"#)?.active == false)

// ---------------- CP05: braki i złe dane ----------------
let none = ["km", "min", "socIn", "socOut", "chargeMin", "cost", "price", "free", "all"].reduce(into: [String: Any]()) { $0[$1] = NSNull() }
t = trip([stop(9, "Bez danych", 0, none)], ["soc": NSNull(), "arrival": NSNull(), "arrivalSoc": NSNull(), "left": NSNull(), "total": NSNull(), "to": NSNull()])
eq("CP05 same braki", pl.nextRows(t, live: nil, now: now).map(\.detail), ["", "–", "", "brak danych o zajętości"])
eq("CP05 lista", pl.stopLines(t.ahead[0], nil).0 + "|" + pl.stopLines(t.ahead[0], nil).1, "|brak danych o zajętości")
eq("CP05 tytuł", pl.stopsTitle(t), "Postoje")
eq("CP05 postój bez nazwy albo miejsca odpada", trip([stop(1, "", 1), stop(2, "Bez miejsca", 1, ["lat": NSNull()]), green]).stops.count, 1)
for j in ["", "nic", "[]", "{}", "null", #"{"v":2,"active":true}"#, #"{"v":"1"}"#] { check("CP05 zły zapis \(j)", CarTrip.parse(j) == nil) }
check("CP05 brak zapisu", CarTrip.parse(nil) == nil)
check("CP05 ogromna liczba nie wywraca", CarTrip.parse(#"{"v":1,"at":1,"active":true,"stops":[{"id":1e300,"name":"a","lat":1,"lon":2}]}"#)?.stops.first?.id == 0)

// ---------------- CP06: ładowarka z serwera i zajętość ----------------
func station(_ id: Int, _ name: String, _ free: Int, _ known: Int, _ price: Double?, _ more: [String: Any] = [:]) -> CarStation {
    var o: [String: Any] = ["id": id, "name": name, "city": "Stryków", "lat": 51.9, "lon": 19.6, "maxPowerKw": 150, "availablePoints": 9,
        "totalPoints": 9, "distanceKm": 2.44, "watch": ["free": free, "known": known, "all": known, "down": 0]]
    if let p = price { o["chargerPricePerKwhGross"] = p; o["chargerPricePerKwh"] = p / 1.23
        o["session80"] = ["cost": 113.8, "costGross": 140, "minutes": 31] }
    return CarStation.parse(o.merging(more) { $1 })
}
let ionity = station(1, "Ionity Stryków", 5, 6, 2.79), std = CarPrice()
let (l1, l2) = pl.nearbyLines(ionity, std)
eq("CP06 cena", l1, "2,4 km · 150 kW · 2,79 zł/kWh")
eq("CP06 zajętość tylko DC", l2, "wolne 5 z 6")
eq("CP06 od miejsca", pl.nearbyLines(ionity, std, fromPlace: true).0, "2,4 km od celu · 150 kW · 2,79 zł/kWh")
eq("CP06 pinezka", pl.pin(ionity, std), "2,79")
eq("CP06 karta", pl.stationRows(ionity, std).map(\.detail), ["2,79 zł/kWh · 150 kW", "140 zł · 31 min", "wolne 5 z 6", "2,4 km · Stryków"])
eq("CP06 karta bez danych", pl.stationRows(nil, std).map(\.title), ["Brak danych o tej ładowarce"])
let states: [(CarStation, String, CarStation.State)] = [
    (ionity, "wolne 5 z 6", .free),
    (station(2, "a", 0, 4, 2.19), "wszystkie zajęte", .busy),
    (station(3, "a", 0, 0, nil), "brak danych o zajętości", .unknown),
    (station(4, "a", 0, 2, nil, ["watch": ["free": 0, "known": 2, "all": 2, "down": 2]]), "niedostępna", .broken),
    (station(5, "a", 1, 2, nil, ["offDays": 5]), "wyłączona od 5 dni", .unknown),
    (station(6, "a", 1, 2, nil, ["freeOldHours": 30]), "wolne 1 z 2, stan sprzed 30 h", .unknown),
    (station(7, "a", 1, 2, nil, ["missingSince": "2026-12-01"]), "zniknęła z rejestru", .unknown),
    (station(8, "a", 1, 2, nil, ["missingSince": "2026-12-01", "confirmedAt": "2026-12-20"]), "wolne 1 z 2", .free)]
for (s, x, st) in states { eq("CP06 stan \(s.id)", pl.occupancy(s), x); check("CP06 kolor \(s.id)", s.state == st, s.state) }
eq("CP06 lista bez wyłączonych i zniknionych", CarStation.usable(states.map(\.0), max: 12).map(\.id), [1, 2, 3, 4, 6, 8])
eq("CP06 najwyżej 12", CarStation.usable((1...30).map { station($0, "a", 1, 1, nil) }, max: 12).count, 12)
let fresh = ionity.withOccupancy(of: station(1, "Inna", 0, 6, 9.99))
check("CP06 odświeżenie zmienia samą zajętość", fresh.free == 0 && fresh.name == "Ionity Stryków" && fresh.priceGross == 2.79)
eq("CP06 brak ceny", pl.nearbyLines(states[2].0, std).0, "2,4 km · 150 kW · brak ceny")
eq("CP06 pinezka bez ceny", pl.pin(states[2].0, std), "150 kW")
check("CP06 zła odpowiedź serwera", CarStation.parseList(Data("<html>".utf8)) == nil && CarStation.parseList(Data("[]".utf8))?.isEmpty == true)
t = trip([green])
eq("CP06 świeża zajętość wygrywa z planem", pl.nextRows(t, live: station(7, "GreenWay", 0, 4, 2.19), now: now)[3].detail, "wszystkie zajęte")

// ---------------- CP07: „jedna cena wszędzie” ----------------
func price(_ p: [String: Any]) -> CarPrice { CarPrice.parse(json(["v": 1, "price": p]))! }
let s246 = station(1, "a", 1, 1, 2.46, ["country": "PL", "myPricePerKwhGross": 2.7, "myPricePerKwh": 2.2]) // netto 2,00
eq("CP07 brutto", price(["gross": true]).station(s246), 2.46)
eq("CP07 netto", price(["gross": false]).station(s246), 2.0)
eq("CP07 realna", price(["gross": true, "kind": "real"]).station(s246), 2.7)
eq("CP07 realnej brak = z ładowarki", price(["gross": true, "kind": "real"]).station(ionity), 2.79)
let eur = price(["gross": true, "cur": ["code": "EUR", "sym": "€", "rate": 4.1]])
eq("CP07 euro", eur.station(s246), 0.6); eq("CP07 euro napis", pl.perKwh(0.6, eur.sym), "0,60 €/kWh")
// VAT 50 %: 2,46 − 0,23 = 2,23; koszt 75 % × 19 %: 2,23 − 0,317775 = 1,91
let tax: [String: Any] = ["vatPayer": true, "rate": 19, "mode": "mixed", "country": "PL", "netCostIn": ["DE"]]
eq("CP07 po odliczeniach", price(["gross": true, "tax": tax]).station(s246), 1.91)
// firmowe w całości: 2,46 − 0,46 = 2,00; − 19 % = 1,62
eq("CP07 firmowe", price(["tax": tax.merging(["mode": "business"]) { $1 }]).station(s246), 1.62)
// za granicą VAT nie wraca: DE koszt od netto 2,46 − 2 × 0,75 × 0,19 = 2,18 (2,175); CZ od brutto = 2,11
var de = s246; de.country = "de"; var cz = s246; cz.country = "CZ"
check("CP07 Niemcy", [2.17, 2.18].contains(price(["tax": tax]).station(de)!), price(["tax": tax]).station(de)!)
eq("CP07 Czechy", price(["tax": tax]).station(cz), 2.11)
check("CP07 bez ustawień", CarPrice.parse("{}") == nil && CarPrice.parse(nil) == nil && std.station(s246) == 2.46)

// ---------------- CP08: języki ----------------
for (k, v) in CarStrings.all {
    eq("CP08 \(k): wszystkie języki", Set(v.keys), Set(CarStrings.languages))
    // te same wstawki w każdym języku (inaczej w aucie zamiast liczby byłby śmieć albo awaria)
    func marks(_ s: String) -> [String] { s.matches(of: #/%\d\$[0-9]*(@|ld)/#).map { String($0.output.0) }.sorted() }
    for (l, s) in v { eq("CP08 \(k) \(l): wstawki", marks(s), marks(v["pl"]!)); check("CP08 \(k) \(l): pusty", !s.isEmpty) }
}
eq("CP08 język aplikacji wygrywa z telefonem", CarText("pl", phone: ["en-US"]).lang, "pl")
eq("CP08 nieznany w aplikacji = telefon", CarText("cs", phone: ["cs-CZ", "uk-UA", "en"]).lang, "uk")
eq("CP08 nic znanego = angielski", CarText(nil, phone: ["cs", "sk"]).lang, "en")
eq("CP08 kod z krajem", CarText("de-DE").lang, "de")
for l in CarStrings.languages { // każdy ekran w każdym języku: żadnego gołego klucza ani niewstawionej liczby
    let x = CarText(l), f = trip([green, orlen]), e = trip([])
    var all = [x.nextTitle(f), x.stopsTitle(f), x.stopLines(f.ahead[0], ionity).0, x.stopLines(f.ahead[0], nil).1, x.listTitle(.near, CarFilters("50|150|price|true"), shownKm: 50), x.nearbyLines(ionity, std).0, x.nearbyLines(ionity, std).1]
    for r in x.nextRows(f, live: nil, now: now + 4 * 60_000) + x.nextRows(e, live: nil, now: now) + x.stationRows(ionity, std) { all += [r.title, r.detail] }
    for s in states { all.append(x.occupancy(s.0)) }
    for a in all { check("CP08 \(l)", !a.contains("%1") && !a.contains("%2") && !a.contains("(null)") && CarStrings.all[a] == nil || a == "min", a) }
}
eq("CP08 angielski", CarText("en").nearbyLines(ionity, std).0, "2.4 km · 150 kW · 2.79 zł/kWh")
eq("CP08 godzina", CarText.clock(0, zone: TimeZone(identifier: "Europe/Warsaw")!), "01:00")
// klucze w kodzie: każdy użyty istnieje, a każdy istniejący jest gdzieś użyty
let dir = "../../ios/App/App/CarPlay/"
let src = try! FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".swift") && $0 != "CarStrings.swift" }
    .map { try! String(contentsOfFile: dir + $0, encoding: .utf8) }.joined(separator: "\n")
for m in src.matches(of: #/(?:[^a-zA-Z]s|message|item|choice)\("([a-zA-Z]+)"/#) { check("CP08 klucz \(m.output.1)", CarStrings.all[String(m.output.1)] != nil) }
for k in CarStrings.all.keys { check("CP08 nieużywany \(k)", src.contains("\"\(k)\"")) }

// ---------------- CP09: filtry ----------------
var f = CarFilters()
eq("CP09 domyślne", f.key, "30|0|distance|false")
for r in CarFilters.radii { for k in CarFilters.powers { for o in CarFilters.orders { for w in [true, false] {
    f.radius = r; f.power = k; f.order = o; f.onlyFree = w
    eq("CP09 zapis i odczyt", CarFilters(f.key), f)
} } } }
for z in ["", "x", "7|0|distance|true|1", "||||"] { eq("CP09 zły zapis", CarFilters(z), CarFilters()) }
eq("CP09 nieznane wartości = domyślne", CarFilters("33|77|cena|true").key, "30|0|distance|true")
eq("CP09 tytuł", pl.listTitle(.near, CarFilters(), shownKm: 30), "W pobliżu · 30 km")
eq("CP09 tytuł z filtrami", pl.listTitle(.near, CarFilters("50|150|power|true"), shownKm: 100), "Najmocniejsze · 100 km · od 150 kW · wolne")
eq("CP09 najtańsze", pl.listTitle(.cheap, CarFilters("20|0|power|false"), shownKm: 20), "Najtańsze · 20 km")
eq("CP09 moje bez promienia", pl.listTitle(.mine, CarFilters("20|150|price|true"), shownKm: 20), "Moje stacje")
eq("CP09 miejsce", pl.listTitle(.place("Radzymin", 1, 2), CarFilters(), shownKm: 30), "Radzymin · 30 km")
eq("CP09 nazwy", CarFilters.powers.map(pl.powerName) + CarFilters.orders.map(pl.orderName),
   ["każda szybka (DC)", "od 50 kW", "od 100 kW", "od 150 kW", "od 250 kW", "najbliższe", "najtańsze", "najmocniejsze"])

// ---------------- CP10: kłopoty i podążanie listy za autem ----------------
let d0 = CarFilters(), d1 = CarFilters("30|150|distance|false"), d2 = CarFilters("30|0|distance|true")
let cases: [(String?, CarList.Kind, Int?, Bool, Bool, CarFilters)] = [
    (nil, .near, 200, false, true, d0), ("none", .near, 200, true, true, d0), ("noneFilters", .near, 200, true, true, d1), ("noneFilters", .cheap, 200, true, true, d2),
    ("noNet", .near, 0, true, true, d0), ("noNet", .near, 500, true, true, d0), ("noNet", .near, 401, true, true, d0),
    ("noPosition", .near, nil, true, true, d0), ("noPermission", .near, nil, true, false, d0),
    ("login", .mine, 401, true, true, d0), ("mineEmpty", .mine, 200, true, true, d1), ("noNet", .mine, 0, true, true, d0)]
for (want, k, code, empty, allowed, f) in cases { check("CP10 \(k) \(String(describing: code))", CarList.problem(k, code: code, empty: empty, allowed: allowed, f) == want) }
for l in CarStrings.languages { for k in ["noPermission", "mineFull", "login", "mineEmpty"] { // Apple: nie wolno kazać sięgać po telefon
    let x = CarText(l).s(k).lowercased()
    for w in ["telefon", "phone", "телефон", "téléphone", "handy", "smartphone"] { check("CP10 \(k) \(l) bez telefonu", !x.contains(w), x) }
} }
check("CP10 za autem", CarList.Kind.near.follows && CarList.Kind.cheap.follows && !CarList.Kind.mine.follows && !CarList.Kind.place("a", 1, 2).follows)
eq("CP10 co ile km", [10, 20, 30, 50, 100].map(CarList.swapKm), [5, 5, 7.5, 12.5, 25])
check("CP10 odległość Warszawa–Gdańsk", abs(CarList.km(52.2297, 21.0122, 54.352, 18.6466) - 284) < 2, CarList.km(52.2297, 21.0122, 54.352, 18.6466))
eq("CP10 zero km", CarList.km(52, 21, 52, 21), 0)

// ---------------- CP11: tylko wolne, godziny, złącza, gwiazdka ----------------
eq("CP11 tylko wolne", CarStation.usable(states.map(\.0), max: 12, onlyFree: true).map(\.id), [1, 8])
let iso = ISO8601DateFormatter(), later = iso.string(from: Date().addingTimeInterval(3600)), past = iso.string(from: Date().addingTimeInterval(-60))
func withHours(_ h: [String: Any]) -> CarStation { station(20, "a", 2, 2, 2.0, ["hours": h]) }
func hoursText(_ h: [String: Any], _ x: CarText = pl) -> String? { x.hours(withHours(h).hours) }
eq("CP11 całą dobę", hoursText(["always": true, "open": true]), "całą dobę")
eq("CP11 otwarte", hoursText(["always": false, "open": true, "time": "22:00", "changesAt": later]), "otwarte do 22:00")
let mon: [String: Any] = ["always": false, "open": false, "time": "06:00", "day": 1, "changesAt": later]
eq("CP11 zamknięte do poniedziałku", hoursText(mon), "zamknięte do pon. 06:00")
eq("CP11 do niedzieli", hoursText(mon.merging(["day": 7]) { $1 }), "zamknięte do niedz. 06:00")
check("CP11 po angielsku", hoursText(mon, CarText("en"))?.contains("Mon 06:00") == true, hoursText(mon, CarText("en")) ?? "nil")
eq("CP11 zamknięte bez godziny", hoursText(["always": false, "open": false]), "zamknięte")
eq("CP11 nieaktualne godziny nic nie mówią", hoursText(mon.merging(["changesAt": past]) { $1 }), nil)
check("CP11 bez godzin", pl.hours(nil) == nil && !ionity.shut)
check("CP11 zamknięta = szara i nie jest wolna", withHours(mon).shut && withHours(mon).state == .unknown && CarStation.usable([withHours(mon)], max: 12, onlyFree: true).isEmpty
    && CarStation.usable([withHours(mon)], max: 12).count == 1)
eq("CP11 zamknięta na liście", pl.nearbyLines(withHours(mon), std).1, "zamknięte do pon. 06:00 · wolne 2 z 2")
check("CP11 daty serwera", CarStation.date("2026-12-27T22:00:00+01:00") == CarStation.date("2026-12-27T21:00:00Z") && CarStation.date("2026-12-27T21:00:00.1234567+00:00") != nil
    && CarStation.date("jutro") == nil && CarStation.date(nil) == nil)
func plug(_ t: String, _ c: String, _ f: Int, _ k: Int) -> [String: Any] { ["type": t, "current": c, "free": f, "known": k] }
func plugsText(_ p: [[String: Any]]) -> String? { pl.plugs(station(21, "a", 2, 4, nil, ["plugs": p])) }
eq("CP11 jedno złącze", plugsText([plug("Ccs2", "dc", 2, 4), plug("Type2", "ac", 1, 1)]), "CCS")
eq("CP11 dwa złącza", plugsText([plug("Ccs2", "dc", 2, 4), plug("Chademo", "dc", 0, 1)]), "CCS: 2 z 4 · CHAdeMO: 0 z 1")
eq("CP11 bez znanego stanu", plugsText([plug("Ccs2", "dc", 0, 0), plug("Chademo", "dc", 0, 0)]), nil)
eq("CP11 nieznany typ", plugsText([plug("Xyz", "dc", 1, 1)]), "DC")
check("CP11 gwiazdka", station(1, "a", 1, 1, nil, ["favorite": true]).favorite && !ionity.favorite)
eq("CP11 pinezka postoju", [pl.stopPin(1, ionity), pl.stopPin(0, nil), pl.stopPin(2, states[2].0)], ["2 · 5/6", "1", "3"])

// ---------------- CP12: szukanie miejsca ----------------
let spots = CarSpot.parseList(Data(#"[{"name":"Radzymin","detail":"mazowieckie","lat":52.4,"lon":21.2},{"name":"","lat":1,"lon":2},{"name":"Bez miejsca"},{"name":"Łomża","detail":null,"lat":53.2,"lon":22.1}]"#.utf8))
eq("CP12 miejsca", spots?.map(\.name), ["Radzymin", "Łomża"]); check("CP12 opis", spots?[0].detail == "mazowieckie" && spots?[1].detail == nil)
check("CP12 zła odpowiedź", CarSpot.parseList(Data("<html>".utf8)) == nil && CarSpot.parseList(Data("[]".utf8))?.isEmpty == true)

print("Testy CarPlay: \(ok) dobrze, \(bad) źle")
exit(bad == 0 ? 0 : 1)
