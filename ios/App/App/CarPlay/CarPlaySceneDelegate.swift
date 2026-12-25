// EV Planner – ekran auta (Apple CarPlay, kategoria „EV charging”), gotowe szablony Apple. Te same ekrany co w Android Auto:
//   Trasa      – następny postój: km, bateria na miejscu, ładowanie, wolne miejsca, przycisk „Jedź” (tylko w czasie jazdy),
//   Postoje    – postoje przed autem i meta; stuknięcie otwiera kartę ładowarki (tylko w czasie jazdy),
//   W pobliżu  – do 12 najbliższych szybkich ładowarek na mapie Apple, cena na pinezce, kolor = zajętość,
//   Najtańsze  – to samo od najtańszej.
// W Android Auto przechodzi się między nimi przyciskami, tu są zakładkami u góry (CarPlay ma do tego gotowy szablon).
// Nawigację prowadzą Mapy Apple, my tylko przekazujemy im cel. iOS pokaże aplikację w aucie dopiero, gdy Apple przyzna
// uprawnienie com.apple.developer.carplay-charging (App/EVPlannerCarPlay.entitlements).

import CarPlay
import MapKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var ui: CPInterfaceController?
    private weak var scene: CPTemplateApplicationScene?
    private var text = CarText(nil)
    private var tabs: CPTabBarTemplate?
    private var tripTab: CPInformationTemplate?
    private var stopsTab: CPListTemplate?
    private var near: NearbyTab?, cheap: NearbyTab?
    private var timer: Timer?
    private var live: [Int: CarStation] = [:] // świeża zajętość postojów (numer stacji → stacja)

    // MARK: - podłączenie i odłączenie auta

    func templateApplicationScene(_ s: CPTemplateApplicationScene, didConnect c: CPInterfaceController) {
        ui = c; scene = s
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(tripChanged), name: CarTripStore.changed, object: nil)
        // co minutę: wiek danych i zajętość (częściej nie trzeba, a szablon z mapą nie lubi częstych zmian)
        timer = Timer.scheduledTimer(timeInterval: 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        tick()
    }

    func templateApplicationScene(_ s: CPTemplateApplicationScene, didDisconnectInterfaceController c: CPInterfaceController) {
        timer?.invalidate(); timer = nil
        NotificationCenter.default.removeObserver(self)
        ui = nil; tabs = nil; tripTab = nil; stopsTab = nil; near = nil; cheap = nil
    }

    // MARK: - zakładki

    /// Nowe zakładki: przy podłączeniu auta i po zmianie języka w aplikacji.
    private func build() {
        text = CarText(CarTripStore.lang)
        near = NearbyTab(text.s("nearby"), "mappin.and.ellipse", "distance", text) { [weak self] in self?.go($0, $1) }
        cheap = NearbyTab(text.s("cheapest"), "tag", "price", text) { [weak self] in self?.go($0, $1) }
        tripTab = nil; stopsTab = nil
        let bar = CPTabBarTemplate(templates: arrange())
        bar.delegate = self
        tabs = bar
        ui?.setRootTemplate(bar, animated: false, completion: nil)
        showTrip()
    }

    /// „Trasa” i „Postoje” są tylko w czasie jazdy, na początku; bez jazdy zostają same ładowarki.
    private func arrange() -> [CPTemplate] {
        if CarTripStore.running == nil { tripTab = nil; stopsTab = nil }
        else if tripTab == nil {
            let t = CPInformationTemplate(title: text.s("trip"), layout: .twoColumn, items: [], actions: [])
            t.tabTitle = text.s("trip"); t.tabImage = UIImage(systemName: "bolt.car")
            let l = CPListTemplate(title: text.s("stops"), sections: [])
            l.tabTitle = text.s("stops"); l.tabImage = UIImage(systemName: "list.number")
            tripTab = t; stopsTab = l
        }
        let all: [CPTemplate?] = [tripTab, stopsTab, near?.template, cheap?.template]
        return Array(all.compactMap { $0 }.prefix(CPTabBarTemplate.maximumTabCount))
    }

    @objc private func tripChanged() {
        if CarText(CarTripStore.lang).lang != text.lang { build(); refreshNearby(); return }
        // jazda się zaczęła albo skończyła → inny zestaw zakładek
        if (CarTripStore.running != nil) != (tripTab != nil) { tabs?.updateTemplates(arrange()); refreshStops() }
        showTrip()
    }

    @objc private func tick() {
        tripChanged()   // wiek danych; jazda mogła też wygasnąć (12 h ciszy)
        refreshStops()
        refreshNearby()
    }

    private func refreshNearby() {
        near?.refresh()
        cheap?.refresh()
    }

    // MARK: - Trasa i Postoje

    private func showTrip() {
        guard let t = CarTripStore.running, let trip = tripTab, let list = stopsTab else { return }
        let next = t.ahead.first
        trip.title = text.nextTitle(t)
        trip.items = text.nextRows(t, live: next.flatMap { live[$0.id] }, now: CarTrip.nowMs()).map(CarPlaySceneDelegate.item)
        if let n = next { trip.actions = [goButton(n.lat, n.lon)] }
        else if let la = t.toLat, let lo = t.toLon { trip.actions = [goButton(la, lo)] }
        else { trip.actions = [] }

        // część aut pokazuje najwyżej 12 wierszy: ostatni jest zawsze dla mety
        let size = CPListItem.maximumImageSize
        let max = Swift.max(2, min(12, CPListTemplate.maximumItemCount))
        var rows = t.ahead.prefix(max - 1).enumerated().map { i, s -> CPListItem in
            let x = live[s.id]
            let r = CPListItem(text: s.name, detailText: text.stopLine(s, x), image: CarPin.dot("\(i + 1)", CarPin.color(x), size))
            r.accessoryType = .disclosureIndicator
            r.handler = { [weak self] _, done in self?.openStation(s); done() }
            return r
        }
        if t.to != nil || t.left != nil {
            rows.append(CPListItem(text: t.to ?? text.s("dest"), detailText: text.destLine(t), image: CarPin.dot(text.s("destLabel"), CarPin.accent, size)))
        }
        list.updateSections([CPListSection(items: rows, header: text.stopsHeader(t), sectionIndexTitle: nil)])
    }

    /// Karta ładowarki z listy postojów: od razu z tym, co wiemy, potem świeże dane.
    private func openStation(_ s: CarTrip.Stop) {
        let card = CPInformationTemplate(title: s.name, layout: .twoColumn, items: text.stationRows(live[s.id], CarTripStore.price).map(CarPlaySceneDelegate.item),
                                         actions: [goButton(s.lat, s.lon)])
        ui?.pushTemplate(card, animated: true, completion: nil)
        Task {
            guard let x = await CarApi.byIds([s.id])?.first else { return } // bez sieci zostaje to, co było
            card.items = text.stationRows(x, CarTripStore.price).map(CarPlaySceneDelegate.item)
        }
    }

    /// Świeża zajętość postojów przed autem.
    private func refreshStops() {
        guard let ids = CarTripStore.running?.ahead.map(\.id), !ids.isEmpty else { return }
        Task {
            guard let l = await CarApi.byIds(ids) else { return }
            live = Dictionary(l.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            showTrip()
        }
    }

    private static func item(_ r: CarText.Row) -> CPInformationItem { CPInformationItem(title: r.title, detail: r.detail) }

    // MARK: - „Jedź”

    private func goButton(_ lat: Double, _ lon: Double) -> CPTextButton {
        CPTextButton(title: text.s("drive"), textStyle: .confirm) { [weak self] _ in self?.go(lat, lon) }
    }

    /// Mapy Apple na ekranie auta (scene.open – tak każe Apple; UIApplication.open otworzyłoby je na telefonie).
    private func go(_ lat: Double, _ lon: Double) {
        guard let u = URL(string: String(format: "maps://?daddr=%.6f,%.6f&dirflg=d", lat, lon)) else { return }
        scene?.open(u, options: nil) { [weak self] ok in
            guard !ok, let self else { return }
            let a = CPAlertTemplate(titleVariants: [self.text.s("noNav")], actions: [CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
                self?.ui?.dismissTemplate(animated: true, completion: nil)
            }])
            self.ui?.presentTemplate(a, animated: true, completion: nil)
        }
    }
}

