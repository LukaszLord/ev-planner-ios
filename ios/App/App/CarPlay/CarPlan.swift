// EV Planner – CarPlay: „Wyznacz trasę” z auta (jak w Android Auto 1.1.2: RoutePlan.java, RouteProgress.java, PlanScreen.java).
// Pytanie idzie do tego samego planera co w telefonie (POST /api/planner/route) z ustawieniami planera z konta, a odpowiedź
// zamienia się na trzy warianty do pokazania i na dane jazdy, którą dalej prowadzi GPS (CarOwnTrip).
// Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarPlan {
    /// Bateria na start: ile i skąd (live = odczyt z auta, a nie ostatnio wpisany procent).
    struct Battery: Equatable {
        var soc: Double, live: Bool
        /// − 5 % / + 5 %, do pełnych piątek, w granicach 5–100.
        func changed(up: Bool) -> Battery {
            Battery(soc: max(5, min(100, CarOptions.five(soc, up: up))), live: false)
        }
    }

    /// Jeden wariant trasy.
    struct Variant {
        var ok = false, traffic = false
        var error: String?, note: String?
        var km = 0.0, total = 0.0, charge = 0.0, arrivalSoc = 0.0
        var arrival = 0.0            // ms od 1970
        var cost: Double?            // w walucie z ustawień
        var about = false            // cena któregoś postoju nieznana, więc koszt to szacunek planera („~”, jak w telefonie)
        var start: Double?, minTemp: Double? // bateria na start, z którą liczył planer; najniższa temperatura na trasie
        var trip: CarOwnTrip?        // jazda tym wariantem, gotowa do startu
        var stops: [CarTrip.Stop] { trip?.trip.stops ?? [] }
    }

    /// Rodzaje w kolejności wierszy na ekranie i ich tytuły (CarStrings).
    static let kinds = ["cheapest", "fastest", "other"]
    static let names = ["planCheapest", "planFastest", "planOther"]

    var variants: [Variant?] = [nil, nil, nil]
    var locked = [false, false, false]
    var maxKmh: Double?              // z przyczepą: najwyższa prędkość, z którą liczył planer

    // ---------------- konto (GET /api/me, GET /api/me/car-link) ----------------

    static func settings(_ me: [String: Any]) -> [String: Any] { me["settings"] as? [String: Any] ?? [:] }
    static func planner(_ me: [String: Any]) -> [String: Any] { settings(me)["planner"] as? [String: Any] ?? [:] }

    /// Ostatnie cele z planera (te same co „Tam, gdzie ostatnio” w telefonie).
    static func recent(_ me: [String: Any]) -> [CarSpot] { CarSpot.parse(settings(me)["recent"] as? [[String: Any]] ?? []) }
    static func hasCar(_ me: [String: Any]) -> Bool { settings(me)["vehicle"] is [String: Any] }

    /// Połączone auto z odczytem do 3 godzin (jak na stronie), inaczej procent ostatnio wpisany w planerze.
    static func battery(_ me: [String: Any], link: [String: Any]?, now: Double) -> Battery {
        func clamp(_ v: Double) -> Double { max(5, min(100, v.rounded())) }
        if let l = link?["link"] as? [String: Any], CarJson.str(l, "status") == "active", let soc = CarJson.num(l, "soc"),
           now - ms(CarJson.str(l, "readAt")) < 180 * 60_000 { return Battery(soc: clamp(soc), live: true) }
        return Battery(soc: clamp(CarJson.num(planner(me), "startSoc") ?? 80), live: false)
    }

    // ---------------- pytanie ----------------

    /// Pola przepisywane wprost z ustawień planera. Nowe ustawienie planera trzeba dopisać i tu, i w RoutePlan.java,
    /// inaczej auto policzy inaczej niż telefon.
    private static let same = ["targetSoc", "reserveSoc", "maxChargeSoc", "highwaySpeedKmh", "consumptionAdjustPercent", "minKw", "chargers",
                               "maxPricePerKwh", "avoidTolls", "avoidFerries", "includeMissing"]

    static func request(_ me: [String: Any], _ price: CarPrice, lat: Double, lon: Double, to: CarSpot, soc: Double) -> [String: Any] {
        let p = planner(me)
        var r: [String: Any] = ["fromLat": lat, "fromLon": lon, "toLat": to.lat, "toLon": to.lon, "startSoc": soc, "serverRoads": true, "minKw": 50]
        for k in same { if let v = p[k] { r[k] = v } }
        r["traffic"] = !CarJson.flag(p, "ignoreTraffic")
        // limit ceny porównujemy z taką samą kwotą, jaką kierowca widzi (brutto, netto albo po odliczeniach)
        r["maxPriceIsGross"] = price.gross
        if price.tax {
            r["maxPriceTax"] = price.taxMode; r["maxPriceTaxVat"] = price.vatPayer; r["maxPriceTaxPit"] = price.incomeRate
            if let c = price.taxCountry { r["maxPriceTaxCountry"] = c }
        }
        let ops = p["operators"] as? [[String: Any]] ?? []
        let good = ops.filter { !CarJson.flag($0, "exclude") }.compactMap { CarJson.str($0, "key") }
        r["preferredOperators"] = good
        r["excludedOperators"] = ops.filter { CarJson.flag($0, "exclude") }.compactMap { CarJson.str($0, "key") }
        r["onlyPreferred"] = CarJson.flag(p, "onlyPreferred") && !good.isEmpty
        // przyczepa i bagażnik należą do wybranego auta
        r["roofBox"] = CarOptions.roof(me)
        if let t = CarOptions.trailer(me) { r["trailer"] = t }
        return r
    }

    /// Z czego liczyć baterię w jeździe (CarBattery); te same liczby, które planer podaje jeździe w telefonie. o = odpowiedź planera.
    static func energy(_ me: [String: Any], request r: [String: Any], _ o: [String: Any]) -> [String: Any] {
        let top = CarJson.num(r, "highwaySpeedKmh") ?? 130
        var e: [String: Any] = ["reserveSoc": CarJson.num(r, "reserveSoc") ?? 10, "topKmh": min(top, maxKmh(o) ?? top)]
        e["speedCurve"] = o["speedCurve"]; e["carKey"] = CarJson.str(settings(me), "activeVehicle")
        e["car"] = (o["vehicle"] as? [String: Any]).flatMap { CarJson.str($0, "name") }
        return e
    }
    private static func maxKmh(_ o: [String: Any]) -> Double? { (o["adjust"] as? [String: Any]).flatMap { CarJson.num($0, "maxSpeedKmh") } }

    /// Dlaczego nie ma wariantów. Przy 402 bez słowa o zakupie.
    static func problem(code: Int, error: String?, _ x: CarText) -> String {
        switch code {
        case 401, 403: return x.s("login")
        case 402: return x.s("planLocked")
        case 0: return x.s("noNet")
        default: return error ?? x.s("planFailed")
        }
    }

    // ---------------- odpowiedź ----------------

    /// nil = to nie jest odpowiedź planera. energy = wynik energy(…), soc = bateria na start pokazana na ekranie.
    static func parse(_ o: [String: Any], _ price: CarPrice, _ x: CarText, to: CarSpot, now: Double, energy: [String: Any] = [:], soc: Double? = nil) -> CarPlan? {
        guard let vs = o["variants"] as? [[String: Any]] else { return nil }
        let traffic = (o["traffic"] as? [String: Any]).flatMap { CarJson.str($0, "state") } == "on"
        let lock = o["lockedKinds"] as? [String] ?? []
        var r = CarPlan()
        r.maxKmh = maxKmh(o)
        for (k, kind) in kinds.enumerated() {
            r.locked[k] = lock.contains(kind)
            r.variants[k] = vs.first { ($0["kinds"] as? [String] ?? []).contains(kind) }.map {
                var v = variant($0, price, x, to, traffic, now)
                v.trip?.prepare(start: soc ?? v.start, CarEnergy(energy, minTemp: v.minTemp))
                return v
            }
        }
        return r
    }

    /// Trasa wyznaczona w planerze w telefonie i wysłana do auta jednym stuknięciem (wtyczka EvCar.sendRoute):
    /// { variant (dokładnie taki, jak oddaje serwer), to, toLat, toLon, traffic, price (jak w CarTrip), battery (zob. CarEnergy) }.
    /// Od tej chwili to zwykła trasa wyznaczona w aucie. nil = złe dane albo wariant, którego nie da się przejechać.
    static func sent(_ json: String, _ price: CarPrice, _ x: CarText, now: Double) -> CarOwnTrip? {
        guard let o = CarJson.object(json), let j = o["variant"] as? [String: Any], let name = CarJson.str(o, "to"),
              let lat = CarJson.num(o, "toLat"), let lon = CarJson.num(o, "toLon") else { return nil }
        let v = variant(j, CarPrice.parse(json) ?? price, x, CarSpot(name: name, detail: "", lat: lat, lon: lon), CarJson.flag(o, "traffic"), now)
        guard var t = v.trip else { return nil }
        t.prepare(start: v.start, CarEnergy(o["battery"] as? [String: Any] ?? [:], minTemp: v.minTemp))
        t.trip.arrival = now + v.total * 60_000 // wyjazd = teraz, także gdy plan był na później albo to zapisana trasa sprzed tygodnia
        return t
    }

    private static func variant(_ v: [String: Any], _ price: CarPrice, _ x: CarText, _ to: CarSpot, _ traffic: Bool, _ now: Double) -> Variant {
        var r = Variant()
        r.ok = CarJson.flag(v, "ok"); r.error = CarJson.str(v, "error"); r.traffic = traffic
        r.note = ["warning", "firstLegNote", "targetNote"].lazy.compactMap { CarJson.str(v, $0) }.first
        r.km = CarJson.num(v, "distanceKm") ?? 0; r.total = CarJson.num(v, "totalMinutes") ?? 0
        r.charge = CarJson.num(v, "chargeMinutes") ?? 0; r.arrivalSoc = CarJson.num(v, "arrivalSoc") ?? 0; r.arrival = ms(CarJson.str(v, "arriveAt"))
        r.start = CarJson.num(v, "startSoc"); r.minTemp = (v["weather"] as? [String: Any]).flatMap { CarJson.num($0, "minTempC") }
        let road = thin((v["geometry"] as? [[NSNumber]] ?? []).filter { $0.count > 1 }.map { [$0[0].doubleValue, $0[1].doubleValue] })
        guard r.ok, road.count > 1 else { r.ok = false; return r }
        let driving = CarJson.num(v, "driveMinutes") ?? 0
        var t = CarTrip(), along: [Double] = [], drive: [Double] = [], charged = 0.0, sum = 0.0, known = true
        for s in v["stops"] as? [[String: Any]] ?? [] {
            guard let name = CarJson.str(s, "name"), let lat = CarJson.num(s, "lat"), let lon = CarJson.num(s, "lon") else { continue }
            let cc = CarJson.str(s, "country"), has = s["priceKnown"] is NSNumber ? CarJson.flag(s, "priceKnown") : true
            let cost = price.pick(CarJson.num(s, "costNet"), CarJson.num(s, "costGross"), cc) // bez ceny: szacunek planera
            var kwh = has ? price.pick(CarJson.num(s, "pricePerKwhNet"), CarJson.num(s, "pricePerKwhGross"), cc) : nil
            if let cost { sum += cost } else { known = false }
            if !has { r.about = true }
            // jak PriceView.StopPrice w telefonie: „cena realna” = cały koszt postoju na 1 kWh, który trafi do baterii
            if kwh != nil, price.real, let cost, let into = CarJson.num(s, "batteryKwh"), into > 0 { kwh = CarPrice.round2(cost / into) }
            var p = CarTrip.Stop()
            p.id = CarJson.int(s, "stationId") ?? 0; p.name = name; p.lat = lat; p.lon = lon
            p.km = CarJson.num(s, "alongKm")
            let min = Swift.max(0, (ms(CarJson.str(s, "arriveAt")) - r.arrival) / 60_000 + r.total) // od wyjazdu, razem z wcześniejszym ładowaniem
            p.min = min
            p.socIn = CarJson.num(s, "arriveSoc"); p.socOut = CarJson.num(s, "departSoc"); p.chargeMin = CarJson.num(s, "chargeMinutes")
            p.cost = cost.map { (has ? "" : "~") + x.money0($0, price.sym) }; p.price = kwh.map { x.perKwh($0, price.sym) }
            p.kw = CarJson.num(s, "powerKw"); p.ac = CarJson.flag(s, "isAc")
            if let all = CarJson.int(s, "totalPoints"), all > 0 { p.free = CarJson.int(s, "availablePoints") ?? 0; p.all = all }
            t.stops.append(p); along.append(p.km ?? 0); drive.append(Swift.min(driving, Swift.max(0, min - charged)))
            charged += p.chargeMin ?? 0
        }
        r.cost = known ? sum : nil
        t.at = now; t.active = true; t.own = true; t.to = to.name; t.toLat = to.lat; t.toLon = to.lon
        t.left = r.km; t.arrival = r.arrival; t.arrivalSoc = r.arrivalSoc
        if known && !t.stops.isEmpty { t.total = (r.about ? "~" : "") + x.money0(sum, price.sym) }
        r.trip = CarOwnTrip(trip: t, road: road, along: along, drive: drive, km: r.km, driving: driving)
        return r
    }

    /// Droga co najmniej co 80 m i do 3000 punktów: telefon przelicza ją przy każdej zmianie pozycji.
    static func thin(_ g: [[Double]]) -> [[Double]] {
        var gap = 0.08
        while true {
            var r: [[Double]] = []
            for (i, p) in g.enumerated() {
                if let l = r.last, i < g.count - 1, CarOwnTrip.flatKm(l, p) < gap { continue }
                r.append(p)
            }
            if r.count <= 3000 { return r }
            gap *= 1.5
        }
    }

    /// Czas z serwera w ms od 1970; 0 = brak.
    static func ms(_ iso: String?) -> Double { (CarStation.date(iso)?.timeIntervalSince1970 ?? 0) * 1000 }
}

