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
        d.set(json, forKey: "evp_car_trip")
        if let l = t.lang { d.set(l, forKey: "evp_car_lang") }
        if CarPrice.parse(json) != nil { d.set(json, forKey: "evp_car_price") }
        DispatchQueue.main.async { NotificationCenter.default.post(name: changed, object: nil) }
        return true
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
