// EV Planner – CarPlay: co i kiedy mówimy w jeździe trasą wyznaczoną w aucie albo wysłaną z telefonu (jak w Android Auto 1.1.6:
// DriveVoice.java). Tylko ładowanie i bateria, skręty mówi nawigacja. Zdania i progi te same co u lektora jazdy ze śledzeniem
// w telefonie (js/live.js). Każde zdanie pada raz. Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

struct CarVoice {
    /// Wolniej niż tyle km/h uznajemy za postój (przy autostradzie ładowarka bywa 100 m od pasa ruchu).
    private static let stoppedKmh = 8.0
    /// Tak długo auto musi stać przy ładowarce, zanim powiemy, że to postój na ładowanie.
    static let parkedMs = 15_000.0
    private static let endKm = 1.0

    private var told: Set<String> = [], trip = -1 // numer trasy z CarTripStore: nowa trasa = wszystko od początku
    private var parked: Double?, since: Double?   // od kiedy auto stoi przy ładowarce; od kiedy (według nas) się ładuje

    /// Najbliższy postój z ostatniej pozycji i czy padło już przed nim „Za 5 kilometrów” i „Za kilometr”:
    /// po zmianie trasy na tę samą ładowarkę nie powtarzamy.
    private var ahead = 0, far = false, near = false

    /// Zdania na teraz (zwykle żadne). t = trasa po ostatniej pozycji, także właśnie zakończona na mecie.
    mutating func at(_ t: CarTrip?, trip number: Int, _ x: CarText, kmh: Double?, now: Double) -> [String] {
        let r = sentences(t, trip: number, x, kmh: kmh, now: now)
        let i = t.flatMap { t in t.own && t.active ? t.stops.firstIndex { !$0.done } : nil }
        ahead = i.map { t!.stops[$0].id } ?? 0
        far = i.map { told.contains("5km\($0)") } ?? false; near = i.map { told.contains("1km\($0)") } ?? false
        return r
    }

    private mutating func sentences(_ t: CarTrip?, trip number: Int, _ x: CarText, kmh: Double?, now: Double) -> [String] {
        guard let t, t.own else { return [] }
        var r: [String] = []
        let next = t.stops.firstIndex { !$0.done }
        if trip != number {
            trip = number; told = []; parked = nil; since = nil
            if t.active, ahead > 0, let i = next, t.stops[i].id == ahead { // live.js: carryTold
                if far { told.insert("5km\(i)") }
                if near { told.insert("1km\(i)") }
            }
            if t.active {
                r.append(next.map { x.s("avFirst", t.stops[$0].name, CarVoice.whole(t.stops[$0].km), CarVoice.whole(t.stops[$0].socIn)) } ?? x.s("avNone", CarVoice.whole(t.arrivalSoc)))
            }
        }
        if !t.active { // meta
            if let l = t.left, l < CarVoice.endKm, first("koniec") { r.append(x.s("avEnd", CarVoice.whole(t.arrivalSoc))) }
            return r
        }
        guard let i = next else { return r }
        let n = t.stops[i]
        if n.here {
            if let kmh, kmh > CarVoice.stoppedKmh { parked = nil; return r }
            if parked == nil { parked = now }
            if now - parked! >= CarVoice.parkedMs, first("tu\(i)") {
                since = now
                if n.socOut != nil, n.chargeMin != nil { r.append(x.s("avHere", n.name, CarVoice.whole(n.socOut), CarVoice.whole(n.chargeMin))) }
            }
            if let since, let m = n.chargeMin, now - since >= m * 60_000, first("dalej\(i)") { r.append(x.s("avGo", CarVoice.whole(n.socOut))) }
            return r
        }
        parked = nil; since = nil
        guard let km = n.km, !told.contains("tu\(i)") else { return r } // auto właśnie odjeżdża od ładowarki
        if km < 5.5 && km > 2 { if first("5km\(i)") { r.append(x.s("av5km", "5", n.name, CarVoice.whole(n.socOut))) } }
        else if km < 1.3 && km > 0.2, first("1km\(i)") { r.append(x.s("av1km", n.name)) }
        return r
    }

    /// Postój, o którego zajętość warto zapytać teraz (6–2 km przed nim); nil = nie teraz albo już pytaliśmy.
    mutating func toCheck(_ t: CarTrip?) -> CarTrip.Stop? {
        guard let t, t.own, t.active, let i = t.stops.firstIndex(where: { !$0.done }) else { return nil }
        let n = t.stops[i]
        guard n.id > 0, !n.here, let km = n.km, km < 6, km > 2, first("stan\(i)") else { return nil }
        return n
    }

    /// Zdanie o kłopocie z ładowarką; nil = wszystko w porządku albo nie wiadomo (stary odczyt niczego nie dowodzi).
    static func trouble(_ n: CarTrip.Stop, _ s: CarStation?, _ x: CarText) -> String? {
        guard let s else { return nil }
        if s.shut { return x.s("avClosed", n.name) }
        if s.missing || s.oldHours != nil || s.known <= 0 { return nil }
        if s.broken >= s.known { return x.s("avDown", n.name) }
        return s.free <= 0 ? x.s("avBusy", n.name) : nil
    }

    private mutating func first(_ k: String) -> Bool { told.insert(k).inserted }
    /// Sama liczba: „procent”, „km” i „minut” są w zdaniu.
    private static func whole(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "–" }
}
