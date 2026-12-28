// EV Planner – CarPlay: bateria z „Połącz auto” (jak w Android Auto 1.1.8: LinkPoll.java). W jeździe trasą z auta te same zasady co
// w telefonie (js/live.js: carPoll): co minutę ostatni odczyt z naszego serwera, a o nowy odczyt od producenta prosimy dopiero po
// driveAskMinutes minutach (limity pilnuje serwer). Plik używa tylko Foundation (testy: ci/testy-carplay/main.swift).

import Foundation

@MainActor
final class CarLink {
    nonisolated static let everyMs = 60_000.0, idleMs = 10 * 60_000.0
    private nonisolated static let askMs = 15 * 60_000.0
    /// Tak długo serwer i tak oddaje ten sam odczyt (CarLink:MinRefreshMinutes).
    private nonisolated static let freshMs = 5 * 60_000.0
    private nonisolated static let path = "/api/me/car-link"

    private let ask: CarOptions.Ask
    private var next = 0.0, asked = 0.0, trip = -1

    /// Ostatnia odpowiedź na ekran „Dane z auta”: procent (nil = brak), czas odczytu i klucz zdania, dlaczego nie ma procentu.
    private(set) var soc: Double?, readAt = 0.0, why: String?

    init(_ ask: @escaping CarOptions.Ask) { self.ask = ask }

    /// Można wołać dowolnie często. trip = numer trasy, key = auto, dla którego ją policzono. Wynik: świeży odczyt (procent, kiedy).
    func tick(trip number: Int, key: String?, now: Double) async -> (soc: Double, at: Double)? {
        if trip != number { trip = number; next = 0 }
        guard next <= now else { return nil }
        next = now + CarLink.everyMs
        let before = asked, may = asked == 0 || now - asked >= CarLink.askMs
        if may { asked = now }
        var a = await ask(CarLink.path, "GET", nil), l = CarLink.link(a.json, key), did = false
        let wait = (a.json.map { CarJson.num($0, "driveAskMinutes") ?? 15 } ?? 0) * 60_000
        if let x = l, may, wait > 0, CarJson.str(x, "provider") != "obd", now - CarPlan.ms(CarJson.str(x, "readAt")) >= wait {
            did = true
            let n = await ask(CarLink.path + "/refresh", "POST", [:])
            if n.code == 200, let o = n.json { a.json = o; l = CarLink.link(o, key) }
        }
        if may && !did { asked = before }
        guard a.code == 200, let o = a.json else { return nil }
        if l == nil { next = now + CarLink.idleMs } // auto niepołączone: nie pytamy co minutę
        keep(a.code, o, key)
        return soc.flatMap { readAt > 0 ? ($0, readAt) : nil }
    }

    /// Ekran „Dane z auta”, także bez trasy.
    func look(key: String?, now: Double) async {
        let a = await ask(CarLink.path, "GET", nil)
        keep(a.code, await CarLink.fresh(a, ask, now: now), key)
    }

    private func keep(_ code: Int, _ o: [String: Any]?, _ key: String?) {
        why = CarLink.why(code, o, key)
        guard let o else { return }
        let l = CarLink.link(o, key)
        soc = l.flatMap { CarJson.num($0, "soc") }; readAt = l.map { CarPlan.ms(CarJson.str($0, "readAt")) } ?? 0
    }

    /// Bateria na start: gdy odczyt jest starszy, prosimy auto o nowy, tak jak planer w telefonie.
    nonisolated static func fresh(_ ask: CarOptions.Ask, now: Double) async -> [String: Any]? { await fresh(await ask(path, "GET", nil), ask, now: now) }
    private nonisolated static func fresh(_ a: (code: Int, json: [String: Any]?), _ ask: CarOptions.Ask, now: Double) async -> [String: Any]? {
        guard a.code == 200, let o = a.json else { return nil }
        guard let l = link(o, nil), CarJson.str(l, "provider") != "obd", now - CarPlan.ms(CarJson.str(l, "readAt")) >= freshMs else { return o }
        let n = await ask(path + "/refresh", "POST", [:])
        return n.code == 200 ? n.json ?? o : o // auto nie odpowiedziało: zostaje poprzedni odczyt ze swoim wiekiem
    }

    /// Dlaczego nie ma procentu (klucz z CarStrings).
    nonisolated static func why(_ code: Int, _ o: [String: Any]?, _ key: String?) -> String {
        if code == 401 || code == 403 { return "login" }
        guard let o else { return "noNet" }
        if link(o, nil) == nil { return "linkOff" }
        return link(o, key) == nil ? "linkOther" : "linkNone"
    }

    /// Połączone auto, dla którego policzono trasę; inne auto z konta się nie liczy.
    nonisolated static func link(_ o: [String: Any]?, _ key: String?) -> [String: Any]? {
        guard let o, let l = o["link"] as? [String: Any], o["available"] == nil || o["available"] is NSNull || CarJson.flag(o, "available"),
              CarJson.str(l, "status") == "active" else { return nil }
        let car = CarJson.str(o, "carKey")
        return key == nil || car == nil || key == car ? l : nil
    }
}