/// Jazda trasą wyznaczoną w aucie: z pozycji GPS dopisuje, ile zostało do postojów i mety. (Jazdę z telefonu liczy strona).
struct CarOwnTrip: Codable {
    var trip: CarTrip
    let road: [[Double]]     // cała droga: [szerokość, długość]
    let along: [Double]      // km drogi, na których są kolejne postoje
    let drive: [Double]      // minuty samej jazdy od startu do kolejnych postojów, z planera
    let km: Double           // długość z planera
    let driving: Double      // minuty samej jazdy do mety
    var pos = 0.0            // przejechane km
    var away = 0.0           // jak daleko od drogi jest auto (km)
    var bat: CarEnergy?      // z czego liczyć baterię w jeździe

    /// Dalej od drogi niż tyle km = auto jedzie inaczej: liczby zostają, a po 3 min ekran sam pisze, sprzed ilu minut są.
    private static let offKm = 3.0
    /// Postój jest za autem, gdy minęło go o tyle km (ładowarka bywa kawałek od drogi).
    private static let passedKm = 1.0
    private static let thereKm = 0.3

    init(trip: CarTrip, road: [[Double]], along: [Double], drive: [Double], km: Double, driving: Double) {
        self.trip = trip; self.road = road; self.along = along; self.drive = drive; self.km = km; self.driving = driving
    }

