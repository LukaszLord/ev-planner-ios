// EV Planner – testy treści ekranu auta (CarPlay) bez auta i bez telefonu: dane jazdy, zajętość, ceny, napisy.
// Uruchamia je .github/workflows/ios.yml (zadanie symulator). Na Macu ręcznie, z folderu ci/testy-carplay:
//   P=../../ios/App/App/CarPlay; swiftc main.swift $P/CarStrings.swift $P/CarTrip.swift $P/CarStation.swift $P/CarList.swift $P/CarText.swift $P/CarPlan.swift $P/CarOptions.swift $P/CarBattery.swift $P/CarVoice.swift $P/CarLink.swift -o /tmp/t && /tmp/t
// bateria-live.json i wyslij-do-auta.json: prawdziwe przebiegi jazdy i trasa ze strony, te same pliki co w Android Auto.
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
eq("CP01 postój", sl.0, "65 km · 20 % → 67 %"); eq("CP01 postój 2", nb(sl.1), "112 zł · wolne 2 z 2 (wg planu) · 22 min")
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
eq("CP06 cena", l1, "2,79 zł/kWh · 2,4 km"); check("CP06 cena mieści się obok mapy", l1.count <= 25, l1)
eq("CP06 zajętość tylko DC", l2, "wolne 5 z 6 · 150 kW")
eq("CP06 od miejsca", pl.nearbyLines(ionity, std, fromPlace: true).0, "2,79 zł/kWh · 2,4 km od celu")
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
let fresh = ionity.refreshed( station(1, "Inna", 0, 6, 9.99))
check("CP06 odświeżenie: nowa zajętość i cena, nazwa i kilometry zostają", fresh.free == 0 && fresh.name == "Ionity Stryków" && fresh.priceGross == 9.99 && fresh.distanceKm == ionity.distanceKm)
eq("CP06 brak ceny", pl.nearbyLines(states[2].0, std).0, "brak ceny · 2,4 km")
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
eq("CP08 angielski", CarText("en").nearbyLines(ionity, std).0, "2.79 zł/kWh · 2.4 km")
eq("CP08 godzina", CarText.clock(0, zone: TimeZone(identifier: "Europe/Warsaw")!), "01:00")
// klucze w kodzie: każdy użyty istnieje, a każdy istniejący jest gdzieś użyty
let dir = "../../ios/App/App/CarPlay/"
let src = try! FileManager.default.contentsOfDirectory(atPath: dir).filter { $0.hasSuffix(".swift") && $0 != "CarStrings.swift" }
    .map { try! String(contentsOfFile: dir + $0, encoding: .utf8) }.joined(separator: "\n")
