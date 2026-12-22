// STAN 22.12.2026: szkielet ODŁOŻONY, niekompilowany i niepodpięty do projektu Xcode (co dalej: ev-planner/carplay/STAN-odlozone-2026-12-22.md).
// EV Planner – ekran auta (Apple CarPlay), kategoria „EV charging”.
// Trzy zakładki z gotowych szablonów Apple:
//   1. Postój    – następny postój: km, bateria na miejscu, do ilu ładować, koszt, wolne + przycisk „Jedź” (szablon Informacje),
//   2. Trasa     – wszystkie postoje przed autem i cel (szablon Lista); stuknięcie otwiera kartę postoju,
//   3. Ładowarki – do 12 najbliższych ładowarek na mapie Apple, z ceną na pinezce (szablon Punkty).
// Nawigację prowadzą Mapy Apple – my tylko przekazujemy im cel.
// iOS pokaże aplikację w aucie dopiero, gdy Apple przyzna uprawnienie com.apple.developer.carplay-charging.

import CarPlay
import MapKit
import UIKit

class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var ui: CPInterfaceController?
    private weak var scene: CPTemplateApplicationScene?
    private var text = CarText(nil)

    private var stopTab = CPInformationTemplate(title: "", layout: .twoColumn, items: [], actions: [])
    private var tripTab = CPListTemplate(title: nil, sections: [])
    private var nearbyTab = CPPointOfInterestTemplate(title: "", pointsOfInterest: [], selectedIndex: NSNotFound)

    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private var liveFree: [Int: (free: Int, all: Int)] = [:]   // świeża zajętość postojów z serwera (id stacji → wolne/wszystkie)
    private var region: MKCoordinateRegion?                    // fragment mapy, który ogląda kierowca (nil = okolica auta)
    private var shownNearby: [Int] = []                        // stacje już pokazane (bez zmian nie ruszamy mapy)
    private var nearbyTask: Task<Void, Never>?

    // MARK: - podłączenie i odłączenie auta

    func templateApplicationScene(_ s: CPTemplateApplicationScene, didConnect controller: CPInterfaceController) {
        ui = controller
        scene = s
        text = CarText(CarTripStore.current()?.lang)
        buildTabs()
        // strona przysłała nowy stan jazdy → odśwież ekran
        observer = NotificationCenter.default.addObserver(forName: CarTripStore.changed, object: nil, queue: .main) { [weak self] _ in
            self?.showTrip()
        }
        // co minutę: wiek stanu („sprzed X min”), zajętość postojów i ładowarek (Apple prosi, by nie odświeżać częściej)
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    func templateApplicationScene(_ s: CPTemplateApplicationScene, didDisconnectInterfaceController c: CPInterfaceController) {
        timer?.invalidate(); timer = nil
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        observer = nil
        nearbyTask?.cancel()
        ui = nil
    }

    private func tick() {
        showTrip()
        refreshStops()
        refreshNearby()
    }

    // MARK: - zakładki

    private func buildTabs() {
        stopTab = CPInformationTemplate(title: text.nextStop, layout: .twoColumn, items: [], actions: [])
        stopTab.tabTitle = text.tabStop
        stopTab.tabImage = UIImage(systemName: "bolt.car")
        tripTab = CPListTemplate(title: text.tabTrip, sections: [])
        tripTab.tabTitle = text.tabTrip
        tripTab.tabImage = UIImage(systemName: "list.bullet")
        tripTab.emptyViewTitleVariants = [text.noTrip]
        tripTab.emptyViewSubtitleVariants = [text.noTripHint]
        nearbyTab = CPPointOfInterestTemplate(title: text.tabNearby, pointsOfInterest: [], selectedIndex: NSNotFound)
        nearbyTab.tabTitle = text.tabNearby
        nearbyTab.tabImage = UIImage(systemName: "mappin.and.ellipse")
        nearbyTab.pointOfInterestDelegate = self
        ui?.setRootTemplate(CPTabBarTemplate(templates: [stopTab, tripTab, nearbyTab]), animated: false, completion: nil)
    }

    /// Postój z zajętością odświeżoną przez ekran auta (gdy ją mamy, jest nowsza niż ta ze strony).
    private func fresh(_ s: CarStop) -> CarStop {
        guard let id = s.id, let f = liveFree[id] else { return s }
        return CarStop(id: s.id, name: s.name, lat: s.lat, lon: s.lon, km: s.km, min: s.min, socIn: s.socIn, socOut: s.socOut,
                       chargeMin: s.chargeMin, cost: s.cost, price: s.price, free: f.free, all: f.all, status: s.status, done: s.done)
    }

    /// Zakładki „Postój” i „Trasa” z ostatniego zapisanego stanu jazdy.
    private func showTrip() {
        guard let trip = CarTripStore.current() else { showNoTrip(); return }
        if CarText(trip.lang).lang != text.lang { // kierowca zmienił język w aplikacji → nowe zakładki
            text = CarText(trip.lang)
            buildTabs()
        }
        let stops = trip.ahead.map(fresh)

        // zakładka „Postój”
        if let s = stops.first {
            stopTab.title = s.name
            stopTab.items = info(s, trip)
            stopTab.actions = [goButton(name: s.name, lat: s.lat, lon: s.lon)]
        } else {
            stopTab.title = trip.to ?? text.destination
            stopTab.items = [CPInformationItem(title: text.noMoreStops, detail: text.destinationLine(trip))]
            stopTab.actions = []
        }

        // zakładka „Trasa”: postoje + cel; część aut pokazuje najwyżej 12 wierszy, dlatego cel zawsze się mieści
        let size = CPListItem.maximumImageSize
        let limit = max(1, min(12, CPListTemplate.maximumItemCount) - 1)
        var rows = stops.prefix(limit).enumerated().map { i, s -> CPListItem in
            let r = CPListItem(text: s.name, detailText: text.stopLine(s), image: CarPin.number(i + 1, size: size))
            r.accessoryType = .disclosureIndicator
            r.handler = { [weak self] _, done in self?.openStop(s, trip); done() }
            return r
        }
        if let to = trip.to {
            rows.append(CPListItem(text: to, detailText: text.destinationLine(trip), image: UIImage(systemName: "flag.checkered")))
        }
        tripTab.updateSections([CPListSection(items: rows, header: text.tripHeader(trip), sectionIndexTitle: nil)])
    }

    private func showNoTrip() {
        stopTab.title = text.nextStop
        stopTab.items = [CPInformationItem(title: text.noTrip, detail: text.noTripHint)]
        stopTab.actions = []
        tripTab.updateSections([])
    }

    private func info(_ s: CarStop, _ trip: CarTrip) -> [CPInformationItem] {
        var f = text.stopFields(s)
        if trip.isStale(), let m = trip.ageMinutes(), !f.isEmpty { f[0].1 += " · " + text.stale(m) }
        return f.map { CPInformationItem(title: $0.0, detail: $0.1) }
    }

    /// Karta postoju otwarta z listy.
    private func openStop(_ s: CarStop, _ trip: CarTrip) {
        let card = CPInformationTemplate(title: s.name, layout: .twoColumn, items: info(s, trip),
                                         actions: [goButton(name: s.name, lat: s.lat, lon: s.lon)])
        ui?.pushTemplate(card, animated: true, completion: nil)
    }

    // MARK: - przekazanie celu do nawigacji

    private func goButton(name: String, lat: Double, lon: Double) -> CPTextButton {
        CPTextButton(title: text.go, textStyle: .confirm) { [weak self] _ in self?.navigate(lat: lat, lon: lon) }
    }

    /// Otwiera Mapy Apple na ekranie auta (scene.open, nie UIApplication.open – tak każe Apple).
    private func navigate(lat: Double, lon: Double) {
        guard let u = URL(string: "maps://?daddr=\(lat),\(lon)&dirflg=d") else { return }
        scene?.open(u, options: nil, completionHandler: nil)
    }

    // MARK: - dane z serwera

    /// Zajętość najbliższych trzech postojów (publiczny adres /api/stations, jak w widżetach).
    private func refreshStops() {
        let stops = Array((CarTripStore.current()?.ahead ?? []).prefix(3))
        guard !stops.isEmpty else { return }
        Task { @MainActor [weak self] in
            for s in stops {
                guard let id = s.id, let d = try? await EvApi.station(id: id, lat: s.lat, lon: s.lon) else { continue }
                if d.totalPoints > 0 { self?.liveFree[id] = (d.availablePoints, d.totalPoints) }
                else { self?.liveFree[id] = nil }
            }
            self?.showTrip()
        }
    }

    /// Ładowarki na mapie: wokół auta albo w miejscu, do którego kierowca przesunął mapę.
    private func refreshNearby() {
        nearbyTask?.cancel()
        nearbyTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var center = self.region?.center
            if center == nil { center = await OneShotLocation().get()?.coordinate }
            // bez zgody na lokalizację: okolica następnego postoju
            if center == nil, let s = CarTripStore.current()?.ahead.first { center = .init(latitude: s.lat, longitude: s.lon) }
            guard let c = center, !Task.isCancelled else { return }
            let km = self.region.map { min(100, max(5, $0.span.latitudeDelta * 111 / 2)) } ?? 30
            guard let list = try? await EvApi.stations(lat: c.latitude, lon: c.longitude, radiusKm: km, take: 12, sort: "distance"),
                  !Task.isCancelled else { return }
            self.showNearby(Array(list.prefix(12)))
        }
    }

    private func showNearby(_ list: [StationDto]) {
        var hasher = [Int]()
        for s in list { hasher += [s.id, s.availablePoints, Int((s.priceGross ?? 0) * 100)] }
        guard hasher != shownNearby else { return } // nic się nie zmieniło – nie przerysowujemy mapy pod palcem kierowcy
        shownNearby = hasher
        // rozmiar obrazka pinezki podaje iOS 16+; starszy: 40 punktów
        var pin = CGSize(width: 40, height: 40), big = pin
        if #available(iOS 16.0, *) { pin = CPPointOfInterest.pinImageSize; big = CPPointOfInterest.selectedPinImageSize }
        let points = list.map { s -> CPPointOfInterest in
            let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: s.lat, longitude: s.lon)))
            item.name = s.name
            let price = s.priceGross.map { CarText.dec($0, 2, text.lang) }
            let free = s.totalPoints > 0 ? text.freeLine(s.availablePoints, s.totalPoints) : nil
            let line = [price.map { $0 + " zł/kWh" }, free].compactMap { $0 }.joined(separator: " · ")
            let more = "\(Int(s.maxPowerKw)) kW · " + CarText.km(s.distanceKm, text.lang)
            let color = CarPin.color(free: s.availablePoints, all: s.totalPoints)
            let p = CPPointOfInterest(location: item, title: s.name, subtitle: line, summary: more,
                                      detailTitle: s.name, detailSubtitle: line, detailSummary: more,
                                      pinImage: CarPin.price(price ?? "?", color: color, size: pin))
            if #available(iOS 16.0, *) { p.selectedPinImage = CarPin.price(price ?? "?", color: color, size: big) }
            p.primaryButton = goButton(name: s.name, lat: s.lat, lon: s.lon)
            return p
        }
        nearbyTab.setPointsOfInterest(points, selectedIndex: NSNotFound)
    }
}

// MARK: - przesuwanie mapy przez kierowcę

extension CarPlaySceneDelegate: CPPointOfInterestTemplateDelegate {
    func pointOfInterestTemplate(_ t: CPPointOfInterestTemplate, didChangeMapRegion r: MKCoordinateRegion) {
        // to wywołanie przychodzi też po naszym własnym odświeżeniu pinezek: reagujemy dopiero na wyraźne przesunięcie
        if let old = region {
            let moved = abs(old.center.latitude - r.center.latitude) > old.span.latitudeDelta * 0.3
                || abs(old.center.longitude - r.center.longitude) > old.span.longitudeDelta * 0.3
                || abs(old.span.latitudeDelta - r.span.latitudeDelta) > old.span.latitudeDelta * 0.5
            guard moved else { return }
            region = r
            refreshNearby()
        } else if !shownNearby.isEmpty {
            region = r
        }
    }
}