    /// true = coś się zmieniło i trzeba pokazać.
    mutating func advance(_ lat: Double, _ lon: Double, now: Double) -> Bool {
        guard road.count > 1 else { return false }
        var cum = [0.0]
        for i in 1..<road.count { cum.append(cum[i - 1] + CarOwnTrip.flatKm(road[i - 1], road[i])) }
        let scale = cum.last! > 0 ? km / cum.last! : 1, was = scale > 0 ? pos / scale : 0, me = [lat, lon]
        var best = Double.greatestFiniteMagnitude, at = 0.0, off = Double.greatestFiniteMagnitude
        for i in 0..<(road.count - 1) where cum[i + 1] >= was - 2 { // droga za autem: przy zawrotkach nie cofamy trasy
            let (d, part) = CarOwnTrip.nearest(me, road[i], road[i + 1])
            // odcinek dużo dalej musi być wyraźnie bliżej auta, inaczej droga tam i z powrotem przeskakiwałaby do przodu
            let score = d + max(0, cum[i] - was) * 0.002
            if score < best { best = score; off = d; at = cum[i] + part * (cum[i + 1] - cum[i]) }
        }
        for i in trip.stops.indices {
            trip.stops[i].here = !trip.stops[i].done && CarOwnTrip.flatKm(me, [trip.stops[i].lat, trip.stops[i].lon]) < CarOwnTrip.thereKm
        }
        away = trip.stops.contains(where: \.here) ? 0 : off
        if off > CarOwnTrip.offKm && !trip.stops.contains(where: \.here) { return false }
        pos = at * scale
        let now0 = minutes(pos)
        var wait = 0.0
        for i in trip.stops.indices {
            let left = max(0, along[i] - pos)
            if !trip.stops[i].here && pos > along[i] + CarOwnTrip.passedKm { trip.stops[i].done = true }
            if trip.stops[i].done { continue }
            trip.stops[i].km = left; trip.stops[i].min = max(0, minutes(along[i]) - now0) + wait
            wait += trip.stops[i].chargeMin ?? 0
        }
        let left = max(0, km - pos)
        trip.left = left; trip.lat = lat; trip.lon = lon; trip.at = now
        trip.arrival = now + (max(0, driving - now0) + wait) * 60_000
        if let la = trip.toLat, let lo = trip.toLon, CarOwnTrip.flatKm(me, [la, lo]) < CarOwnTrip.thereKm { trip.active = false } // meta
        return true
    }

