// STAN 22.12.2026: szkielet ODŁOŻONY, niekompilowany i niepodpięty do projektu Xcode (co dalej: ev-planner/carplay/STAN-odlozone-2026-12-22.md).
// EV Planner – CarPlay: trasa w toku pokazywana na ekranie auta.
// Skąd dane: strona (live.js) po każdej zmianie w jeździe i co ok. 30 s woła wtyczkę EvCar.setTrip({ json }),
// a wtyczka zapisuje ostatni stan w telefonie (CarTripStore). Ekran auta rysuje się z tego zapisu, więc działa także
// przy zablokowanym telefonie i gdy aplikacja została uruchomiona tylko na ekranie auta.
// Ten sam JSON (v: 1) czyta wersja Android Auto – zmiany pól uzgadniać w obu.
// Plik używa tylko Foundation, żeby dało się go testować osobno (ci/testy-carplay/main.swift).

import Foundation

/// Jeden postój z planu. Brak danych = nil (strona wysyła null, nigdy 0 ani pusty tekst).
struct CarStop: Decodable, Equatable {
    let id: Int?          // id stacji w EV Plannerze (do odświeżania zajętości)
    let name: String
    let lat: Double
    let lon: Double
    let km: Double?       // ile kilometrów drogą zostało do postoju
    let min: Int?         // ile minut jazdy zostało do postoju
    let socIn: Double?    // bateria przy dojeździe (%)
    let socOut: Double?   // do ilu ładować (%)
    let chargeMin: Int?   // czas ładowania (min)
    let cost: String?     // koszt ładowania, gotowy tekst w walucie klienta („99 zł”)
    let price: String?    // cena za kWh, gotowy tekst („2,19 zł/kWh”)
    let free: Int?        // wolne punkty
    let all: Int?         // wszystkie punkty
    let status: String?   // ok | busy | down
    let done: Bool?       // postój już za nami
}

/// Cała trasa w toku.
struct CarTrip: Decodable, Equatable {
    let v: Int
    let at: String        // chwila zapisu na stronie (ISO 8601)
    let lang: String?     // język aplikacji (pl, en, uk, de, fr, nl)
    let active: Bool      // false = jazda zakończona, ekran auta czyści trasę
    let from: String?
    let to: String?
    let arrival: String?  // godzina przyjazdu do celu („15:40”)
    let arrivalSoc: Double?
    let soc: Double?      // bateria teraz (%)
    let socLive: Bool?    // true = bateria odczytana z auta
    let total: String?    // łączny koszt ładowań („170 zł”)
    let stops: [CarStop]?

    /// Wersja formatu, którą rozumie ta aplikacja.
    static let version = 1
    /// Po tylu minutach bez odświeżenia ekran pokazuje „stan sprzed X min”.
    static let staleMinutes = 3
    /// Po tylu godzinach bez odświeżenia uznajemy trasę za nieaktywną.
    static let expireHours = 12

    /// Odczyt JSON-a ze strony. Nieznana wersja albo uszkodzony tekst = nil (ekran pokaże „brak trasy”).
    static func parse(_ json: String) -> CarTrip? {
        guard let d = json.data(using: .utf8), let t = try? JSONDecoder().decode(CarTrip.self, from: d),
              t.v == version else { return nil }
        return t
    }

    /// Chwila zapisu; JavaScript (toISOString) podaje ułamki sekund, dlatego dwa warianty odczytu.
    var savedAt: Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: at) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: at)
    }

    /// Wiek stanu w pełnych minutach (nieczytelna data = nil).
    func ageMinutes(now: Date = Date()) -> Int? {
        guard let s = savedAt else { return nil }
        return max(0, Int(now.timeIntervalSince(s) / 60))
    }

    /// Czy trasę wolno pokazać: aktywna i odświeżona w ciągu ostatnich 12 godzin.
    func isCurrent(now: Date = Date()) -> Bool {
        guard active, let a = ageMinutes(now: now) else { return false }
        return a < CarTrip.expireHours * 60
    }

    /// Czy dopisać „stan sprzed X min”.
    func isStale(now: Date = Date()) -> Bool { (ageMinutes(now: now) ?? 0) >= CarTrip.staleMinutes }

    /// Postoje, które są jeszcze przed autem.
    var ahead: [CarStop] { (stops ?? []).filter { $0.done != true } }
}

/// Ostatni stan trasy zapisany w telefonie. UserDefaults jest czytelne przy zablokowanym telefonie
/// (po pierwszym odblokowaniu od włączenia), a tego wymaga CarPlay.
enum CarTripStore {
    static let key = "evp_car_trip"
    /// Powiadomienie wewnątrz aplikacji: „przyszedł nowy stan, odśwież ekran auta”.
    static let changed = Notification.Name("EvCarTripChanged")

    static func save(_ json: String, in d: UserDefaults = .standard) {
        d.set(json, forKey: key)
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Trasa do pokazania albo nil (brak zapisu, trasa zakończona albo zbyt stara).
    static func current(now: Date = Date(), in d: UserDefaults = .standard) -> CarTrip? {
        guard let j = d.string(forKey: key), let t = CarTrip.parse(j), t.isCurrent(now: now) else { return nil }
        return t
    }
}
