// EV Planner – CarPlay: ostatnia jazda podana przez stronę, zapamiętana w telefonie.
// Ekran auta może wystartować, gdy aplikacja na telefonie jest zamknięta, a telefon zablokowany – UserDefaults da się wtedy
// czytać (pliki chronione i pęk kluczy nie). Język i sposób liczenia cen pamiętamy osobno: „W pobliżu” używa ich też bez jazdy.

import Foundation

enum CarTripStore {
    /// Znak do ekranu auta: przyszły nowe dane.
    static let changed = Notification.Name("EvCarTripChanged")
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

    /// Początek jazdy wariantem z CarPlan.
    static func startOwn(_ t: CarOwnTrip) {
        var x = t
        x.trip.at = CarTrip.nowMs()
        x.trip.arrival = x.trip.at + (x.trip.arrival ?? x.trip.at) - t.trip.at // kierowca mógł chwilę czytać warianty
        keep(x, now: true)
        NotificationCenter.default.post(name: changed, object: nil)
    }
    /// Nowa pozycja auta: ile do postojów i mety, które postoje już za autem, koniec na mecie.
    static func moved(_ lat: Double, _ lon: Double) {
        guard var x = own, x.trip.running(CarTrip.nowMs()), x.advance(lat, lon, now: CarTrip.nowMs()) else { return }
        keep(x, now: !x.trip.active)
        NotificationCenter.default.post(name: changed, object: nil)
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
    /// Filtry „W pobliżu” ustawiane w aucie; osobne od filtrów mapy w aplikacji.
    static var filters: CarFilters {
        get { CarFilters(d.string(forKey: "evp_car_filters")) }
        set { d.set(newValue.key, forKey: "evp_car_filters") }
    }
    static var price: CarPrice { CarPrice.parse(d.string(forKey: "evp_car_price")) ?? CarPrice() }
}