    /// Minuty samej jazdy od startu do danego kilometra, według czasów z planera na każdym odcinku: miasto jedzie się wolniej
    /// niż autostradę, więc średnia z całej trasy myliła (test Android Auto w aucie 27.12: 27 zamiast ok. 45 min do postoju).
    func minutes(_ at: Double) -> Double {
        var k0 = 0.0, m0 = 0.0
        for (k, m) in zip(along + [km], drive + [driving]) {
            if at <= k { return k <= k0 ? m : m0 + (m - m0) * max(0, at - k0) / (k - k0) }
            k0 = k; m0 = m
        }
        return driving
    }

    /// Odległość w km na małych odcinkach (płaska Ziemia wystarcza i liczy się szybciej).
    static func flatKm(_ a: [Double], _ b: [Double]) -> Double {
        let x = (b[1] - a[1]) * cos((a[0] + b[0]) / 2 * .pi / 180), y = b[0] - a[0]
        return (x * x + y * y).squareRoot() * 111.195
    }
    /// (odległość w km, ułamek odcinka) od punktu do odcinka drogi.
    private static func nearest(_ m: [Double], _ a: [Double], _ b: [Double]) -> (Double, Double) {
        let c = cos(m[0] * .pi / 180), bx = (b[1] - a[1]) * c, by = b[0] - a[0], mx = (m[1] - a[1]) * c, my = m[0] - a[0], d = bx * bx + by * by
        let t = d == 0 ? 0 : max(0, min(1, (mx * bx + my * by) / d))
        return (((mx - t * bx) * (mx - t * bx) + (my - t * by) * (my - t * by)).squareRoot() * 111.195, t)
    }
}