for m in src.matches(of: #/(?:[^a-zA-Z]s|message|item|choice)\("([a-zA-Z]+)"/#) { check("CP08 klucz \(m.output.1)", CarStrings.all[String(m.output.1)] != nil) }
for k in CarStrings.all.keys { check("CP08 nieużywany \(k)", src.contains("\"\(k)\"")) }

// ---------------- CP09: filtry ----------------
var f = CarFilters()
eq("CP09 domyślne", f.key, "30|0|distance|false|&current=dc")
for r in CarFilters.radii { for k in CarFilters.powers { for o in CarFilters.orders { for w in [true, false] {
    f.radius = r; f.power = k; f.order = o; f.onlyFree = w
    eq("CP09 zapis i odczyt", CarFilters(f.saved), f)
} } } }
for z in ["", "x", "7|0|distance|true|1|2", "|||"] { eq("CP09 zły zapis", CarFilters(z), CarFilters()) }
eq("CP09 nieznane wartości = domyślne", CarFilters("33|7777|cena|true").saved, "30|0|distance|true|true")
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
eq("CP11 zamknięta na liście", pl.nearbyLines(withHours(mon), std).1, "zamknięte do pon. 06:00 · wolne 2 z 2 · 150 kW")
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

// ---------------- CP13: „Wyznacz trasę” – prawdziwa odpowiedź planera (planer.json, ten sam plik co w Android Auto) ----------------
let wzor = CarJson.object(try! String(contentsOfFile: "planer.json", encoding: .utf8))!
let me = wzor["me"] as! [String: Any], planJson = wzor["plan"] as! [String: Any]
let gdansk = CarPlan.recent(me)[0]
func nb(_ s: String) -> String { s.replacingOccurrences(of: "\u{A0}", with: " ") }
func plan(_ more: [String: Any] = [:], _ p: CarPrice = std, _ x: CarText = pl) -> CarPlan { CarPlan.parse(CarJson.object(json(planJson.merging(more) { $1 }))!, p, x, to: gdansk, now: now)! }
eq("CP13 ostatnie cele", CarPlan.recent(me).map(\.name), ["Gdańsk", "Łomża"]); eq("CP13 opis celu", gdansk.detail, "Polska")
check("CP13 bez ustawień", CarPlan.recent([:]).isEmpty && !CarPlan.hasCar([:]) && CarPlan.hasCar(me))
let p13 = plan(), rows13 = pl.planRows(p13, busy: false, error: nil, std), cheap = p13.variants[0]!
eq("CP13 wiersze", rows13.map { nb($0.title) }, ["Najtańsza · 49 zł · 1 postój", "Najszybsza · 68 zł · 1 postój", "Inna droga"]); eq("CP13 co można otworzyć", rows13.map(\.variant), [0, 1, nil])
eq("CP13 najtańsza", nb(rows13[0].detail), "4 h 06 min · \(CarText.clock(cheap.arrival)) · meta 15 %")
check("CP13 najszybsza", nb(rows13[1].detail).hasPrefix("3 h 48 min") && rows13.allSatisfy { !$0.detail.contains("\n") && $0.more == nil }, rows13[1].detail)
eq("CP13 innej drogi nie ma", rows13[2].detail, "Innej sensownej drogi nie ma")
let card = pl.variantRows(cheap, std, live: [:])
eq("CP13 karta", card.map(\.title), ["Czas", "Ładowanie", "1. Tesla Supercharger Jabłonna", "Bateria na miejscu"])
eq("CP13 ładowanie", nb(card[1].detail), "49 zł · 18 min"); check("CP13 postój", nb(card[2].detail).hasPrefix("18 km · 55 % → 81 % · 49 zł · wolne"), card[2].detail)
eq("CP13 bateria na mecie", card[3].detail, "15 %"); check("CP13 bez korków bez podpisu", !card[0].detail.contains("HERE"))
let jam = plan(["traffic": ["state": "on"]])
check("CP13 podpis HERE", pl.variantRows(jam.variants[1]!, std, live: [:])[0].detail.hasSuffix("Czasy z korkami © HERE"))
check("CP13 świeża zajętość", pl.variantRows(cheap, std, live: [cheap.stops[0].id: ionity])[2].detail.contains("wolne 5 z 6 · "))
check("CP13 zła odpowiedź", CarPlan.parse([:], std, pl, to: gdansk, now: now) == nil)
eq("CP13 cena w euro", nb(pl.planRows(plan([:], eur), busy: false, error: nil, eur)[1].title).contains("17 €"), true) // 67,77 / 4,1
var many = cheap; many.trip!.trip.stops = Array(repeating: cheap.stops[0], count: 7)
check("CP13 dużo postojów mieści się w szablonie", pl.variantRows(many, std, live: [:]).count == 9 && pl.variantRows(many, std, live: [:])[7].detail == "+2")
var bez = cheap; bez.trip!.trip.stops = []
eq("CP13 bez ładowań", [pl.variantRows(bez, std, live: [:])[1].detail, pl.planRows(CarPlan(variants: [bez, nil, nil]), busy: false, error: nil, std)[0].title], ["Bez ładowania do mety", "Najtańsza · bez ładowania"])
var nieznana = (planJson["variants"] as! [[String: Any]]); var ns = nieznana[1]["stops"] as! [[String: Any]]; ns[0]["priceKnown"] = false; nieznana[1]["stops"] = ns
let nc = plan(["variants": nieznana])
check("CP13 nieznana cena: szacunek planera", pl.planRows(nc, busy: false, error: nil, std)[0].title.contains(" · ~49") && nc.variants[0]!.trip!.trip.total!.hasPrefix("~49") && nc.variants[0]!.stops[0].cost!.hasPrefix("~49") && nc.variants[0]!.stops[0].price == nil)
ns[0]["costNet"] = NSNull(); ns[0]["costGross"] = NSNull(); nieznana[1]["stops"] = ns; let bk = plan(["variants": nieznana])
check("CP13 bez żadnej kwoty", pl.planRows(bk, busy: false, error: nil, std)[0].title.contains(" · brak ceny · ") && bk.variants[0]!.trip!.trip.total == nil && bk.variants[0]!.stops[0].cost == nil)

// ---------------- CP14: bateria na start i pytanie do planera ----------------
typealias Bat = CarPlan.Battery
func link(_ soc: Double, _ minutes: Double, _ status: String = "active") -> [String: Any] {
    CarJson.object(json(["link": ["status": status, "soc": soc, "readAt": iso.string(from: Date(timeIntervalSince1970: (now - minutes * 60_000) / 1000))] as [String: Any]]))!
}
eq("CP14 z ustawień", CarPlan.battery(me, link: nil, now: now), Bat(soc: 62, live: false))
eq("CP14 z auta", CarPlan.battery(me, link: link(47.4, 10), now: now), Bat(soc: 47, live: true))
eq("CP14 stary odczyt", CarPlan.battery(me, link: link(47, 181), now: now), Bat(soc: 62, live: false))
eq("CP14 rozłączone auto", CarPlan.battery(me, link: link(47, 10, "expired"), now: now), Bat(soc: 62, live: false))
eq("CP14 bez niczego", CarPlan.battery([:], link: ["link": NSNull()], now: now), Bat(soc: 80, live: false))
eq("CP14 plus i minus", [62, 65, 98, 100, 3].map { Bat(soc: $0, live: true).changed(up: true).soc } + [62, 65, 7, 5].map { Bat(soc: $0, live: true).changed(up: false).soc }, [65, 70, 100, 100, 5, 60, 60, 5, 5])
eq("CP14 napis", [pl.batteryLine(nil), pl.batteryLine(Bat(soc: 47, live: true)), pl.batteryLine(Bat(soc: 62, live: false))], ["…", "47 % (z auta)", "62 % · stuknij, aby zmienić"])
let req = CarJson.object(json(CarPlan.request(me, std, lat: 52.23, lon: 21.01, to: gdansk, soc: 62)))!
for (k, v) in ["startSoc": 62, "targetSoc": 20, "reserveSoc": 12, "maxChargeSoc": 90, "highwaySpeedKmh": 120, "consumptionAdjustPercent": 3, "minKw": 100, "maxPricePerKwh": 2.8,
               "fromLat": 52.23, "fromLon": 21.01, "toLat": 54.352, "toLon": 18.6466] { eq("CP14 \(k)", CarJson.num(req, k), v) }
for (k, v) in ["avoidTolls": true, "avoidFerries": false, "includeMissing": true, "traffic": false, "serverRoads": true, "onlyPreferred": true, "roofBox": true, "maxPriceIsGross": true] { check("CP14 \(k)", req[k] is NSNumber && CarJson.flag(req, k) == v) }
eq("CP14 napisy", [CarJson.str(req, "chargers"), CarJson.str(req, "trailer")], ["dc", "cargo"])
eq("CP14 sieci", [req["preferredOperators"] as? [String], req["excludedOperators"] as? [String]], [["tesla"], ["orlen"]])
check("CP14 bez pól ustawień", req["operators"] == nil && req["ignoreTraffic"] == nil && req["maxPriceTax"] == nil)
let empty = CarPlan.request([:], std, lat: 1, lon: 2, to: gdansk, soc: 80)
check("CP14 puste konto", empty["minKw"] as? Int == 50 && empty["traffic"] as? Bool == true && empty["onlyPreferred"] as? Bool == false)
let treq = CarPlan.request(me, price(["gross": true, "tax": tax]), lat: 1, lon: 2, to: gdansk, soc: 80)
check("CP14 podatki", treq["maxPriceTax"] as? String == "mixed" && treq["maxPriceTaxVat"] as? Bool == true && treq["maxPriceTaxPit"] as? Double == 19 && treq["maxPriceTaxCountry"] as? String == "PL")

// ---------------- CP15: odmowy planera ----------------
func refuse(_ code: Int, _ e: String?) -> [String] { pl.planRows(nil, busy: false, error: CarPlan.problem(code: code, error: e, pl), std).map(\.detail) }
eq("CP15 bez Premium bez słowa o zakupie", refuse(402, "Planowanie jest w Premium"), ["Niedostępne dla tego konta", "–", "–"])
eq("CP15 niezalogowany", refuse(401, nil)[0], "Nie jesteś zalogowany"); eq("CP15 bez sieci", refuse(0, nil)[0], CarText("pl").s("noNet"))
eq("CP15 awaria", nb(refuse(500, nil)[0]), "Nie udało się policzyć trasy."); eq("CP15 powód z serwera", refuse(400, "Rezerwa 0–50 %")[0], "Rezerwa 0–50 %")
eq("CP15 liczenie", pl.planRows(p13, busy: true, error: nil, std).map(\.detail), Array(repeating: "liczę trasę…", count: 3))
let co = "Z 62% na starcie zasięg to ok. 198 km (nawet do 2% baterii), a do mety jest 284 km – brakuje ok. 86 km.", rada = "W zasięgu nie ma żadnej ładowarki. Podnieś limit."
let nie = plan(["variants": (planJson["variants"] as! [[String: Any]]).map { $0.merging(["ok": false, "error": co + " " + rada, "stops": [Any]()]) { $1 } }])
let nr = pl.planRows(nie, busy: false, error: nil, std)
eq("CP15 długa odmowa", nr.map(\.detail), [co, "–", "Innej sensownej drogi nie ma"]); eq("CP15 całe zdanie po stuknięciu", nr.map(\.more), [co + " " + rada, nil, nil]); check("CP15 nie do otwarcia", nr.allSatisfy { $0.variant == nil })
eq("CP15 kropka po skrócie", CarText.split("Za stacją ul. Prosta 5 jest dziura."), "Za stacją ul. Prosta 5 jest dziura.")
eq("CP15 zablokowany rodzaj", pl.planRows(plan(["lockedKinds": ["cheapest"], "variants": [(planJson["variants"] as! [[String: Any]])[0]]]), busy: false, error: nil, std)[0].detail, "Niedostępne dla tego konta")
for l in CarStrings.languages where l != "pl" { // polskie słowo na obcym ekranie = zapomniane tłumaczenie
    let x = CarText(l), p = plan(["traffic": ["state": "on"]], std, x)
    let t = (x.planRows(p, busy: false, error: nil, std).map { $0.title + $0.detail } + x.variantRows(p.variants[0]!, std, live: [:]).map { $0.title + $0.detail } + [x.batteryLine(Bat(soc: 5, live: false))]).joined()
    for w in ["Najta", "Najszyb", "Bateria", "przyjazd", "postoje", "Ładowanie", "sprawdź", "Innej", "%1", "(null)"] { check("CP15 \(l) \(w)", !t.contains(w), t) }
    check("CP15 \(l) nie każe sięgać po telefon", !["phone", "telefon", "телефон", "téléphone", "handy"].contains { x.s("planNoCar").lowercased().contains($0) })
}

// ---------------- CP16: jazda trasą wyznaczoną w aucie (kilometry z GPS) ----------------
var own = cheap.trip!
check("CP16 start", own.trip.own && own.trip.running(now) && own.trip.left == cheap.km && own.trip.total != nil && own.along.count == own.trip.stops.count)
eq("CP16 Trasa", nb(pl.nextRows(own.trip, live: nil, now: now)[2].detail), "do 81 % · 18 min · 49 zł · 2,15 zł/kWh · 250 kW")
eq("CP16 zapis i odczyt", try! JSONDecoder().decode(CarOwnTrip.self, from: JSONEncoder().encode(own)).trip.stops[0].name, own.trip.stops[0].name)
check("CP16 pod ładowarką", own.advance(own.trip.stops[0].lat, own.trip.stops[0].lon, now: now) && own.trip.stops[0].here && !own.trip.stops[0].done)
eq("CP16 napis pod ładowarką", pl.nextRows(own.trip, live: nil, now: now)[0].detail, "jesteś na miejscu")
var ile = own.trip.left!
for i in stride(from: own.road.count / 4, to: own.road.count - 1, by: 3) {
    check("CP16 ruch \(i)", own.advance(own.road[i][0], own.road[i][1], now: now + Double(i) * 60_000) && own.trip.left! <= ile, own.trip.left!); ile = own.trip.left!
}
check("CP16 postój minął", own.trip.ahead.isEmpty && ile < 60, ile); eq("CP16 została meta", pl.nextTitle(own.trip), "Gdańsk")
check("CP16 daleko od drogi liczby stoją", !own.advance(50.06, 19.94, now: now) && own.trip.left == ile)
check("CP16 meta kończy", own.advance(54.352, 18.6466, now: now) && !own.trip.active)
var skok = cheap.trip! // Mapy na wierzchu: EV Planner śpi i dostaje pozycję dopiero kawał drogi dalej
let sr = skok.road.count / 2
check("CP16 przerwa w pozycjach", skok.advance(skok.road[sr][0], skok.road[sr][1], now: now + 7_200_000) && skok.trip.ahead.isEmpty && skok.trip.staleMinutes(now + 7_200_000) == 0)
var wraca = CarOwnTrip(trip: cheap.trip!.trip, road: [[52, 21], [52, 21.5], [52.001, 21.5], [52.001, 21]], along: [0], drive: [0], km: 70, driving: 70) // tam i z powrotem tą samą drogą
check("CP16 tam i z powrotem", wraca.advance(52.0006, 21.1, now: now) && wraca.trip.left! > 55, wraca.trip.left!)
// miasto wolniej niż autostrada: czas do postoju z godzin planera, nie ze średniej
let prosta = CarOwnTrip(trip: cheap.trip!.trip, road: [[52, 21], [53, 21]], along: [20], drive: [40], km: 120, driving: 100)
eq("CP16 minuty odcinkami", [0, 10, 20, 70, 120, 130].map(prosta.minutes), [0, 20, 40, 70, 100, 100])
let start = cheap.trip!, t0 = start.trip.stops[0].min!
var rusza = start; _ = rusza.advance(rusza.road[0][0], rusza.road[0][1], now: now)
check("CP16 na starcie te same minuty co w planie", abs(rusza.trip.stops[0].min! - t0) < 1 && abs(rusza.trip.arrival! - now - cheap.total * 60_000) < 90_000, "\(rusza.trip.stops[0].min!) \(t0) \((rusza.trip.arrival! - now) / 60_000) \(cheap.total)")
let gesta = (0..<20_000).map { [52 + Double($0) * 0.0001, 21.0] }, rzadka = CarPlan.thin(gesta)
check("CP16 przerzedzona droga", rzadka.count <= 3000 && rzadka.count > 1000 && rzadka.last! == gesta.last! && rzadka[0] == gesta[0], rzadka.count)

// ---------------- CP17: cała trasa dla Map Apple ----------------
var maps = cheap.trip!.trip
eq("CP17 postój i meta", CarTrip.mapsUrl(maps.route, whole: true), "https://maps.apple.com/directions?destination=54.352000,18.646600&waypoint=52.380000,20.920000&mode=driving")
eq("CP17 starszy iOS: najbliższy punkt", CarTrip.mapsUrl(maps.route, whole: false), "maps://?daddr=52.380000,20.920000&dirflg=d")
maps.stops[0].here = true; eq("CP17 stoi na ładowarce: dalej w drogę", CarTrip.mapsUrl(maps.route, whole: true), "maps://?daddr=54.352000,18.646600&dirflg=d")
maps.stops[0].here = false; maps.stops[0].done = true; eq("CP17 postój za autem", maps.route.count, 1)
check("CP17 kolejność postojów", CarTrip.mapsUrl([[1, 2], [3, 4], [5, 6]], whole: true)!.contains("destination=5.000000,6.000000&waypoint=1.000000,2.000000&waypoint=3.000000,4.000000&"))
check("CP17 bez celu", CarTrip.mapsUrl([], whole: true) == nil && trip([green], ["toLat": NSNull()]).route.count == 1)
check("CP17 adres jest poprawny", URL(string: CarTrip.mapsUrl([[1, 2], [3, 4]], whole: true)!) != nil)

// ---------------- CP18: bateria w jeździe – te same liczby, rady i zdania co w telefonie (bateria-live.json, js/live.js) ----------------
let kmDeg = 1 / 111.195
let s7: [String: Any] = ["reserveSoc": 10, "topKmh": 120, "carKey": "s7", "speedCurve": [[20, 16], [40, 14.5], [60, 15], [80, 16.8], [90, 18.2], [100, 20.2], [110, 22.5], [120, 25], [130, 27.8], [140, 31]]]
/// Prosta droga 400 km na północ z jednym postojem na 180. kilometrze (18 → 85 %), start z 80 %, meta 20 %.
func prostaDroga(_ e: [String: Any], minTemp: Double? = nil, _ zmien: (inout CarTrip.Stop) -> Void = { _ in }) -> CarOwnTrip {
    var p = CarTrip.Stop(); p.id = 5; p.name = "Alfa"; p.lat = 50 + 180 * kmDeg; p.lon = 19; p.km = 180; p.min = 120; p.socIn = 18; p.socOut = 85; p.chargeMin = 20
    zmien(&p)
    var t = CarTrip(); t.at = now; t.active = true; t.own = true; t.to = "Meta"; t.toLat = 50 + 400 * kmDeg; t.toLon = 19; t.left = 400; t.arrivalSoc = 20; t.stops = [p]
    var o = CarOwnTrip(trip: t, road: stride(from: 0.0, through: 400, by: 2).map { [50 + $0 * kmDeg, 19] }, along: [180], drive: [120], km: 400, driving: 270)
    o.prepare(start: 80, CarEnergy(e, minTemp: minTemp))
    return o
}
var zdan = 0, grzan = 0
for run in CarJson.object(try! String(contentsOfFile: "bateria-live.json", encoding: .utf8))!["runs"] as! [[String: Any]] {
    var o = prostaDroga(s7.merging(["car": "byd sealion 7"]) { $1 }, minTemp: 5) { $0.kw = 150 }, b = CarBattery(o)
    for (i, x) in (run["steps"] as! [[String: Any]]).enumerated() {
        let at = CarJson.num(x, "at")!, gdzie = "CP18 \(run["name"]!) krok \(i)"
        var mowi: String?, grzej: String?
        if x["leave"] != nil {
            o.trip.stops[0].here = true; _ = b.moved(&o, 0, 0, speed: nil, now: at - 20 * 60_000)
            o.trip.stops[0].here = false; _ = b.moved(&o, 0, 0, speed: nil, now: at)
        } else if let v = CarJson.num(x, "soc") { check(gdzie, b.reading(&o, v, at: at, now: at)) } else {
            o.pos += CarJson.num(x, "km")!; _ = b.moved(&o, 0, 0, speed: CarJson.num(x, "kmh"), now: at)
            grzej = b.heat(o, pl); mowi = b.warn(o, pl, now: at)
        }
        let f = b.forecast(o)!, zle = CarBattery.risky(f, o.bat!)
        let mam = [o.trip.soc!, f.soc, f.riskSoc, zle ? 1 : 0, Double(zle ? b.cap(o, f) ?? 0 : 0)], ma = (x["want"] as! [NSNumber]).map(\.doubleValue)
        check(gdzie, zip(mam, ma).allSatisfy { abs($0 - $1) < 0.01 }, "jest \(mam), ma być \(ma)")
        eq(gdzie, mowi, (x["say"] as! [String]).first); eq(gdzie, grzej, CarJson.str(x, "heat"))
        if mowi != nil { zdan += 1 }; if grzej != nil { grzan += 1 }
    }
}
check("CP18 zdania padły", zdan > 20 && grzan == 5, "\(zdan) \(grzan)")

// ---------------- CP19: przypadki baterii w jeździe (jak AA72, AA73, AA77) ----------------
/// Jazda jak w telefonie: pozycja → kilometry → bateria, z własnym zegarem.
struct Jazda {
    var o: CarOwnTrip, b: CarBattery, t = now
    init(_ o: CarOwnTrip) { self.o = o; b = CarBattery(o) }
    mutating func gps(_ lat: Double, _ lon: Double, _ kmh: Double?) { _ = o.advance(lat, lon, now: t); _ = b.moved(&o, lat, lon, speed: kmh, now: t) }
    mutating func km(_ od: Double, _ doKm: Double, _ kmh: Double) { for k in stride(from: od, through: doKm, by: 1) { t += 3_600_000 / max(kmh, 20); gps(50 + k * kmDeg, 19, kmh) } }
    mutating func min(_ m: Double) { t += m * 60_000 }
    mutating func grzej() -> String? { b.heat(o, pl) }
    mutating func czyta(_ v: Double, _ at: Double) -> Bool { b.reading(&o, v, at: at, now: t) }
    var soc: Double { o.trip.soc! }
}
func blisko(_ n: String, _ a: Double, _ b: Double, _ d: Double) { check(n, abs(a - b) <= d, "jest \(a), ma być \(b)") }
var j = Jazda(prostaDroga(s7))
func wiersze() -> [CarText.Row] { pl.nextRows(j.o.trip, live: nil, now: j.t) }
eq("CP19 na starcie", wiersze()[1].detail, "18 % · teraz 80 % · wyliczona z jazdy")
j.km(0, 60, 110); eq("CP19 po 60 km", wiersze()[1].detail, "18 % · teraz 59 % · wyliczona z jazdy")
j.km(61, 120, 150); check("CP19 rada pod baterią", j.o.trip.cap != nil && wiersze()[2].title.hasPrefix("Nie przekraczaj ") && wiersze()[3].title == "Ładowanie", wiersze())
check("CP19 odczyt", j.czyta(50, j.t)); eq("CP19 źródło", wiersze()[1].detail.components(separatedBy: " · ").dropFirst().joined(separator: " · "), "teraz 50 % · z „Połącz auto”")
check("CP19 50 % wystarczy", j.o.trip.cap == nil && !j.o.trip.low); j.min(5); check("CP19 wiek odczytu", wiersze()[1].detail.hasSuffix("z „Połącz auto” · 5 min temu"), wiersze()[1].detail)
check("CP19 starszy odczyt przepada", !j.czyta(90, j.t - 10 * 60_000) && j.soc == 50)
check("CP19 za stary odczyt", !j.czyta(90, j.t - 21 * 60_000)); j.min(20); check("CP19 po 20 min znowu wyliczona", wiersze()[1].detail.hasSuffix("wyliczona z jazdy"))
eq("CP19 zapis i odczyt", try! JSONDecoder().decode(CarOwnTrip.self, from: JSONEncoder().encode(j.o)).bat?.carKey, "s7")
// dojazd, postój 20 minut, odjazd: bateria z planu
let alfa = 50 + 180 * kmDeg
j = Jazda(prostaDroga(s7)); j.km(0, 180, 100); blisko("CP19 dojazd", j.soc, 18, 0.5)
j.gps(alfa, 19, 0); j.min(20); j.gps(alfa, 19, 0); j.km(181, 190, 100)
check("CP19 po ładowaniu", j.o.trip.ahead.isEmpty); blisko("CP19 po ładowaniu", j.soc, 85 - 10 * 65 / 220, 0.5); blisko("CP19 na mecie", j.o.trip.arrivalSoc!, 20, 0.6)
// po postoju pierwsza pozycja jest już 10 km dalej, a auto podało baterię na ładowarce
j = Jazda(prostaDroga(s7)); j.km(0, 180, 100); j.gps(alfa, 19, 0); j.min(20); _ = j.czyta(70, j.t); j.min(6); j.km(190, 191, 100)
check("CP19 postój za autem", j.o.trip.stops[0].done); blisko("CP19 z auta 70, a nie 85 z planu", j.soc, 67, 1)
// minięta bez postoju: nikt nie dolicza prądu, na mecie zabraknie
j = Jazda(prostaDroga(s7)); j.km(0, 200, 100); blisko("CP19 minięta", j.soc, 12, 1); check("CP19 minięta, za mało na metę", j.o.trip.ahead.isEmpty && j.o.trip.arrivalSoc == 0 && j.o.trip.low)
eq("CP19 rada przy mecie", wiersze()[2].title, j.o.trip.cap == nil ? "Za mało zapasu, zwolnij" : "Nie przekraczaj \(j.o.trip.cap!) km/h")
// objazd liczy się raz, a stojący telefon poza drogą nie zużywa baterii
j = Jazda(prostaDroga(s7)); j.km(0, 20, 100); var bylo = j.soc; let bok = kmDeg / cos(50.2 * .pi / 180), dwadziescia = 50 + 20 * kmDeg
for i in 1...10 { j.min(1); j.gps(dwadziescia, 19 + Double(i) * bok, 60) }
blisko("CP19 objazd", j.soc, bylo - 3.44, 0.3); bylo = j.soc
for i in 0..<300 { j.min(1); j.gps(dwadziescia + Double(i % 2) * 0.00005, 19 + 10 * bok, 1) }
blisko("CP19 stoi", j.soc, bylo, 0.01)
// 40 km bez GPS: zużycie jak w planie, bez dopłaty za prędkość z ostatniej chwili
j = Jazda(prostaDroga(s7)); j.km(0, 20, 150); bylo = j.soc; j.min(25); j.gps(50 + 60 * kmDeg, 19, 150); blisko("CP19 dziura w GPS", j.soc, bylo - 40 * 62 / 180, 0.2)
j = Jazda(prostaDroga([:])); j.km(0, 60, 150); blisko("CP19 strona bez danych o aucie", j.soc, 80 - 60 * 62 / 180, 0.5)
// grzanie baterii: auto, temperatura, kW, prąd zmienny, czy pada
let grzanie: [(String?, Double?, Double, Bool, Bool)] = [("BYD Sealion 7", 10, 50, false, true), ("BYD Sealion 7", -5, 150, false, true), ("BYD Sealion 7", 11, 150, false, false), ("Tesla Model 3", 0, 150, false, false),
                                                        ("BYD Sealion 7", 0, 49, false, false), ("BYD Sealion 7", 0, 150, true, false), (nil, 0, 150, false, false), ("BYD Sealion 7", nil, 150, false, false)]
for (auto, temp, kw, ac, pada) in grzanie {
    j = Jazda(prostaDroga(s7.merging(auto.map { ["car": $0] } ?? [:]) { $1 }, minTemp: temp) { $0.kw = kw; $0.ac = ac })
    var mowi: [String] = [], widac: [Int] = []
    for k in 0...180 { j.km(Double(k), Double(k), 90); if let x = j.grzej() { mowi.append(x) }; if j.o.trip.heat { widac.append(k) } }
    eq("CP19 grzanie \(auto ?? "-") \(temp ?? 99) \(kw)", mowi, pada ? ["Za pół godziny ładowanie. Włącz grzanie baterii."] : [])
    eq("CP19 grzanie na ekranie", widac, pada ? Array(135..<180) : [])
}
j = Jazda(prostaDroga(s7.merging(["car": "BYD Seal"]) { $1 }, minTemp: 3) { $0.kw = 200 }); j.o.pos = 153; j.b = CarBattery(j.o); j.gps(50 + 155 * kmDeg, 19, 90)
eq("CP19 krótki odcinek", [j.grzej(), j.grzej()], ["Za 15 minut ładowanie. Włącz grzanie baterii.", nil]); eq("CP19 wiersz grzania", wiersze()[2].title, "Włącz grzanie baterii")

// ---------------- CP20: „Wyślij do auta” z telefonu i cała jazda głosem (jak AA61–AA66) ----------------
let zTelefonu = try! String(contentsOfFile: "wyslij-do-auta.json", encoding: .utf8)
let wyslana = CarPlan.sent(zTelefonu, std, pl, now: now)!
check("CP20 prawdziwe dane strony", wyslana.trip.own && wyslana.trip.to == "Gdańsk" && wyslana.trip.stops.map(\.id) == [103] && wyslana.bat != nil && wyslana.trip.soc == 35)
blisko("CP20 wyjazd teraz", (wyslana.trip.arrival! - now) / 60_000, 226, 0.01)
check("CP20 złe dane", CarPlan.sent("{}", std, pl, now: now) == nil && CarPlan.sent("x", std, pl, now: now) == nil)
var zla = CarJson.object(zTelefonu)!; zla["variant"] = ["ok": false, "error": "nie"]; check("CP20 wariant nie do przejechania", CarPlan.sent(json(zla), std, pl, now: now) == nil)
j = Jazda(prostaDroga(s7)); var glos = CarVoice(), mowa: [String] = []
func powiedz(_ kmh: Double?, trasa: Int = 1) { mowa += glos.at(j.o.trip, trip: trasa, pl, kmh: kmh, now: j.t) }
powiedz(nil); eq("CP20 start", mowa, ["Pierwsze ładowanie: Alfa, za 180 km. Przyjazd z około 18 procent."])
var sprawdz: [Double] = []
for k in stride(from: 1.0, through: 179.5, by: 0.5) { j.t += 18_000; j.gps(50 + k * kmDeg, 19, 100); powiedz(100); if glos.toCheck(j.o.trip) != nil { sprawdz.append(k) } }
eq("CP20 przed ładowarką", Array(mowa.dropFirst()), ["Za 5 kilometrów ładowanie: Alfa. Ładuj do 85 procent.", "Za kilometr zjazd na ładowarkę Alfa."]); check("CP20 zajętość raz", sprawdz.count == 1 && sprawdz[0] >= 174 && sprawdz[0] < 176, sprawdz)
j.gps(alfa, 19, 90); powiedz(90); j.t += 16_000; powiedz(90); eq("CP20 przejazd obok", mowa.count, 3)
powiedz(0); eq("CP20 dopiero stanęło", mowa.count, 3); j.t += 16_000; j.gps(alfa, 19, 0); powiedz(0); eq("CP20 na miejscu", mowa.last, "Jesteś przy ładowarce Alfa. Ładuj do 85 procent, około 20 minut.")
j.min(19); powiedz(0); eq("CP20 ładuje się", mowa.count, 4); j.min(2); powiedz(0); powiedz(0); eq("CP20 gotowe", mowa.last, "Bateria jest naładowana do około 85 procent, możesz jechać dalej."); eq("CP20 raz", mowa.count, 5)
j.km(181, 400, 110); powiedz(20); check("CP20 meta", !j.o.trip.active && mowa.count == 6 && mowa.last!.hasPrefix("Jesteś na miejscu. Bateria około "), mowa); powiedz(0); eq("CP20 meta raz", mowa.count, 6)
j = Jazda(prostaDroga(s7)); powiedz(nil, trasa: 2); eq("CP20 nowa trasa od początku", mowa.count, 7)
check("CP20 jazda z telefonu bez naszego głosu", glos.at(real, trip: 3, pl, kmh: 50, now: now).isEmpty && glos.toCheck(real) == nil)
let cel = j.o.trip.stops[0]
func klopot(_ m: [String: Any]) -> String? { CarVoice.trouble(cel, CarStation.parseList(try! JSONSerialization.data(withJSONObject: [["id": 5, "name": "Alfa", "lat": 1, "lon": 1, "maxPowerKw": 100].merging(m) { $1 }]))!.first, pl) }
eq("CP20 zajęta", klopot(["watch": ["free": 0, "known": 2, "all": 2, "down": 0]]), "Twoja ładowarka Alfa jest zajęta."); eq("CP20 wolna", klopot(["watch": ["free": 1, "known": 2, "all": 2, "down": 0]]), nil)
eq("CP20 nie działa", klopot(["watch": ["free": 0, "known": 2, "all": 2, "down": 2]]), "Twoja ładowarka Alfa nie działa."); eq("CP20 stary odczyt niczego nie dowodzi", klopot(["watch": ["free": 0, "known": 2, "all": 2, "down": 0], "freeOldHours": 90]), nil)
check("CP20 nieznana stacja", CarVoice.trouble(cel, nil, pl) == nil)

// ---------------- CP21: bateria na mecie i „Więcej opcji” (jak AA78–AA80) ----------------
eq("CP21 wartości", CarOptions.Num.allCases.map { pl.number($0, me) }, ["min. 20 %", "12 %", "90 %", "120 km/h"]); eq("CP21 puste konto", CarOptions.Num.allCases.map { $0.of([:]) }, [15, 10, 100, 130])
eq("CP21 granice", [CarOptions.Num.goal.step(80, up: true), CarOptions.Num.goal.step(5, up: false), CarOptions.Num.reserve.step(5, up: false), CarOptions.Num.reserve.step(3, up: true), CarOptions.Num.speed.step(120, up: false)], [80, 5, 3, 5, 115])
eq("CP21 przyczepa", pl.number(.speed, me, maxKmh: 80), "120 km/h (z przyczepą 80 km/h)"); eq("CP21 przyciski", CarOptions.Num.allCases.map(pl.unit), ["%", "%", "%", "km/h"])
eq("CP21 wiersz opcji", [pl.optionsLine(nil), pl.optionsLine(me), pl.optionsLine([:])], ["…", "Bagażnik dachowy · Przyczepa · Omijaj: drogi płatne", "bagażnik, przyczepa, omijanie, prędkość"])
var zmiany = CarOptions(), widac = zmiany.set(me, "targetSoc", 30.0); widac = zmiany.set(widac, "avoidFerries", true); widac = zmiany.setLoad(widac, roof: false, trailer: "caravan")
eq("CP21 widać od razu", [pl.number(.goal, widac), pl.optionsLine(widac), pl.trailerName(CarOptions.trailer(widac))], ["min. 30 %", "Przyczepa · Omijaj: drogi płatne, promy", "kempingowa"])
let pytanie = CarPlan.request(widac, std, lat: 1, lon: 2, to: gdansk, soc: 80)
check("CP21 pytanie do planera", pytanie["trailer"] as? String == "caravan" && !CarJson.flag(pytanie, "roofBox") && CarJson.num(pytanie, "targetSoc") == 30 && CarJson.flag(pytanie, "avoidFerries"))
let bezPrzyczepy = zmiany.setLoad(widac, roof: false, trailer: nil); check("CP21 bez przyczepy", CarPlan.request(bezPrzyczepy, std, lat: 1, lon: 2, to: gdansk, soc: 80)["trailer"] == nil)
_ = zmiany.setLoad(widac, roof: false, trailer: "caravan")
/// Serwer na niby: odpowiedzi według adresu i zapis tego, o co pytano.
@MainActor final class Atrapa {
    var odp: [String: (Int, [String: Any]?)] = [:], pytania: [(String, String, [String: Any]?)] = []
    func ile(_ p: String) -> Int { pytania.filter { $0.0 == p }.count }
    func ask(_ p: String, _ m: String, _ b: [String: Any]?) async -> (code: Int, json: [String: Any]?) { pytania.append((p, m, b)); let o = odp[p] ?? (0, nil); return (o.0, o.1) }
}
let serwer = Atrapa()
var wTelefonie = me, ust = me["settings"] as! [String: Any], pla = ust["planner"] as! [String: Any]; pla["highwaySpeedKmh"] = 110; ust["planner"] = pla; wTelefonie["settings"] = ust // telefon w międzyczasie zmienił prędkość
let kluczAuta = CarJson.str(ust, "activeVehicle")!, garaz = "/api/me/garage/" + kluczAuta.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
serwer.odp = ["/api/me": (200, wTelefonie), "/api/me/settings": (204, nil), garaz: (204, nil)]
let poZapisie = await zmiany.save(serwer.ask)
check("CP21 zapis", poZapisie != nil && serwer.pytania.map(\.1) == ["GET", "PUT", "PUT"], serwer.pytania.map(\.0))
let zapisane = serwer.pytania[1].2!["planner"] as! [String: Any]
check("CP21 reszta ustawień zostaje", serwer.pytania[1].2!.count == 1 && CarJson.num(zapisane, "targetSoc") == 30 && CarJson.num(zapisane, "highwaySpeedKmh") == 110 && (zapisane["operators"] as! [Any]).count == 2, zapisane)
eq("CP21 zapis przy aucie", json(serwer.pytania[2].2!).contains("\"trailer\":\"caravan\""), true); check("CP21 przyczepa null", { var z = CarOptions(); _ = z.setLoad(me, roof: true, trailer: nil); return !z.isEmpty }())
serwer.odp["/api/me/settings"] = (0, nil); let nieudany = await zmiany.save(serwer.ask); check("CP21 zapis się nie udał", nieudany == nil)
serwer.odp["/api/me"] = (200, ["guest": true]); let gosc = await zmiany.save(serwer.ask); check("CP21 gość nic nie zapisuje", gosc == nil)
let dwa: [String: Any] = ["settings": ["vehicle": ["id": "b"], "activeVehicle": "a", "vehicles": [["id": "a", "key": "a", "load": ["roof": true]], ["id": "b", "key": "b"]]]]
check("CP21 auto jak na serwerze", !CarOptions.roof(dwa)); var bezListy = CarOptions(); eq("CP21 konto bez listy aut", CarOptions.trailer(bezListy.setLoad(["settings": ["vehicle": ["id": "b"]]], roof: false, trailer: "cargo")), "cargo")
let e21 = CarPlan.energy(me, request: ["highwaySpeedKmh": 130, "reserveSoc": 12], ["adjust": ["maxSpeedKmh": 80], "vehicle": ["name": "BYD Sealion 7"], "speedCurve": [[20, 16], [40, 15]]])
let en = CarEnergy(e21); check("CP21 dane baterii", en.top == 80 && en.reserve == 12 && en.car == "BYD Sealion 7" && en.carKey == kluczAuta && en.curve?.count == 2)
check("CP21 bateria z planu w trasie", cheap.trip!.bat!.legs.count == cheap.stops.count + 1 && cheap.trip!.trip.soc != nil)

// ---------------- CP22: „Połącz auto” w jeździe i na start (jak AA74, AA86, AA87) ----------------
func odczyt(_ soc: Double, _ at: Double, _ auto: String) -> (Int, [String: Any]?) {
    (200, ["available": true, "carKey": auto, "driveAskMinutes": 15, "link": ["provider": "smartcar", "status": "active", "soc": soc, "readAt": ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: at / 1000))]])
}
let adres = "/api/me/car-link", odswiez = "/api/me/car-link/refresh"
var polaczone = CarLink(serwer.ask), teraz = now; serwer.pytania = []; serwer.odp = [adres: odczyt(74, now, "s7")]
var r22 = await polaczone.tick(trip: 1, key: "s7", now: teraz); eq("CP22 odczyt", r22?.soc, 74); r22 = await polaczone.tick(trip: 1, key: "s7", now: teraz + 5000); check("CP22 raz na minutę", r22 == nil && serwer.ile(adres) == 1 && serwer.ile(odswiez) == 0)
serwer.odp = [adres: odczyt(74, now - 40 * 60_000, "s7"), odswiez: odczyt(66, now + 5000, "s7")]
for _ in 0..<10 { teraz += 61_000; r22 = await polaczone.tick(trip: 1, key: "s7", now: teraz) }
eq("CP22 jedna prośba o nowy odczyt", [serwer.ile(adres), serwer.ile(odswiez)], [11, 1]); for _ in 0..<6 { teraz += 61_000; _ = await polaczone.tick(trip: 1, key: "s7", now: teraz) }; eq("CP22 następna po 15 minutach", serwer.ile(odswiez), 2)
serwer.odp = [adres: odczyt(33, teraz, "inne")]; r22 = await polaczone.tick(trip: 2, key: "s7", now: teraz); check("CP22 inne auto z konta", r22 == nil && polaczone.why == "linkOther" && polaczone.soc == nil)
let n22 = serwer.ile(adres); for _ in 0..<9 { teraz += 61_000; _ = await polaczone.tick(trip: 2, key: "s7", now: teraz) }; eq("CP22 niepołączone: rzadko", serwer.ile(adres), n22); teraz += 61_000; _ = await polaczone.tick(trip: 2, key: "s7", now: teraz); eq("CP22 po 10 minutach znowu", serwer.ile(adres), n22 + 1)
eq("CP22 powody", [CarLink.why(401, nil, nil), CarLink.why(0, nil, nil), CarLink.why(200, ["link": NSNull()], nil), CarLink.why(200, odczyt(1, now, "a").1, "b"), CarLink.why(200, odczyt(1, now, "a").1, "a")], ["login", "noNet", "linkOff", "linkOther", "linkNone"])
serwer.odp = [adres: odczyt(80, now - 60 * 60_000, "s7"), odswiez: odczyt(37, now, "s7")]; serwer.pytania = []
var start22 = await CarLink.fresh(serwer.ask, now: now); eq("CP22 na start świeży odczyt", CarPlan.battery(me, link: start22, now: now), Bat(soc: 37, live: true)); eq("CP22 prośba", serwer.pytania.map(\.1), ["GET", "POST"])
serwer.odp[odswiez] = (429, nil); start22 = await CarLink.fresh(serwer.ask, now: now); eq("CP22 auto milczy: poprzedni odczyt", CarPlan.battery(me, link: start22, now: now), Bat(soc: 80, live: true))
serwer.odp = [adres: odczyt(55, now - 60_000, "s7")]; serwer.pytania = []; _ = await CarLink.fresh(serwer.ask, now: now); eq("CP22 świeżego nie ponawiamy", serwer.pytania.count, 1)
await polaczone.look(key: nil, now: now); eq("CP22 Dane z auta", pl.dataRows(j.o.trip, soc: polaczone.soc, readAt: polaczone.readAt, why: polaczone.why, now: now).map(\.detail), ["Apple jej nie udostępnia", "55 % · 1 min temu", "teraz 80 % · wyliczona z jazdy"])
eq("CP22 Dane z auta bez połączenia", pl.dataRows(nil, soc: nil, readAt: 0, why: "linkOff", now: now).map(\.detail), ["Apple jej nie udostępnia", "na koncie nie ma połączonego auta"]); eq("CP22 jeszcze pytamy", pl.dataRows(nil, soc: nil, readAt: 0, why: nil, now: now)[1].detail, "…")
for l in CarStrings.languages where l != "pl" { for k in ["avCap", "avLow", "avHeat", "heat", "low", "est", "optSub", "notGiven", "goalUnsaved"] { check("CP22 \(l) \(k)", CarText(l).s(k) != pl.s(k)) } }
for l in CarStrings.languages { for k in CarStrings.all.keys where k != "tripSub" { check("CP22 \(l) \(k) nie każe sięgać po telefon", !["phone", "telefon", "телефон", "téléphone", "handy"].contains { CarText(l).s(k).lowercased().contains($0) }, CarText(l).s(k)) } }

