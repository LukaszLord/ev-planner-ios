// EV Planner – CarPlay: bateria w jeździe trasą z ekranu auta (jak w Android Auto 1.1.7: DriveBattery.java). Dwa źródła:
//  • wyliczenie z przejechanych kilometrów, prędkości i krzywej zużycia auta – działa zawsze,
//  • odczyt „Połącz auto” z naszego serwera (CarLink.swift) – poprawia wyliczenie, gdy jest świeży.
// Samego auta przez CarPlay zapytać się nie da: Apple nie daje baterii aplikacjom tej kategorii.
//
// Wzory, progi i zdania są przepisane jeden do jednego z jazdy w telefonie (js/live.js: consume, carApply, carMeasure, forecastNext,
// lowRisk, speedCap, capFactor, announceProgress, heatRemind) i z DriveBattery.java. Zmiana tam = zmiana tutaj; zgodność liczb
// pilnuje test CP18 (bateria-live.json). Plik używa tylko Foundation.

import Foundation

/// Z czego liczyć baterię; część danych jazdy (CarOwnTrip).
struct CarEnergy: Codable {
    var reserve = 10.0, top = 130.0
    var curve: [[Double]]?                  // [km/h, zużycie]
    var carKey: String?, car: String?       // auto z konta i jego nazwa
    var minTemp: Double?                    // najniższa temperatura na trasie
    var legs: [[Double]] = []               // [od km, do km, bateria od, bateria do, km/h]

    /// o = { reserveSoc, topKmh, speedCurve, carKey, car }; brak pól (starsza strona) = wartości domyślne.
    init(_ o: [String: Any] = [:], minTemp: Double? = nil) {
        reserve = CarJson.num(o, "reserveSoc") ?? 10
        if let t = CarJson.num(o, "topKmh"), t >= 50 { top = t }
        let c = (o["speedCurve"] as? [[NSNumber]] ?? []).filter { $0.count > 1 }.map { [$0[0].doubleValue, $0[1].doubleValue] }.sorted { $0[0] < $1[0] }
        curve = c.count > 1 ? c : nil
        carKey = CarJson.str(o, "carKey"); car = CarJson.str(o, "car")
        self.minTemp = minTemp
    }
}

extension CarOwnTrip {
    /// Dopisuje do trasy to, z czego liczymy baterię; start = bateria na start z planera.
    mutating func prepare(start: Double?, _ e: CarEnergy) {
        var b = e, k0 = 0.0, m0 = 0.0, soc = start
        b.legs = []
        for i in 0...trip.stops.count {
            let s = i < trip.stops.count ? trip.stops[i] : nil
            let k = s == nil ? km : along[i], m = s == nil ? driving : drive[i], to = (s == nil ? trip.arrivalSoc : s!.socIn) ?? 0
            let d = max(0.1, k - k0), speed = m - m0 > 1 ? CarBattery.clamp(d / ((m - m0) / 60), 25, 150) : driving > 0 ? km / (driving / 60) : 90
            b.legs.append([k0, k, soc ?? to, to, speed])
            k0 = k; m0 = m; soc = s?.socOut
        }
        bat = b
        if let start { trip.soc = start; trip.socSrc = CarBattery.est }
    }
}

struct CarBattery {
    /// Skąd jest procent baterii.
    static let est = "est", link = "link"

    // te same liczby co w live.js
    static let liveMs = 10 * 60_000.0, maxMs = 20 * 60_000.0
    private static let windowKm = 25.0, ratioMinKm = 15.0, ratioCarErr = 1.0, ratioPrior = 2.0, ratioPartMin = 0.6, ratioPartMax = 1.6
    private static let carMinKm = 5.0, lowMargin = 2.0, lowGap = 3.0, lowMinKm = 10.0
    private static let capFastKmh = 80.0, capHighwayKmh = 105.0, capMinFast = 90.0, capMinSlow = 70.0, capStep = 10, capBelow = 5.0
    private static let capMinKm = 8.0, capMinShare = 0.4
    private static let againMs = 10 * 60_000.0
    // grzanie baterii: szybka ładowarka, chłód na trasie, auto z grzaniem włączanym ręcznie, od 30 do 10 minut przed postojem
    private static let heatKw = 50.0, heatTemp = 10.0, heatFromMin = 30.0, heatToMin = 10.0, heatHalfMin = 25.0, heatAfterKm = 1.0, heatCar = "byd"
    /// Dalej od drogi: auto jedzie inaczej, kilometry liczymy między pozycjami.
    private static let offKm = 0.3
    /// Tyle trzeba się ruszyć poza drogą; mniej to drganie GPS stojącego telefonu.
    private static let moveKm = 0.03
    /// Tak długi postój przy ładowarce to ładowanie.
    static let chargeMs = 3 * 60_000.0
    private static let stoppedKmh = 8.0

