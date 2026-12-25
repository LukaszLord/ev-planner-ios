// EV Planner – CarPlay: skąd ekran auta bierze ładowarki (serwer EV Plannera) i pozycję auta.

import CoreLocation
import WebKit

@MainActor
enum CarApi {
    static let base = "https://ev.firefly-poland.pl"

    /// Szybkie ładowarki wokół punktu: sort = distance (najbliższe) albo price (najtańsze). nil = brak połączenia albo błąd serwera.
    static func nearby(_ at: CLLocationCoordinate2D, radiusKm: Double, take: Int, sort: String) async -> [CarStation]? {
        await get(String(format: "/api/stations?lat=%.5f&lon=%.5f&radiusKm=%.1f&current=dc&sort=%@&take=%d", at.latitude, at.longitude, radiusKm, sort, take))
    }

    /// Konkretne stacje po numerach (świeża zajętość).
    static func byIds(_ ids: [Int]) async -> [CarStation]? {
        let l = ids.filter { $0 > 0 }.map(String.init)
        return l.isEmpty ? [] : await get("/api/stations?ids=" + l.joined(separator: ","))
    }

    /// Zapytanie z ciasteczkiem logowania z aplikacji (ceny jak na mapie zalogowanego kierowcy).
    private static func get(_ path: String) async -> [CarStation]? {
        guard let url = URL(string: base + path) else { return nil }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("EvPlannerIOSCar/1", forHTTPHeaderField: "User-Agent")
        let cookies = await cookies(for: url)
        if !cookies.isEmpty {
            r.httpShouldHandleCookies = false
            for (k, v) in HTTPCookie.requestHeaderFields(with: cookies) { r.setValue(v, forHTTPHeaderField: k) }
        }
        guard let (d, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return CarStation.parseList(d)
    }

    /// Ciasteczka strony trzyma WebView; bierzemy tylko te, które przeglądarka wysłałaby na nasz adres.
    private static func cookies(for url: URL) async -> [HTTPCookie] {
        let all = await withCheckedContinuation { c in WKWebsiteDataStore.default().httpCookieStore.getAllCookies { c.resume(returning: $0) } }
        let host = url.host ?? ""
        return all.filter { k in
            let dom = k.domain.hasPrefix(".") ? String(k.domain.dropFirst()) : k.domain
            let same = host == dom || (k.domain.hasPrefix(".") && host.hasSuffix("." + dom))
            return same && (k.path == "/" || url.path.hasPrefix(k.path)) && (k.expiresDate ?? .distantFuture) > Date()
        }
    }
}

/// Pozycja auta: świeża z telefonu, a gdy GPS milczy – auto z trwającej jazdy albo ostatnia znana.
@MainActor
final class CarPlace: NSObject, CLLocationManagerDelegate {
    private let gps = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?

    /// Bez zgody ekran mówi „Brak zgody na lokalizację”. W aucie nie pytamy o zgodę: okienko pojawiłoby się na telefonie.
    var allowed: Bool { [.authorizedAlways, .authorizedWhenInUse].contains(gps.authorizationStatus) }

    func find(_ trip: CarTrip?) async -> CLLocationCoordinate2D? {
        let last = allowed ? gps.location : nil
        if let l = last, -l.timestamp.timeIntervalSinceNow < 30 { return l.coordinate }
        if allowed, let l = await ask() { return l.coordinate }
        if let la = trip?.lat, let lo = trip?.lon, last == nil || (trip?.at ?? 0) / 1000 > (last?.timestamp.timeIntervalSince1970 ?? 0) {
            return .init(latitude: la, longitude: lo)
        }
        return last?.coordinate
    }

    /// Jedno zapytanie GPS, najwyżej 4 s czekania.
    private func ask() async -> CLLocation? {
        guard waiting == nil else { return nil }
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyHundredMeters
        return await withCheckedContinuation { c in
            waiting = c
            gps.requestLocation()
            Task { try? await Task.sleep(nanoseconds: 4_000_000_000); self.finish(nil) }
        }
    }
    private func finish(_ l: CLLocation?) { waiting?.resume(returning: l); waiting = nil }

    // iOS woła te metody na głównym wątku (menedżer powstał na głównym)
    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { Task { @MainActor in self.finish(l.last) } }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { Task { @MainActor in self.finish(nil) } }
}
