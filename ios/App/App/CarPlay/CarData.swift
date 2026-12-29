// EV Planner – CarPlay: skąd ekran auta bierze ładowarki (serwer EV Plannera) i pozycję auta.
// Zapytania te same co w Android Auto 1.1.16 (WidgetData.java).

import CoreLocation
import WebKit

@MainActor
enum CarApi {
    #if targetEnvironment(simulator)
    static let base = CarDemo.base // zdjęcia w symulatorze: przykładowe dane
    #else
    static let base = "https://ev.firefly-poland.pl"
    #endif

    /// Odpowiedź z listą stacji; code = kod HTTP, 0 = brak sieci albo zła odpowiedź.
    struct Reply { var code = 0, stations: [CarStation] = [] }

    /// Ładowarki wokół punktu, z filtrami z auta i z aplikacji.
    static func nearby(_ at: CLLocationCoordinate2D, radiusKm: Int, sort: String, _ f: CarFilters, _ price: CarPrice) async -> Reply {
        await stations(String(format: "/api/stations?lat=%.5f&lon=%.5f&radiusKm=%d&sort=%@&take=%d", at.latitude, at.longitude, radiusKm, sort, CarList.take)
            + (f.power > 0 ? "&minKw=\(f.power)" : "") + (f.onlyFree ? "&availableOnly=true" : "") + f.plugs + f.rest + price.query)
    }

    /// Konkretne stacje po numerach (świeża zajętość i ceny). nil = nie udało się zapytać.
    /// Cena i moc z tych samych złączy co na liście (szybkie DC, od wybranej mocy): bez tego serwer bierze najtańsze złącze stacji, często
    /// wolne AC, i karta miałaby inną cenę niż pinezka. Stacje bez takiego złącza pytamy drugi raz, już bez warunku.
    /// plugs = złącza wybrane w aplikacji (CarFilters.plugs); stacja bez nich dostaje cenę szybkiego ładowania.
    static func byIds(_ ids: [Int], minKw: Int = 0, plugs: String = CarFilters.dc) async -> [CarStation]? {
        let l = ids.filter { $0 > 0 }
        if l.isEmpty { return [] }
        let start = "/api/stations?ids="
        let r = await stations(start + l.map(String.init).joined(separator: ",") + plugs + (minKw > 0 ? "&minKw=\(minKw)" : ""))
        guard r.code == 200 else { return nil }
        let left = l.filter { x in !r.stations.contains { $0.id == x } }
        if left.isEmpty { return r.stations }
        if minKw > 0 || plugs != CarFilters.dc { return await byIds(left).map { r.stations + $0 } }
        let rest = await stations(start + left.map(String.init).joined(separator: ","))
        return rest.code == 200 ? r.stations + rest.stations : nil
    }

    /// Konto i ustawienia cen z niego (zob. CarPrice.account; nil = nie wiemy). nil = konta nie udało się odczytać.
    static func account() async -> (me: [String: Any], price: [String: Any]?)? {
        let r = await ask("/api/me")
        guard r.code == 200, let me = r.json else { return nil }
        let p = CarPlan.settings(me)["prices"] as? [String: Any]
        let euro = p.flatMap { CarJson.str($0, "currency") }?.uppercased() == "EUR"
        return (me, CarPrice.account(me, euro ? await euroRates() : nil))
    }
    /// Kursy zmieniają się raz dziennie, a o konto pytamy co kilkanaście sekund, więc pamiętamy je pół godziny.
    private static var rates: (json: [String: Any], at: Date)?
    private static func euroRates() async -> [String: Any]? {
        if let r = rates, -r.at.timeIntervalSinceNow < 1800 { return r.json }
        if let j = await ask("/api/rates").json { rates = (j, Date()) }
        return rates?.json
    }

    /// Moje stacje; punkt służy do odległości.
    static func favorites(_ at: CLLocationCoordinate2D?) async -> Reply {
        await stations("/api/me/favorites" + (at.map { String(format: "?lat=%.5f&lon=%.5f", $0.latitude, $0.longitude) } ?? ""))
    }

    /// Gwiazdka z auta, ta sama co w telefonie. Wynik = kod HTTP (401 = niezalogowany, 4xx = np. limit konta), 0 = brak sieci.
    static func favorite(_ id: Int, _ on: Bool) async -> Int { await send("/api/me/favorites/\(id)", method: on ? "PUT" : "DELETE").0 }