    /// Odcinek w oknie ostatnich kilometrów; car = zmierzony przez auto, est = wyliczony od ostatniego odczytu.
    private struct Part { var km, planned, actual: Double, car = false, est = false }
    /// Prognoza na najbliższy punkt: postój o numerze stop albo meta (stop = liczba postojów).
    struct Forecast { var stop = 0, soc = 0.0, planSoc = 0.0, riskSoc = 0.0, left = 0.0 }

    private var window: [Part] = [], speeds: [(km: Double, v: Double)] = []
    private var kmh = 0.0, along = 0.0, off = false
    private var last: [Double]?, lastAt = 0.0
    // odczyty z auta
    private var anchor: Double?, kmSince = 0.0, plannedSince = 0.0, applied = 0.0
    // co już powiedzieliśmy
    private var warnedLow: Double?, warnedCap: Int?, warnedBase: Double?
    private var heatToSay = false

    /// Nowa trasa albo ta sama po ponownym uruchomieniu aplikacji (okno ostatnich kilometrów zaczyna się wtedy od nowa).
    init(_ o: CarOwnTrip?) { along = o?.pos ?? 0 }

    // ---------------- jazda ----------------

    /// Nowa pozycja, po CarOwnTrip.advance (stąd pos i away); speed w km/h. true = zmieniło się coś, co widać na ekranie.
    mutating func moved(_ o: inout CarOwnTrip, _ lat: Double, _ lon: Double, speed: Double?, now: Double) -> Bool {
        guard let b = o.bat, o.trip.active else { return false }
        if let v = speed, v >= 0, v < 250 { kmh = kmh > 0 ? kmh * 0.6 + v * 0.4 : v }
        let me = [lat, lon], far = o.away > CarBattery.offKm
        var d = 0.0
        if far {
            if last == nil { last = me; lastAt = now }
            let x = CarOwnTrip.flatKm(last!, me)
            if x >= CarBattery.moveKm { d = x >= 30 ? x * 1.25 : x; last = me } // długa przerwa: droga jest dłuższa niż linia prosta
        } else {
            // po objeździe jego kilometry są już policzone, więc nie liczymy ominiętego kawałka drogi drugi raz
            if !off { d = max(0, o.pos - along) }
            along = max(along, o.pos); last = me
        }
        off = far
        let hours = lastAt == 0 ? 0 : (now - lastAt) / 3_600_000
        if d > 0 || !far { lastAt = now }
        var changed = charging(&o, speed, now) // najpierw odjazd z ładowarki, bo ta pozycja może być już kilka kilometrów dalej
        // skok GPS (ponad 200 km/h) się nie liczy; po dłuższej ciszy prędkość z tej chwili nic nie mówi o całym odcinku
        if d > 0, o.trip.soc != nil, d < 30 || hours == 0 || d <= 200 * hours { consume(&o, b, d, min(along, b.legs.last![1]), d > 2 ? 0 : kmh); changed = true }
        if heatNow(o) > 0, let id = o.trip.ahead.first?.id, o.trip.heatId != id { o.trip.heatId = id; heatToSay = true; changed = true }
        show(&o)
        return changed
    }