/// Teksty ekranów planu.
extension CarText {
    /// Wiersz wariantu; variant = numer wariantu, który można otworzyć.
    /// more = całe zdanie, gdy w wierszu mieści się tylko jego początek (stuknięcie je pokazuje).
    struct PlanRow: Equatable { let title: String, detail: String, variant: Int?, more: String? }

    /// „62 % (z auta)”, „62 %” albo „…”, gdy jeszcze nie wiadomo.
    func battery(_ b: CarPlan.Battery?) -> String { b.map { CarText.pct($0.soc) + ($0.live ? " " + s("fromCar") : "") } ?? "…" }
    func batteryLine(_ b: CarPlan.Battery?) -> String { CarText.join(battery(b), b == nil || b!.live ? nil : s("planCheck")) }

    /// Zawsze trzy wiersze: liczenie, wynik albo powód, dla którego wyniku nie ma. Pod tytułem CarPlay pokazuje tylko jedną linijkę
    /// (zdjęcie z 28.12), dlatego koszt i liczba postojów są w tytule.
    func planRows(_ plan: CarPlan?, busy: Bool, error: String?, _ price: CarPrice) -> [PlanRow] {
        var said: String?
        return CarPlan.names.enumerated().map { k, name in
            let v = busy ? nil : plan?.variants[k]
            if let v, v.ok {
                // jak w Android Auto 1.1.16: bateria na mecie od razu na liście, a „bez ładowania” zamiast „postoje: 0”; kilometry są na karcie wariantu
                return PlanRow(title: CarText.join(s(name), v.stops.isEmpty ? s("planFree") : planCost(v, price), v.stops.isEmpty ? nil : halts(v.stops.count)),
                               detail: CarText.join(min(v.total), CarText.clock(v.arrival), s("planGoal", CarText.pct(v.arrivalSoc))), variant: k, more: nil)
            }
            let why = busy ? s("planBusy") : error ?? (v != nil ? v!.error ?? s("planFailed") : s(plan?.locked[k] == true ? "planLocked" : "planNone"))
            defer { said = why }
            if !busy && why == said { return PlanRow(title: s(name), detail: "–", variant: nil, more: nil) } // ten sam powód wystarczy przeczytać raz
            let start = CarText.split(why).components(separatedBy: "\n")[0]
            return PlanRow(title: s(name), detail: start, variant: nil, more: why.count > CarText.lineChars ? why : nil)
        }
    }