// ---------------- CP23: zmiany z Android Auto 1.1.9 (jak AA88–AA91) ----------------
eq("CP23 moc pod ceną", pl.pinSub(ionity, std), "150 kW"); eq("CP23 bez ceny moc tylko raz", pl.pinSub(states[2].0, std), nil)
func konto(_ ceny: [String: Any], _ podatek: [String: Any]? = nil, _ zmien: [String: Any] = [:], brutto: Bool? = nil) -> [String: Any] {
    var u: [String: Any] = ["prices": ceny]; if let podatek { u["tax"] = podatek }; if let brutto { u["gross"] = brutto }
    return ["loginEnabled": true, "guest": false, "access": ["active": true], "settings": u].merging(zmien) { $1 }
}
func cena(_ me: [String: Any]?, _ kursy: [String: Any]? = nil) -> CarPrice? { CarPrice.account(me, kursy).flatMap { CarPrice.parse(json(["price": $0])) } }
let odl = cena(konto(["kind": "charger", "afterTax": true], ["mode": "mixed", "vatPayer": true, "incomeTaxPercent": 19, "country": "PL"]))!
eq("CP23 po odliczeniach z konta", pl.nearbyLines(ionity, odl).0, "2,17 zł/kWh · 2,4 km"); eq("CP23 pytanie do serwera", odl.query, "&tax=mixed&taxPit=19.0")
let kursy: [String: Any] = ["rates": ["PLN": 1, "EUR": 4.25]], euro = cena(konto(["currency": "EUR"], brutto: false), kursy)!
eq("CP23 netto w euro", pl.nearbyLines(ionity, euro).0, "0,53 €/kWh · 2,4 km"); eq("CP23 euro do serwera", euro.query, "&gross=false&rate=4.25")
let bezPrawa: [String: Any] = konto(["kind": "real", "afterTax": true], ["mode": "business", "incomeTaxPercent": 19], ["access": ["active": false]])
eq("CP23 konto bez prawa do odliczeń", cena(bezPrawa), std); eq("CP23 brutto bez dopisków", std.query, "")
let prawo = cena(bezPrawa.merging(["features": ["tax": ["allowed": true], "real-price": ["allowed": true]]]) { $1 })!
check("CP23 prawo z funkcji konta", prawo.tax && prawo.real && prawo.vatShare == 1 && prawo.query == "&priceKind=real&tax=business&taxPit=19.0")
let niemcy = cena(konto(["afterTax": true], ["mode": "mixed", "vatPayer": false, "country": "de"]))!
check("CP23 rozliczenie w Niemczech", niemcy.vatShare == 1 && niemcy.netCostIn.isEmpty && niemcy.query == "&tax=mixed&taxVat=false&taxCountry=DE")
check("CP23 Polska: VAT z zagranicy", odl.netCostIn.contains("DE") && !odl.netCostIn.contains("PL") && odl.netCostIn.count == 26)
check("CP23 nie wiemy: zostaje poprzedni sposób", cena(["guest": true, "settings": [:] as [String: Any]]) == nil && cena(nil) == nil && cena(konto(["currency": "EUR"])) == nil && cena(konto(["currency": "EUR"]), ["rates": ["PLN": 1]]) == nil)
check("CP23 prawdziwe konto", cena(me) != nil)
// cena realna postoju = koszt ładowania na 1 kWh w baterii
var realna = CarPrice(); realna.real = true
let postojReal = plan([:], realna).variants[0]!.stops[0]
let postojJson = (planJson["variants"] as! [[String: Any]]).flatMap { $0["stops"] as! [[String: Any]] }.first { $0["name"] as? String == postojReal.name }!
if let k = CarJson.num(postojJson, "costGross"), let w = CarJson.num(postojJson, "batteryKwh") {
    eq("CP23 cena realna postoju", postojReal.price, pl.perKwh(CarPrice.round2(CarPrice.round2(k) / w), "zł"))
} else { check("CP23 dane do ceny realnej", false) }
var zMoca = CarTrip.Stop(); eq("CP23 moc nieznana", pl.kw(zMoca, nil), nil); eq("CP23 moc ze stacji", pl.kw(zMoca, ionity), "150 kW"); zMoca.kw = 299.6; eq("CP23 moc z planu", pl.kw(zMoca, ionity), "300 kW")
// AA88: nowa trasa w trakcie jazdy – grzanie raz na postój, „Za 5 kilometrów” i „Za kilometr” bez powtórki przy tej samej ładowarce
func zimna(_ id: Int, _ nazwa: String) -> CarOwnTrip { prostaDroga(s7.merging(["car": "BYD Sealion 7"]) { $1 }, minTemp: 2) { $0.kw = 150; $0.id = id; $0.name = nazwa } }
for (km, inna, grzej, piec, jeden) in [(150.0, false, 1, 1, 1), (150, true, 1, 1, 1), (176, false, 1, 1, 1), (176, true, 1, 2, 1), (179, false, 1, 1, 1), (120, false, 1, 1, 1)] {
    var jazda = Jazda(zimna(5, "Alfa")), v = CarVoice(), mowi: [String] = [], nr = 1
    for k in stride(from: 0.0, through: 179.5, by: 0.5) {
        jazda.t += 20_000; jazda.gps(50 + k * kmDeg, 19, 90); jazda.o.trip.at = jazda.t
        mowi += v.at(jazda.o.trip, trip: nr, pl, kmh: 90, now: jazda.t); if let g = jazda.grzej() { mowi.append(g) }
        if k == km {
            var o = zimna(inna ? 6 : 5, inna ? "Beta" : "Alfa"); o.pos = k; CarBattery.carryHeat(jazda.o.trip, &o.trip, at: jazda.t)
            let t = jazda.t; jazda = Jazda(o); jazda.t = t; nr += 1
        }
    }
    eq("CP23 zmiana trasy \(km) \(inna)", ["Włącz grzanie baterii", "Za 5 kilometrów", "Za kilometr"].map { x in mowi.filter { $0.contains(x) }.count }, [grzej, piec, jeden])
}
for (minut, grzanie) in [(1.0, 6), (10, nil as Int?)] { // zmiana w czasie ładowania: następny postój dostaje własne przypomnienie
    var a = zimna(5, "Alfa").trip, b = zimna(6, "Beta").trip
    a.heatId = 5; a.stops[0].here = true; a.stops[0].since = 1000; a.at = 1000
    CarBattery.carryHeat(a, &b, at: 1000 + minut * 60_000); eq("CP23 ładowanie \(minut)", b.heatId, grzanie)
}
var stara = zimna(5, "Alfa").trip, nowa = stara; stara.heatId = 5; stara.at = 1000
CarBattery.carryHeat(stara, &nowa, at: 1000 + 3_600_000); eq("CP23 porzucona trasa", nowa.heatId, nil); CarBattery.carryHeat(stara, &nowa, at: 61_000); eq("CP23 ta sama jazda", nowa.heatId, 5)