    private mutating func consume(_ o: inout CarOwnTrip, _ b: CarEnergy, _ km: Double, _ at: Double, _ v: Double) {
        let l = CarBattery.leg(b, at), planned = CarBattery.rate(l) * km, ref = max(l[4], b.top)
        var f = v > ref + 5 ? CarBattery.factor(b, v, ref) : 1
        // po radzie „nie przekraczaj” wolniejsza jazda daje oszczędność, inaczej prognoza nigdy by się nie poprawiła
        let base = warnedBase.map { min(ref, $0) } ?? 0
        if base > 0, v >= CarBattery.capMinSlow, v < base - 5 { f = CarBattery.factor(b, v, base) }
        o.trip.soc = CarBattery.clamp((o.trip.soc ?? 0) - planned * f, 0, 100)
        window.append(Part(km: km, planned: planned, actual: planned * f, est: anchor != nil))
        if anchor != nil { kmSince += km; plannedSince += planned }
        trim()
        if v > 0 {
            speeds.append((km, v))
            var sum = speeds.reduce(0) { $0 + $1.km }
            while sum > CarBattery.windowKm, speeds.count > 1 { sum -= speeds.removeFirst().km }
        }
    }
    private mutating func trim() {
        var sum = window.reduce(0) { $0 + $1.km }
        while sum > CarBattery.windowKm, window.count > 1 { sum -= window.removeFirst().km }
    }

    /// Postój przy ładowarce i odjazd: bateria z auta, a bez świeżego odczytu tyle, ile zakładał plan.
    private mutating func charging(_ o: inout CarOwnTrip, _ speed: Double?, _ now: Double) -> Bool {
        for i in o.trip.stops.indices {
            let s = o.trip.stops[i], since = s.since ?? 0
            if s.done && since == 0 { continue } // po ciszy GPS postój bywa już za autem, a ładowanie jeszcze niepoliczone
            if s.here && !s.done {
                let stands = (speed ?? 0) <= CarBattery.stoppedKmh
                if stands && since == 0 { o.trip.stops[i].since = now }
                if !stands && since > 0 && now - since < CarBattery.chargeMs { o.trip.stops[i].since = nil } // tylko przejazd obok albo światła
            } else if since > 0 {
                o.trip.stops[i].since = nil
                if now - since < CarBattery.chargeMs { continue }
                o.trip.stops[i].done = true
                let was = o.trip.soc, read = was != nil && applied >= since && now - applied <= CarBattery.liveMs
                if !read { o.trip.soc = max(was ?? 0, s.socOut ?? 0); o.trip.socSrc = CarBattery.est }
                window = []; anchor = read ? was : nil; kmSince = 0; plannedSince = 0
                warnedLow = nil; warnedCap = nil; warnedBase = nil
                return true
            }
        }
        return false
    }

    // ---------------- odczyty z auta ----------------

    /// Odczyt z auta; at = kiedy auto go podało. true = bateria została poprawiona.
    mutating func reading(_ o: inout CarOwnTrip, _ value: Double, at: Double, now: Double) -> Bool {
        guard o.bat != nil, o.trip.active, 0...100 ~= value, now - at <= CarBattery.maxMs, at > applied else { return false }
        if let a = anchor, value > a + 1 {
            window = []; hold(value) // ładowanie: zużycia z tego odcinka nie mierzymy
        } else if let a = anchor, kmSince >= CarBattery.carMinKm {
            window = window.filter { !$0.est } + [Part(km: kmSince, planned: plannedSince, actual: max(0, a - value), car: true)]
            trim(); hold(value)
        } else if anchor == nil { hold(value) }
        applied = at
        o.trip.soc = value; o.trip.socSrc = CarBattery.link; o.trip.socAt = at
        show(&o)
        return true
    }
    private mutating func hold(_ value: Double) {
        anchor = value; kmSince = 0; plannedSince = 0
        for i in window.indices { window[i].est = false } // odcinki sprzed kotwicy nie są już „od ostatniego odczytu”
    }

    // ---------------- prognoza i rada ----------------

