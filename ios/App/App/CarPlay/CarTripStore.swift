// EV Planner – CarPlay: ostatnia jazda podana przez stronę, zapamiętana w telefonie.
// Ekran auta może wystartować, gdy aplikacja na telefonie jest zamknięta, a telefon zablokowany – UserDefaults da się wtedy
// czytać (pliki chronione i pęk kluczy nie). Język i sposób liczenia cen pamiętamy osobno: „W pobliżu” używa ich też bez jazdy.

import Foundation

enum CarTripStore {
    /// Znak do ekranu auta: przyszły nowe dane.
    static let changed = Notification.Name("EvCarTripChanged")
    /// Przyszła trasa z planera w telefonie: ekran auta sam otwiera „Trasę”.
    static let sent = Notification.Name("EvCarTripSent")
    /// Aplikacja w tym telefonie właśnie zapisała coś na koncie (filtry, ceny, auto, gwiazdka…) – zob. EvBridgeViewController.
    static let saved = Notification.Name("EvCarSaved")
    /// Telefon połączył się z CarPlay albo rozłączył (CarPlaySceneDelegate.connected).
    static let linkChanged = Notification.Name("EvCarLinkChanged")
    /// Cała trasa z planera to setki kB (linia drogi przez pół Europy).
    static let maxRouteChars = 4_000_000
    /// Dłuższych danych nie przyjmujemy (trasa ma najwyżej kilkanaście postojów, ok. 10 kB) – jak w Android Auto.
    static let maxChars = 200_000
    private static var d: UserDefaults { .standard }

    /// false = to nie są dane jazdy (poprzednie zostają).
    static func save(_ json: String) -> Bool {
        guard json.count <= maxChars, let t = CarTrip.parse(json) else { return false }
        if let l = t.lang { d.set(l, forKey: "evp_car_lang") }
        if CarPrice.parse(json) != nil { d.set(json, forKey: "evp_car_price") }
        DispatchQueue.main.async {
            // „nie ma jazdy” ze strony (np. po otwarciu aplikacji w telefonie) nie kasuje trasy wyznaczonej w aucie; nowa jazda tak
            if t.active || running?.own != true { keep(nil, now: true); d.set(json, forKey: "evp_car_trip") }
            NotificationCenter.default.post(name: changed, object: nil)
        }
        return true
    }

    // ---------------- trasa wyznaczona na ekranie auta (tylko główny wątek) ----------------

    private static var own: CarOwnTrip? = d.data(forKey: "evp_car_own").flatMap { try? JSONDecoder().decode(CarOwnTrip.self, from: $0) }
    private static var ownSaved = Date.distantPast
    private static var battery = CarBattery(own)
    /// Która to trasa, odkąd działa aplikacja (nowa trasa = głos zaczyna od początku, zob. CarVoice).
    private(set) static var trips = 0
    /// Trasa z auta, także właśnie zakończona na mecie.
    static var last: CarTrip? { own?.trip }
    /// Auto z konta, dla którego policzono trasę.
    static var carKey: String? { running?.own == true ? own?.bat?.carKey : nil }

    /// Początek jazdy wariantem z CarPlan.
    static func startOwn(_ t: CarOwnTrip) {
        var x = t
        x.trip.at = CarTrip.nowMs()
        x.trip.arrival = x.trip.at + (x.trip.arrival ?? x.trip.at) - t.trip.at // kierowca mógł chwilę czytać warianty
        if let o = own, o.trip.running(x.trip.at) { CarBattery.carryHeat(o.trip, &x.trip, at: x.trip.at) } // zmiana trasy w trakcie jazdy
        battery = CarBattery(x); trips += 1
        keep(x, now: true)
        NotificationCenter.default.post(name: changed, object: nil)
    }
    /// „Wyślij do auta” z planera w telefonie; false = złe dane.
    static func startSent(_ json: String) -> Bool {
        guard json.utf8.count <= maxRouteChars, let t = CarPlan.sent(json, price, CarText(lang), now: CarTrip.nowMs()) else { return false }
        if let p = CarJson.object(json)?["price"] as? [String: Any] { savePrice(p) } // te same ceny także na pozostałych ekranach
        startOwn(t)
        NotificationCenter.default.post(name: sent, object: nil)
        return true
    }
    /// Nowa pozycja auta: ile do postojów i mety, które postoje już za autem, bateria, koniec na mecie.
    static func moved(_ lat: Double, _ lon: Double, kmh: Double?) {
        let now = CarTrip.nowMs()
        guard var x = own, x.trip.running(now) else { return }
        let went = x.advance(lat, lon, now: now), used = battery.moved(&x, lat, lon, speed: kmh, now: now)
        keep(x, now: !x.trip.active)
        if went || used { NotificationCenter.default.post(name: changed, object: nil) }
    }
    /// Odczyt baterii z „Połącz auto”; at = kiedy auto go podało (ms od 1970).
    static func reading(_ soc: Double, at: Double) {
        guard var x = own, battery.reading(&x, soc, at: at, now: CarTrip.nowMs()) else { return }
        keep(x, now: true)
        NotificationCenter.default.post(name: changed, object: nil)
    }
    /// Rady o baterii do powiedzenia teraz: grzanie przed ładowarką i brak zapasu (zwykle żadna).
    static func advice(_ x: CarText) -> [String] {
        guard let o = own, o.trip.active else { return [] }
        return [battery.heat(o, x), battery.warn(o, x, now: CarTrip.nowMs())].compactMap { $0 }
    }
    /// „Zakończ” na ekranie auta.
    static func endOwn() {
        keep(nil, now: true)
        NotificationCenter.default.post(name: changed, object: nil)
    }
    /// W pamięci telefonu zapis najwyżej co 30 s (sama droga to kilkadziesiąt kB).
    private static func keep(_ x: CarOwnTrip?, now: Bool) {
        own = x
        guard now || -ownSaved.timeIntervalSinceNow > 30 else { return }
        ownSaved = Date()
        d.set(x.flatMap { try? JSONEncoder().encode($0) }, forKey: "evp_car_own")
    }