// ---------------- CP24: zmiany z aplikacji od razu w aucie (Android Auto 1.1.10–1.1.11, jak AA96–AA107) ----------------
// AA96: filtry mapy ustawione w aplikacji; pytanie do serwera ma te same pola co w Android Auto
var f24 = CarFilters()
check("CP24 pierwszy filtr z konta", f24.account(["minKw": 50, "current": "", "sort": "distance"]) && f24.power == 50 && f24.plugs == CarFilters.dc && !f24.narrowed && !f24.phone.any)
let pelny: [String: Any] = ["minKw": 200, "current": "dc", "ccs2": true, "availableOnly": true, "open24h": true, "operator": " Orlen & Co ", "maxPrice": 2.5, "maxSessionCost": 100, "sort": "price"]
check("CP24 pełny filtr", f24.account(pelny) && f24.power == 200 && f24.onlyFree && f24.order == "price")
eq("CP24 pytanie do serwera", f24.plugs + f24.rest, "&current=dc&connectors=ccs2&open24h=true&operator=Orlen%20%26%20Co&maxPrice=2.5&maxSessionCost=100.0")
eq("CP24 wiersz w Filtrach", nb(pl.phoneFilters(f24.phone, std)), "CCS2 · Orlen & Co · 24/7 · do 2,50 zł/kWh · 10→80 %: do 100 zł"); eq("CP24 w euro", nb(pl.phoneFilters(f24.phone, eur)).contains("do 2,50 €/kWh"), true)
eq("CP24 moc spoza listy auta", f24.powerChoices, [0, 50, 100, 150, 200, 250]); eq("CP24 tytuł", pl.listTitle(.near, f24, shownKm: 30), "Najtańsze · 30 km · od 200 kW · wolne")
eq("CP24 zapis i odczyt", CarFilters(f24.saved, phone: pelny), f24); eq("CP24 zapis sprzed przełącznika", CarFilters("50|150|price|true").phoneOn, true)
f24.phoneOn = false; check("CP24 wyłączone w aucie", f24.plugs == CarFilters.dc && f24.rest.isEmpty && !f24.narrowed && f24.phone.any); eq("CP24 wyłączone po zapisie", CarFilters(f24.saved, phone: pelny), f24)
check("CP24 ruszone w aplikacji: znowu działają", f24.account(["minKw": NSNull(), "chademo": true, "sort": "time"]) && f24.phoneOn && f24.order == "power" && f24.power == 0 && !f24.onlyFree && pl.phoneFilters(f24.phone, std) == "CHAdeMO")
// AA98: wygrywa ostatnia zmiana danego filtra
f24 = CarFilters(); _ = f24.account(["minKw": 50]); f24.power = 150; f24.order = "price"; f24.radius = 50
check("CP24 to samo z konta nie cofa auta", !f24.account(["minKw": 50]) && f24.power == 150)
check("CP24 tylko zmienione pole", f24.account(["minKw": 50, "availableOnly": true]) && f24.power == 150 && f24.order == "price" && f24.onlyFree && f24.radius == 50)
check("CP24 moc ruszona w aplikacji", f24.account(["minKw": 100, "availableOnly": true]) && f24.power == 100)
for (filtr, plugs) in [(["current": "ac"], "&current=ac"), (["type2": true], "&current=ac&connectors=type2"), (["type2": true, "ccs2": true, "withCable": true], "&current=dc&connectors=ccs2&withCable=true"),
                       (["ccs2": true, "chademo": true], "&current=dc&connectors=ccs2,chademo"), (["type2": true, "current": "dc"], "&current=dc"), ([:], CarFilters.dc)] as [([String: Any], String)] {
    eq("CP24 złącza \(filtr)", CarFilters.Phone(filtr).plugs, plugs)
}
eq("CP24 bez filtrów", pl.phoneFilters(.init(), std), "brak"); eq("CP24 wolne z kablem", pl.phoneFilters(.init(["type2": true, "withCable": true]), std), "AC · Type 2 · z kablem")
check("CP24 śmieci z konta", CarFilters.Phone(["minKw": -5, "maxPrice": "x", "operator": 7, "sort": "?"]) == CarFilters.Phone())
var siec = CarFilters(); _ = siec.account(["operator": "Łąka"]); check("CP24 polskie litery w pytaniu", siec.rest.allSatisfy(\.isASCII), siec.rest)
eq("CP24 nic nie pasuje", CarList.problem(.near, code: 200, empty: true, allowed: true, siec), "nonePhone"); siec.phoneOn = false; eq("CP24 nic nie ma", CarList.problem(.near, code: 200, empty: true, allowed: true, siec), "none")
// AA106: tryb Smart
func konto24(_ s: [String: Any], smart: Bool = false) -> [String: Any] { ["smartDefault": smart, "settings": s] }
let pelnyOrlen: [String: Any] = ["minKw": 150, "operator": "Orlen", "sort": "price"]
var smart = CarFilters(); _ = smart.account(CarFilters.shown(konto24(["filter": pelnyOrlen]))!); check("CP24 Pełny", smart.power == 150 && smart.rest == "&operator=Orlen")
check("CP24 Smart bez filtrów", smart.account(CarFilters.shown(konto24(["filter": pelnyOrlen, "appMode": "smart"]))!) && smart.power == 50 && smart.rest.isEmpty && smart.order == "distance")
check("CP24 z powrotem Pełny", smart.account(CarFilters.shown(konto24(["filter": pelnyOrlen, "appMode": "full"]))!) && smart.power == 150 && smart.order == "price")
eq("CP24 domyślny tryb konta", [CarJson.num(CarFilters.shown(konto24(["filter": pelnyOrlen], smart: true))!, "minKw"), CarJson.num(CarFilters.shown(konto24(["filter": pelnyOrlen, "appMode": "full"], smart: true))!, "minKw")], [50, 150])
check("CP24 konto bez filtra i gość", CarFilters.shown(konto24([:])) == nil && CarFilters.shown([:]) == nil)
// AA99, AA105, AA107: co unieważnia ceny, a co policzoną trasę
func inne(_ zmien: (inout [String: Any]) -> Void) -> [String: Any] { var m = me, s = me["settings"] as! [String: Any]; zmien(&s); m["settings"] = s; return m }
for (co, m, ceny, trasa) in [("nic", me, false, false), ("filtr", inne { $0["filter"] = pelnyOrlen }, false, false), ("abonament", inne { $0["subscriptions"] = [["operator": "Ionity"]] }, true, true),
        ("auto", inne { $0["activeVehicle"] = "id4" }, true, true), ("prędkość", inne { var p = $0["planner"] as! [String: Any]; p["highwaySpeedKmh"] = 110; $0["planner"] = p }, false, true)] {
    var k = CarAccount(); let raz = k.read(me), dwa = k.read(m), trzy = k.read(m)
    check("CP24 konto: \(co)", !raz.prices && !raz.plan && dwa.prices == ceny && dwa.plan == trasa && !trzy.prices && !trzy.plan, "\(dwa)")
}
var k24 = CarAccount(), opcje = CarOptions(); _ = k24.read(me); let przyczepa = opcje.setLoad(me, roof: false, trailer: "caravan"); check("CP24 przyczepa", k24.read(przyczepa).plan)
_ = k24.read(me); k24.saved(); let poSwoim = k24.read(przyczepa); check("CP24 zapis z auta to nie zmiana z aplikacji", !poSwoim.plan && !poSwoim.prices)