    /// nil = nie znamy baterii.
    func forecast(_ o: CarOwnTrip) -> Forecast? {
        guard let b = o.bat, let soc = o.trip.soc else { return nil }
        var f = Forecast()
        f.stop = min(o.trip.stops.firstIndex { !$0.done } ?? o.trip.stops.count, b.legs.count - 1)
        let l = b.legs[f.stop]
        var planned = 0.0, actual = 0.0, km = 0.0, part = 0.0, car = false
        for x in window {
            planned += x.planned; actual += x.actual; km += x.km; car = car || x.car
            part += CarBattery.clamp(x.actual, x.planned * CarBattery.ratioPartMin, x.planned * CarBattery.ratioPartMax)
        }
        let err = car ? CarBattery.ratioCarErr : 0, act = part > planned ? max(planned, part - err) : min(planned, part + err)
        let known = km >= CarBattery.ratioMinKm && planned > 0.05
        let ratio = known ? CarBattery.clamp((act + CarBattery.ratioPrior) / (planned + CarBattery.ratioPrior), 0.6, 2) : 1
        let risk = known ? CarBattery.clamp(actual / planned, 0.6, 2) : 1
        f.planSoc = l[3]
        let need = max(0, CarBattery.plannedSoc(b, f.stop < o.trip.stops.count ? min(along, l[1] - 0.001) : along) - f.planSoc)
        f.riskSoc = soc - need * risk
        f.soc = f.riskSoc < b.reserve + CarBattery.lowMargin ? f.riskSoc : soc - need * ratio
        f.left = l[1] - along
        return f
    }

    static func risky(_ f: Forecast, _ b: CarEnergy) -> Bool { f.riskSoc < b.reserve + lowMargin && f.planSoc - f.riskSoc >= lowGap && f.left >= lowMinKm }

    /// Prognoza i rada do danych, które czytają ekrany.
    private func show(_ o: inout CarOwnTrip) {
        guard let b = o.bat, let f = forecast(o) else { return }
        let v = (max(0, f.soc) * 10).rounded() / 10
        if f.stop < o.trip.stops.count { o.trip.stops[f.stop].socIn = v } else { o.trip.arrivalSoc = v }
        o.trip.low = CarBattery.risky(f, b)
        o.trip.cap = o.trip.low ? cap(o, f) : nil
    }

    func cap(_ o: CarOwnTrip, _ f: Forecast) -> Int? {
        guard let b = o.bat, let soc = o.trip.soc, soc - f.riskSoc > 0.5 else { return nil }
        return speedCap(b, (soc - b.reserve - CarBattery.lowMargin) / (soc - f.riskSoc))
    }

    /// Prędkość, której nie przekraczać, żeby zużycie reszty drogi spadło do części f; nil = sensownej liczby nie ma.
    private func speedCap(_ b: CarEnergy, _ f: Double) -> Int? {
        guard let c = b.curve, f > 0, f < 1 else { return nil }
        let quick = speeds.filter { $0.v >= CarBattery.capFastKmh }
        let all = speeds.reduce(0) { $0 + $1.km }, fast = quick.reduce(0) { $0 + $1.km }
        guard fast >= CarBattery.capMinKm, fast / all >= CarBattery.capMinShare else { return nil }
        let now = fastSpeed, w = fast / all, g = (f - (1 - w)) / w
        guard g > 0 else { return nil }
        let want = CarBattery.at(c, now) * g
        return stride(from: ((now - CarBattery.capBelow) / 10).rounded(.down) * 10, through: now >= CarBattery.capHighwayKmh ? CarBattery.capMinFast : CarBattery.capMinSlow, by: -10)
            .first { CarBattery.at(c, $0) <= want }.map { Int($0) }
    }
    private var fastSpeed: Double {
        let quick = speeds.filter { $0.v >= CarBattery.capFastKmh }, km = quick.reduce(0) { $0 + $1.km }
        return km > 0 ? quick.reduce(0) { $0 + $1.km * $1.v } / km : 0
    }