    /// Ustawienia aplikacji podane przy jej starcie (język i sposób liczenia cen), żeby ekran auta miał je także bez jazdy.
    /// false = złe dane, nic nie zapisano.
    static func saveApp(_ json: String) -> Bool {
        guard json.count <= maxChars, let o = CarJson.object(json) else { return false }
        if let l = CarJson.str(o, "lang") { d.set(l, forKey: "evp_car_lang") }
        if CarPrice.parse(json) != nil { d.set(json, forKey: "evp_car_price") }
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
    }

    /// Trwająca jazda albo nil.
    static var running: CarTrip? {
        if let t = own?.trip, t.running(CarTrip.nowMs()) { return t }
        guard let t = CarTrip.parse(d.string(forKey: "evp_car_trip")), t.running(CarTrip.nowMs()) else { return nil }
        return t
    }
    static var lang: String? {
        get { d.string(forKey: "evp_car_lang") }
        set { d.set(newValue, forKey: "evp_car_lang") }
    }
    /// Głos w jeździe trasą z auta (przełącznik na ekranie „Trasa”).
    static var voice: Bool {
        get { !d.bool(forKey: "evp_car_quiet") }
        set { d.set(!newValue, forKey: "evp_car_quiet") }
    }
    /// Filtry „W pobliżu”: z auta i z mapy w aplikacji (zob. CarFilters).
    static var filters: CarFilters {
        get { CarFilters(d.string(forKey: "evp_car_filters"), phone: CarJson.object(d.string(forKey: "evp_car_phone"))) }
        set { d.set(newValue.saved, forKey: "evp_car_filters") }
    }
    /// Filtry mapy z konta (GET /api/me); true = lista w aucie ma się ułożyć od nowa.
    static func accountFilters(_ me: [String: Any]) -> Bool {
        guard let new = CarFilters.shown(me), let j = (try? JSONSerialization.data(withJSONObject: new)).flatMap({ String(data: $0, encoding: .utf8) }) else { return false }
        var f = filters
        let news = f.account(new)
        filters = f
        d.set(j, forKey: "evp_car_phone")
        return news
    }
    /// Język z konta, gdy zmienił się tam od poprzedniego razu (także na innym urządzeniu); pierwszy odczyt tylko go zapamiętuje, bo język
    /// tego telefonu podaje sama aplikacja. true = ekrany mają przejść na nowy.
    static func accountLang(_ me: [String: Any]) -> Bool {
        guard let l = CarJson.str(CarPlan.settings(me), "lang"), CarStrings.languages.contains(l), l != d.string(forKey: "evp_car_account_lang") else { return false }
        let first = d.string(forKey: "evp_car_account_lang") == nil && lang != nil
        d.set(l, forKey: "evp_car_account_lang")
        guard !first, l != lang else { return false }
        lang = l
        return true
    }
    /// Czy znamy już ustawienia cen (choćby z poprzedniej jazdy).
    static var priceKnown: Bool { d.string(forKey: "evp_car_price") != nil }
    /// Ustawienia cen z konta albo z trasy z telefonu; true = ceny na ekranach będą inne.
    @discardableResult
    static func savePrice(_ o: [String: Any]) -> Bool {
        guard let j = (try? JSONSerialization.data(withJSONObject: ["price": o])).flatMap({ String(data: $0, encoding: .utf8) }), let new = CarPrice.parse(j) else { return false }
        let same = priceKnown && new == price
        d.set(j, forKey: "evp_car_price")
        return !same
    }
    static var price: CarPrice { CarPrice.parse(d.string(forKey: "evp_car_price")) ?? CarPrice() }
}