for l in CarStrings.languages { for p in ["none", "noneFilters", "nonePhone"] { let t = CarText(l).problemTitle(p); check("CP24 \(l) \(p) mieści się w tytule", t.count <= 23, t) } }
eq("CP24 tytuł pustej listy", pl.problemTitle("nonePhone"), "Filtry: brak ładowarek")

// ---------------- CP25: krótsze wiersze tras (Android Auto 1.1.16) ----------------
eq("CP25 polska odmiana", [1, 2, 4, 5, 12, 22, 25].map(pl.halts), ["1 postój", "2 postoje", "4 postoje", "5 postojów", "12 postojów", "22 postoje", "25 postojów"])
eq("CP25 ukraińska odmiana", [1, 3, 5, 21].map(CarText("uk").halts), ["1 зупинка", "3 зупинки", "5 зупинок", "21 зупинка"]); eq("CP25 bez „few”", [1, 2, 5].map(CarText("en").halts), ["1 stop", "2 stops", "5 stops"])
for l in CarStrings.languages { // najdłuższa rozsądna trasa mieści się w jednej linijce małego ekranu
    let x = CarText(l); var dlugi = cheap; dlugi.total = 12 * 60 + 48; dlugi.arrivalSoc = 34
    let w = x.planRows(CarPlan(variants: [dlugi, nil, nil]), busy: false, error: nil, std)[0]; check("CP25 \(l) mieści się", w.detail.count <= CarText.lineChars + 2, "\(w.detail.count) \(w.detail)")
    check("CP25 \(l) procent na mecie", w.detail.contains("34 %") && !w.title.contains("0 "), w.title)
}

print("Testy CarPlay: \(ok) dobrze, \(bad) źle")
exit(bad == 0 ? 0 : 1)