    /// Ostrzeżenie do powiedzenia teraz; nil = nic. Najpierw konkretna prędkość, a gdy samo zwolnienie nie wystarczy, zdanie ogólne.
    /// Trasy w trakcie jazdy nie przeliczamy: nowy cel trzeba by podmienić w Mapach Apple.
    mutating func warn(_ o: CarOwnTrip, _ x: CarText, now: Double) -> String? {
        guard let b = o.bat, let f = forecast(o), o.trip.active, CarBattery.risky(f, b) else { return nil }
        let s = f.stop < o.trip.stops.count ? o.trip.stops[f.stop] : nil // nil = meta
        if s?.here == true { return nil }
        let again = warnedLow.map { now - $0 > CarBattery.againMs } ?? true
        if let c = cap(o, f) {
            if kmh <= Double(c) + CarBattery.capBelow { return nil }
            if let was = warnedCap, !(c <= was - CarBattery.capStep && again) { return nil }
            warnedLow = now; warnedCap = c
            if warnedBase == nil { warnedBase = fastSpeed }
            return s.map { x.s("avCap", $0.name, String(c)) } ?? x.s("avCapEnd", String(c))
        }
        guard again else { return nil }
        warnedLow = now
        let left = String(max(0, Int(f.riskSoc.rounded())))
        return s.map { x.s("avLow", $0.name, left) } ?? x.s("avLowEnd", left)
    }

    /// Za ile minut ładowarka, przed którą trzeba teraz włączyć grzanie baterii; 0 = nie teraz.
    private func heatNow(_ o: CarOwnTrip) -> Double {
        guard let b = o.bat, let i = o.trip.stops.firstIndex(where: { !$0.done }) else { return 0 }
        let s = o.trip.stops[i]
        if s.here || s.ac || (s.kw ?? 0) < CarBattery.heatKw || along < CarBattery.heatAfterKm { return 0 }
        guard let t = b.minTemp, t <= CarBattery.heatTemp, b.car?.lowercased().hasPrefix(CarBattery.heatCar) == true else { return 0 }
        let min = (o.along[i] - along) / max(30, CarBattery.leg(b, along)[4]) * 60
        return min <= CarBattery.heatFromMin && min >= CarBattery.heatToMin ? min : 0
    }
    /// Nowa trasa w trakcie jazdy (ponowne „Jedź” albo „Wyślij do auta”): grzanie raz na postój, także gdy zmieniła się ładowarka
    /// (live.js: carryTold). Na trwającym ładowaniu grzanie z poprzedniego odcinka się skończyło: następny postój dostaje własne.
    static func carryHeat(_ was: CarTrip, _ now: inout CarTrip, at: Double) {
        guard let a = was.ahead.first, let b = now.ahead.first, a.id > 0, was.heatId == a.id else { return }
        if at - was.at > heatFromMin * 60_000 { return } // porzucona trasa sprzed godziny to nie ta sama jazda
        if let since = a.since, since > 0, at - since >= chargeMs { return }
        now.heatId = b.id
    }
    /// Przypomnienie do powiedzenia teraz; nil = nic. Pada raz na postój.
    mutating func heat(_ o: CarOwnTrip, _ x: CarText) -> String? {
        guard heatToSay else { return nil }
        heatToSay = false
        let min = heatNow(o)
        return min == 0 ? nil : min >= CarBattery.heatHalfMin ? x.s("avHeatHalf") : x.s("avHeat", String(max(10, Int((min / 5).rounded()) * 5)))
    }

    // ---------------- krzywa i odcinki planu ----------------

    private static func leg(_ b: CarEnergy, _ km: Double) -> [Double] { b.legs.first { km < $0[1] } ?? b.legs.last! }
    private static func rate(_ l: [Double]) -> Double { max(0.02, (l[2] - l[3]) / max(0.1, l[1] - l[0])) }
    private static func plannedSoc(_ b: CarEnergy, _ km: Double) -> Double {
        let l = leg(b, km)
        return l[2] + (l[3] - l[2]) * clamp((km - l[0]) / max(0.1, l[1] - l[0]), 0, 1)
    }
    private static func factor(_ b: CarEnergy, _ v: Double, _ planned: Double) -> Double { b.curve.map { clamp(at($0, v) / at($0, max(20, planned)), 0.75, 1.8) } ?? 1 }
    private static func at(_ c: [[Double]], _ v: Double) -> Double {
        if v <= c[0][0] { return c[0][1] }
        for i in 1..<c.count where v <= c[i][0] { return c[i - 1][1] + (c[i][1] - c[i - 1][1]) * (v - c[i - 1][0]) / (c[i][0] - c[i - 1][0]) }
        let l = c.last!
        return l[1] * (v / l[0]) * (v / l[0])
    }
    static func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double { max(a, min(b, v)) }
}