extension CarPlaySceneDelegate: CPTabBarTemplateDelegate {
    /// Wejście na zakładkę z ładowarkami układa listę od nowa wokół auta.
    func tabBarTemplate(_ bar: CPTabBarTemplate, didSelect t: CPTemplate) {
        if t === near?.template { near?.search() }
        if t === cheap?.template { cheap?.search() }
    }
}

/// Zakładka z mapą ładowarek. Lista zmienia się po wejściu na zakładkę albo gdy auto odjechało, a co minutę sama zajętość –
/// żeby pinezki nie skakały kierowcy pod palcem.
@MainActor
private final class NearbyTab {
    /// Najpierw szukamy blisko; dopiero gdy nic nie ma – daleko (np. autostrada za granicą).
    static let nearKm = 30.0, farKm = 100.0
    /// Tyle pinezek mieści szablon Apple.
    static let maxPins = 12
    /// Po tylu km od ostatniego szukania lista układa się od nowa.
    static let movedKm = 5.0

    let template: CPPointOfInterestTemplate
    private let title: String, sort: String, text: CarText
    private let go: (Double, Double) -> Void
    private let place = CarPlace()
    private var stations: [CarStation] = []
    private var center: CLLocationCoordinate2D?
    private var busy = false

    init(_ title: String, _ icon: String, _ sort: String, _ text: CarText, go: @escaping (Double, Double) -> Void) {
        self.title = title; self.sort = sort; self.text = text; self.go = go
        template = CPPointOfInterestTemplate(title: text.s("searching"), pointsOfInterest: [], selectedIndex: NSNotFound)
        template.tabTitle = title
        template.tabImage = UIImage(systemName: icon)
    }

