// EV Planner – widżety iPhone'a: pobieranie danych z serwera i pozycji telefonu.
// Widżet działa w osobnym procesie (rozszerzenie), więc NIE widzi logowania z aplikacji:
// korzysta z publicznych adresów API (te same, które widzi gość na mapie).

import Foundation
import CoreLocation

/// Adres serwera aplikacji (ten sam co server.url w capacitor.config.json).
enum EvApi {
    static let base = URL(string: "https://ev.firefly-poland.pl")!

    /// Stacje wokół punktu, posortowane po cenie sesji 10→80 % (najtańsza pierwsza).
    /// GET /api/stations?lat=..&lon=..&radiusKm=..&current=dc&sort=price&take=..
    static func stations(lat: Double, lon: Double, radiusKm: Double, take: Int, dcOnly: Bool = true,
                         sort: String = "price") async throws -> [StationDto] {
        var c = URLComponents(url: base.appendingPathComponent("api/stations"), resolvingAgainstBaseURL: false)!
        var q: [URLQueryItem] = [
            .init(name: "lat", value: String(lat)),
            .init(name: "lon", value: String(lon)),
            .init(name: "radiusKm", value: String(radiusKm)),
            .init(name: "sort", value: sort),
            .init(name: "take", value: String(take)),
        ]
        if dcOnly { q.append(.init(name: "current", value: "dc")) }
        c.queryItems = q
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 15 // widżet ma mało czasu na odświeżenie, nie czekamy w nieskończoność
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("EvPlannerIOSWidget/1", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode([StationDto].self, from: data)
    }

    /// Szukanie stacji po nazwie / mieście / adresie (parametr q=, od etapu 29 na serwerze).
    /// Starszy serwer ignoruje q= – wtedy dostajemy stacje w pobliżu i filtrujemy je tutaj po nazwie.
    static func search(text: String, near: CLLocation?) async throws -> [StationDto] {
        var c = URLComponents(url: base.appendingPathComponent("api/stations"), resolvingAgainstBaseURL: false)!
        var q: [URLQueryItem] = [.init(name: "q", value: text), .init(name: "take", value: "30")]
        if let l = near {
            q += [.init(name: "lat", value: String(l.coordinate.latitude)),
                  .init(name: "lon", value: String(l.coordinate.longitude)),
                  .init(name: "radiusKm", value: "500"), .init(name: "sort", value: "distance")]
        }
        c.queryItems = q
        var req = URLRequest(url: c.url!)
        req.timeoutInterval = 15
        req.setValue("EvPlannerIOSWidget/1", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return [] }
        let list = (try? JSONDecoder().decode([StationDto].self, from: data)) ?? []
        // porównanie bez ogonków i wielkości liter ("lodz" znajdzie "Łódź")
        func plain(_ x: String) -> String {
            x.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pl"))
                .replacingOccurrences(of: "ł", with: "l")
        }
        let needle = plain(text)
        return list.filter { plain("\($0.name) \($0.city ?? "") \($0.operator)").contains(needle) }
    }

    /// Jedna konkretna stacja (do widżetu „Moje stacje”): szukamy w promieniu 300 m od jej pozycji i bierzemy po id.
    static func station(id: Int, lat: Double, lon: Double) async throws -> StationDto? {
        let list = try await stations(lat: lat, lon: lon, radiusKm: 0.3, take: 20, dcOnly: false, sort: "distance")
        return list.first { $0.id == id }
    }
}

/// Stacja tak, jak zwraca ją /api/stations (tylko pola potrzebne widżetom; reszta jest pomijana).
struct StationDto: Decodable, Hashable {
    let id: Int
    let name: String
    let `operator`: String
    let city: String?
    let lat: Double
    let lon: Double
    let maxPowerKw: Double
    let availablePoints: Int
    let totalPoints: Int
    let minPricePerKwhGross: Double?
    let myPricePerKwhGross: Double?
    let chargerPricePerKwhGross: Double?
    let session80: SessionCost?
    let distanceKm: Double

    struct SessionCost: Decodable, Hashable {
        let minutes: Int
        let costGross: Double
        let batteryKwh: Double
    }

    /// Cena za kWh do pokazania (z ładowarki, a gdy jej brak – najniższa z cennika), brutto.
    var priceGross: Double? { chargerPricePerKwhGross ?? minPricePerKwhGross }
    /// Czy stacja zgłasza wolny punkt (gdy rejestr nie podaje zajętości, totalPoints bywa 0).
    var hasFree: Bool { availablePoints > 0 }
}

/// Jednorazowe pobranie pozycji telefonu w widżecie (wymaga zgody na lokalizację dla aplikacji
/// i klucza NSWidgetWantsLocation w Info.plist widżetu). Gdy się nie uda – ostatnia znana pozycja.
final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var cont: CheckedContinuation<CLLocation?, Never>?

    func get() async -> CLLocation? {
        // ostatnia pozycja, jeśli świeża (do 10 min) – oszczędzamy baterię
        if let last = manager.location, -last.timestamp.timeIntervalSinceNow < 600 { return last }
        return await withCheckedContinuation { c in
            self.cont = c
            manager.delegate = self
            manager.desiredAccuracy = kCLLocationAccuracyKilometer // do cen w okolicy wystarczy dokładność ~1 km
            manager.requestLocation()
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        cont?.resume(returning: locs.last); cont = nil
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        cont?.resume(returning: m.location); cont = nil // brak świeżej pozycji: ostatnia znana albo nic
    }
}

/// Zapamiętana ostatnia pozycja (gdy telefon nie poda nowej, widżet dalej coś pokaże).
enum LastPlace {
    private static let d = UserDefaults.standard
    static func save(_ l: CLLocation) {
        d.set(l.coordinate.latitude, forKey: "evp_lat"); d.set(l.coordinate.longitude, forKey: "evp_lon")
    }
    static func load() -> CLLocation? {
        guard d.object(forKey: "evp_lat") != nil else { return nil }
        return CLLocation(latitude: d.double(forKey: "evp_lat"), longitude: d.double(forKey: "evp_lon"))
    }
}