    /// Tyle znaków mieści na pewno linijka pod tytułem na małym ekranie CarPlay (800 × 480).
    static let lineChars = 32

    /// Koszt ładowań w trasie; nil = nie ma ładowań.
    private func planCost(_ v: CarPlan.Variant, _ p: CarPrice) -> String? {
        v.stops.isEmpty ? nil : v.cost.map { (v.about ? "~" : "") + money0($0, p.sym) } ?? s("noPrice")
    }

    /// Tyle postojów wypisuje karta wariantu (szablon Apple mieści 10 wierszy).
    static let planStops = 5

    /// Karta wariantu: czas, koszt ładowań, kolejne postoje i bateria na mecie.
    func variantRows(_ v: CarPlan.Variant, _ p: CarPrice, live: [Int: CarStation]) -> [Row] {
        var r = [Row(title: s("planTime"), detail: CarText.join(min(v.total), s("arrival", CarText.clock(v.arrival)), km(v.km),
                                                               v.traffic ? s("planTraffic") + " © HERE" : nil)), // podpisu wymaga HERE
                 Row(title: s("charging"), detail: v.stops.isEmpty ? s("noMore") : CarText.join(planCost(v, p), min(v.charge)))]
        for (i, x) in v.stops.prefix(CarText.planStops).enumerated() {
            let (a, b) = stopLines(x, live[x.id])
            r.append(Row(title: "\(i + 1). \(x.name)", detail: CarText.join(a, b)))
        }
        if v.stops.count > CarText.planStops { r.append(Row(title: s("stops"), detail: "+\(v.stops.count - CarText.planStops)")) }
        r.append(Row(title: s("socThere"), detail: CarText.join(CarText.pct(v.arrivalSoc), v.note)))
        return r
    }

    /// Odmowa planera bywa długa: przed znakiem nowej linii samo „co jest nie tak”, po nim „co zrobić”. Kropka po skrócie zdania nie kończy.
    static func split(_ t: String) -> String {
        guard let r = t.range(of: "(?<!\\b(?:ul|al|pl|os|im|św|St|Str|ok|ca)\\.) (?<=\\. )(?=\\p{Lu})", options: .regularExpression) else { return t }
        return t.replacingCharacters(in: r, with: "\n")
    }
}