    /// Miasta i adresy do „Szukaj miejsca”; nil = nie udało się zapytać.
    static func places(_ text: String, _ at: CLLocationCoordinate2D?) async -> [CarSpot]? {
        var c = URLComponents()
        c.queryItems = [URLQueryItem(name: "q", value: text)]
        if let at { c.queryItems! += [URLQueryItem(name: "lat", value: String(format: "%.3f", at.latitude)), URLQueryItem(name: "lon", value: String(format: "%.3f", at.longitude))] }
        // „+” w adresie znaczy spację, a URLComponents go nie zamienia
        let q = (c.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
        let (code, d) = await send("/api/geocode?" + q)
        return code == 200 ? d.flatMap(CarSpot.parseList) : nil
    }

    /// Pytania planera: konto, połączone auto, liczenie trasy i zapis ustawień (PUT). Powód odmowy serwer podaje też w odpowiedzi z błędem.
    static func ask(_ path: String, method: String = "GET", body: [String: Any]? = nil) async -> (code: Int, json: [String: Any]?) {
        let (code, d) = await send(path, method: method, body: body.flatMap { try? JSONSerialization.data(withJSONObject: $0) })
        let o = d.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        return (code == 200 && o == nil && method != "PUT" ? 0 : code, o)
    }

    /// Język wybrany w aplikacji (ciasteczko evp_lang, które ustawia strona); nil = brak albo nieznany.
    static func lang() async -> String? {
        await cookies(for: URL(string: base)!).first { $0.name == "evp_lang" }.map(\.value).flatMap { CarStrings.languages.contains($0) ? $0 : nil }
    }

    private static func stations(_ path: String) async -> Reply {
        let (code, d) = await send(path)
        guard code == 200 else { return Reply(code: code) }
        guard let l = d.flatMap(CarStation.parseList) else { return Reply() }
        return Reply(code: 200, stations: l)
    }

    /// Zapytanie z ciasteczkiem logowania z aplikacji (ceny i Moje stacje jak u zalogowanego kierowcy).
    private static func send(_ path: String, method: String = "GET", body: Data? = nil) async -> (Int, Data?) {
        guard let url = URL(string: base + path) else { return (0, nil) }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: method == "POST" ? 90 : 10) // długa trasa przez kilka krajów liczy się kilkadziesiąt sekund
        r.httpMethod = method
        if let body { r.httpBody = body; r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type") }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("EvPlannerIOSCar/1", forHTTPHeaderField: "User-Agent")
        r.httpShouldHandleCookies = false
        for (k, v) in HTTPCookie.requestHeaderFields(with: await cookies(for: url)) { r.setValue(v, forHTTPHeaderField: k) }
        guard let (d, resp) = try? await URLSession.shared.data(for: r), let h = resp as? HTTPURLResponse else { return (0, nil) }
        return (h.statusCode, d)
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

/// Pozycja auta na bieżąco, dopóki EV Planner jest na ekranie auta (poza nim GPS odpoczywa).
@MainActor
final class CarPlace: NSObject, CLLocationManagerDelegate {
    private let gps = CLLocationManager()
    private var last: CLLocation?
    private var waiting: CheckedContinuation<CLLocation?, Never>?
    /// Auto się ruszyło (co najmniej 100 m). Jazdę trasą z auta liczy osobno CarDrive, także w tle.
    var moved: (() -> Void)?

    /// Bez zgody ekran mówi „Brak zgody na lokalizację”. W aucie nie pytamy o zgodę: okienko pojawiłoby się na telefonie.
    var allowed: Bool { [.authorizedAlways, .authorizedWhenInUse].contains(gps.authorizationStatus) }

    func start() {
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        gps.distanceFilter = 100
        if allowed { gps.startUpdatingLocation() }
    }
    func stop() { gps.stopUpdatingLocation(); finish(nil) }

    /// Pozycja z ostatniej minuty albo nil. Auto stojące w miejscu nie zgłasza ruchu, więc pytamy też o ostatnią znaną telefonu.
    var fresh: CLLocation? {
        guard allowed else { return nil }
        return [last, gps.location].compactMap { $0 }.max { $0.timestamp < $1.timestamp }.flatMap { -$0.timestamp.timeIntervalSinceNow < 60 ? $0 : nil }
    }

    /// Świeża pozycja (najwyżej 4 s czekania), a gdy GPS milczy – auto z trwającej jazdy albo ostatnia znana.
    func find(_ trip: CarTrip?) async -> CLLocationCoordinate2D? {
        if let l = await current() { return l.coordinate }
        let old = allowed ? gps.location : nil
        if let la = trip?.lat, let lo = trip?.lon, old == nil || (trip?.at ?? 0) / 1000 > (old?.timestamp.timeIntervalSince1970 ?? 0) {
            return .init(latitude: la, longitude: lo)
        }
        return old?.coordinate
    }

    /// Świeża pozycja albo nil, gdy GPS milczy.
    func current() async -> CLLocation? {
        if let l = fresh { return l }
        return allowed ? await wait() : nil
    }

    private func wait() async -> CLLocation? {
        guard waiting == nil else { return nil }
        return await withCheckedContinuation { c in
            waiting = c
            gps.stopUpdatingLocation(); gps.startUpdatingLocation() // ponowny start od razu podaje bieżącą pozycję
            Task { try? await Task.sleep(nanoseconds: 4_000_000_000); self.finish(nil) }
        }
    }
    private func finish(_ l: CLLocation?) { waiting?.resume(returning: l); waiting = nil }
    private func got(_ l: CLLocation) {
        last = l
        guard -l.timestamp.timeIntervalSinceNow < 60 else { return } // stara pozycja z pamięci telefonu
        finish(l)
        moved?()
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        if let x = l.last { Task { @MainActor in self.got(x) } }
    }
    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { } // np. tunel: czekamy dalej
    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        Task { @MainActor in if self.allowed { self.gps.startUpdatingLocation() } }
    }
}