    /// Co minutę: nowa lista, gdy jej nie ma albo auto odjechało; inaczej tylko zajętość.
    func refresh() {
        guard !busy else { return }
        guard !stations.isEmpty, let c = center else { search(); return }
        busy = true
        Task {
            defer { busy = false }
            if let p = await place.find(CarTripStore.running),
               CLLocation(latitude: p.latitude, longitude: p.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) > NearbyTab.movedKm * 1000 {
                await load()
                return
            }
            guard let fresh = await CarApi.byIds(stations.map(\.id)) else { return }
            let by = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let new = stations.map { s in by[s.id].map { s.withOccupancy(of: $0) } ?? s }
            // przerysowanie zamyka otwartą kartę stacji, dlatego tylko gdy zajętość naprawdę się zmieniła
            guard zip(new, stations).contains(where: { text.occupancy($0) != text.occupancy($1) }) else { return }
            stations = new
            show()
        }
    }

    /// Lista od nowa wokół auta.
    func search() {
        guard !busy else { return }
        busy = true
        Task { await load(); busy = false }
    }

    private func load() async {
        guard let c = await place.find(CarTripStore.running) else { problem(place.allowed ? "noPosition" : "noPermission"); return }
        let take = NearbyTab.maxPins + 6
        guard var l = await CarApi.nearby(c, radiusKm: NearbyTab.nearKm, take: take, sort: sort) else { problem("noNet"); return }
        l = CarStation.usable(l, max: NearbyTab.maxPins)
        if l.isEmpty {
            guard let far = await CarApi.nearby(c, radiusKm: NearbyTab.farKm, take: take, sort: sort) else { problem("noNet"); return }
            l = CarStation.usable(far, max: NearbyTab.maxPins)
        }
        center = c
        stations = l
        if l.isEmpty { template.title = text.s("none"); template.setPointsOfInterest([], selectedIndex: NSNotFound) } else { show() }
    }

    /// Kłopot zamiast listy; stara lista zostaje – w jeździe lepsza niż pusty ekran.
    private func problem(_ key: String) { if stations.isEmpty { template.title = text.s(key) } }

    private func show() {
        let price = CarTripStore.price
        var pin = CGSize(width: 40, height: 40), big = pin // iOS 15 nie podaje wymiaru
        if #available(iOS 16.0, *) { pin = CPPointOfInterest.pinImageSize; big = CPPointOfInterest.selectedPinImageSize }
        template.title = title
        template.setPointsOfInterest(stations.map { s in
            let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: s.lat, longitude: s.lon)))
            item.name = s.name
            let (a, b) = text.nearbyLines(s, price), label = text.pin(price.station(s)), color = CarPin.color(s)
            let rows = text.stationRows(s, price)
            let p = CPPointOfInterest(location: item, title: s.name, subtitle: a, summary: b,
                                      detailTitle: s.name, detailSubtitle: a, detailSummary: b + "\n" + rows[1].title + ": " + rows[1].detail,
                                      pinImage: CarPin.price(label, color, pin))
            if #available(iOS 16.0, *) { p.selectedPinImage = CarPin.price(label, color, big) }
            p.primaryButton = CPTextButton(title: text.s("drive"), textStyle: .confirm) { [go] _ in go(s.lat, s.lon) }
            return p
        }, selectedIndex: NSNotFound)
    }
}
