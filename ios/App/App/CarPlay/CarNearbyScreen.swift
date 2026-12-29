// EV Planner – CarPlay: mapa Apple z ładowarkami. Cztery odmiany: „W pobliżu” (na spodzie, z filtrami), „Najtańsze”,
// „Moje stacje” i okolica miejsca z „Szukaj miejsca”. Lista jedzie za autem: po kawałku drogi stacje układają się od nowa,
// a co minutę odświeża się zajętość i kilometry.

import CarPlay
import MapKit

@MainActor
final class CarNearbyScreen: NSObject, CarScreen, CPPointOfInterestTemplateDelegate {
    private weak var ui: CarUI?
    private let kind: CarList.Kind
    private let poi: CPPointOfInterestTemplate
    var template: CPTemplate { poi }

    private var stations: [CarStation]?          // nil = jeszcze szukamy
    private var problem: String?                 // klucz napisu zamiast listy
    private var center: CLLocationCoordinate2D?  // dla tego miejsca ułożono listę
    private var used = ""                        // i dla tych filtrów
    private var usedKw = 0                       // moc, dla której ułożono listę: cena jest ze złączy od tej mocy
    private var usedPlugs = CarFilters.dc        // i z tych złączy
    private var again = false                    // w aplikacji zmieniono abonament albo auto: lista od nowa, gdy tylko można
    private var seenSaves = 0                    // po którym zapisie w aplikacji ułożono „Moje stacje”
    private var shownPrice: CarPrice?            // sposób liczenia cen, z którym ją ułożono
    private var shownKm: Int
    private var busy = false, drawn = "", trip: Bool?
    private var quiet = Date.distantPast         // do tej chwili nie przerysowujemy: kierowca ma otwartą kartę stacji

    init(_ ui: CarUI, _ kind: CarList.Kind) {
        self.ui = ui; self.kind = kind
        shownKm = CarTripStore.filters.radius
        poi = CPPointOfInterestTemplate(title: ui.text.s("searching"), pointsOfInterest: [], selectedIndex: NSNotFound)
        super.init()
        poi.pointOfInterestDelegate = self
        tripChanged()
    }

    /// Przyciski u góry ekranu na spodzie: Menu, Filtry i – w czasie jazdy – Trasa.
    func tripChanged() {
        // ceny idą za ustawieniami z telefonu; inna cena = inna kolejność „Najtańszych”
        let price = CarTripStore.price
        if let was = shownPrice, was != price, stations != nil, !busy, Date() >= quiet {
            shownPrice = price
            if kind == .cheap || (kind != .mine && CarTripStore.filters.order == "price") { search() } else { show() }
        }
        // filtry albo gwiazdki ruszone w aplikacji: nowa lista bez dotykania ekranu (gdy na wierzchu jest inny ekran, zrobi to powrót)
        if stations != nil, !busy, Date() >= quiet, ui?.isTop(self) == true, kind == .mine ? seenSaves != ui?.saves : used != CarTripStore.filters.key { search() }
        guard kind == .near, let ui, trip != (CarTripStore.running != nil) else { return }
        trip = CarTripStore.running != nil
        poi.leadingNavigationBarButtons = [CPBarButton(title: ui.text.s("menu")) { [weak ui] _ in if let ui { ui.push(CarMenuScreen(ui)) } }]
        var right = [CPBarButton(title: ui.text.s("filters")) { [weak ui] _ in if let ui { ui.push(CarFilterScreen(ui)) } }]
        if trip == true { right.append(CPBarButton(title: ui.text.s("trip")) { [weak ui] _ in ui?.openTrip() }) }
        poi.trailingNavigationBarButtons = right
    }

    /// Inny abonament albo auto: „Najtańsze” układają się wtedy inaczej, więc lista od nowa, a nie same liczby.
    func pricesChanged() {
        again = true
        if ui?.isTop(self) == true, stations != nil, !busy, Date() >= quiet { search() }
    }

    // MARK: - dane

    func refresh() {
        guard !busy, let ui else { return }
        if stations != nil, kind != .mine, used != CarTripStore.filters.key { quiet = .distantPast; search(); return }
        guard Date() >= quiet else { return }
        // „Moje stacje” zawsze od nowa: gwiazdki mogły dojść albo zniknąć w aplikacji
        guard let old = stations, problem == nil, !away, !again, kind != .mine else { search(); return }
        busy = true
        Task {
            let fresh = await CarApi.byIds(old.map(\.id), minKw: usedKw, plugs: usedPlugs) ?? [] // bez sieci zostaje to, co było
            let by = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), here = ui.place.fresh?.coordinate
            stations = old.map { s in
                var x = by[s.id].map { s.refreshed($0) } ?? s
                if case .place = kind { return x } // tu kilometry liczą się od znalezionego miejsca
                if let c = here { x.distanceKm = CarList.km(c.latitude, c.longitude, s.lat, s.lon) }
                return x
            }
            busy = false
            show()
            tripChanged() // filtry, ceny albo gwiazdki mogły się zmienić w trakcie pytania
        }
    }

    /// Auto odjechało od miejsca, dla którego ułożono listę.
    private var away: Bool {
        guard kind.follows, let c = center, let l = ui?.place.fresh?.coordinate else { return false }
        return CarList.km(c.latitude, c.longitude, l.latitude, l.longitude) > CarList.swapKm(shownKm)
    }

    /// Nowa pozycja: po większym kawałku drogi (albo gdy GPS dopiero się odezwał) lista od nowa, bez czekania na pełną minutę.
    func moved() {
        guard !busy, Date() >= quiet, stations != nil, away || problem == "noPosition" else { return }
        search()
    }

    private func search() {
        guard !busy, let ui else { return }
        busy = true; again = false; seenSaves = ui.saves
        Task {
            if !CarTripStore.priceKnown { await ui.account() } // pierwsze połączenie: od razu ceny i filtry jak w aplikacji
            let f = CarTripStore.filters
            let price = CarTripStore.price
            var at: CLLocationCoordinate2D?, r = CarApi.Reply(), km = f.radius
            if case .place(_, let la, let lo) = kind { at = .init(latitude: la, longitude: lo) } else { at = await ui.place.find(CarTripStore.running) }
            var code: Int?
            if kind == .mine {
                r = await CarApi.favorites(at)
                r.stations = Array(r.stations.sorted { $0.distanceKm < $1.distanceKm }.prefix(CarList.maxPins))
                // serwer wycenia je po najtańszym złączu, także wolnym AC; w aucie wszędzie jest cena szybkiego ładowania
                let fast = Dictionary((await CarApi.byIds(r.stations.map(\.id)) ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                r.stations = r.stations.map { s in fast[s.id].map { s.withPrices(of: $0) } ?? s }
                code = r.code
            } else if let c = at {
                let sort = kind == .cheap ? "price" : f.order
                r = await CarApi.nearby(c, radiusKm: km, sort: sort, f, price)
                r.stations = CarStation.usable(r.stations, max: CarList.maxPins, onlyFree: f.onlyFree)
                if r.code == 200, r.stations.isEmpty, km < CarList.farKm {
                    km = CarList.farKm
                    r = await CarApi.nearby(c, radiusKm: km, sort: sort, f, price)
                    r.stations = CarStation.usable(r.stations, max: CarList.maxPins, onlyFree: f.onlyFree)
                }
                code = r.code
            }
            busy = false
            let p = CarList.problem(kind, code: code, empty: r.stations.isEmpty, allowed: ui.place.allowed, f)
            // przy kłopocie z siecią albo pozycją stara lista zostaje na ekranie: w jeździe jest lepsza niż pusty ekran.
            // Po zmianie filtrów już nie – byłaby nieprawdą.
            if p == "noNet" || p == "noPosition", used == f.key, stations?.isEmpty == false { return }
            let first = stations == nil
            problem = p; stations = r.stations; center = at; used = f.key; shownKm = km; shownPrice = price
            usedKw = kind == .mine ? 0 : f.power; usedPlugs = kind == .mine ? CarFilters.dc : f.plugs
            show()
            // spod Menu brak listy trzeba powiedzieć wprost; na spodzie wystarcza napis u góry (okno przeszkadzałoby w jeździe)
            if first, let p, kind != .near, ui.isTop(self) { ui.message(p) { [weak ui] in ui?.back() } }
            if again || (kind != .mine && used != CarTripStore.filters.key) { search() } // coś zmienione w trakcie szukania
        }
    }

    // MARK: - obraz

    func pointOfInterestTemplate(_ t: CPPointOfInterestTemplate, didChangeMapRegion region: MKCoordinateRegion) { }
    func pointOfInterestTemplate(_ t: CPPointOfInterestTemplate, didSelectPointOfInterest p: CPPointOfInterest) {
        quiet = Date().addingTimeInterval(60) // przerysowanie zamyka otwartą kartę, więc dajemy czas na przeczytanie
    }

    private func show() {
        guard let ui, let list = stations else { return }
        let price = CarTripStore.price, x = ui.text
        // długi komunikat nie zmieści się w tytule: zostaje pierwsze zdanie
        poi.title = problem.map { $0 == "none" ? x.s("noneShort") : x.s($0).components(separatedBy: ". ")[0] } ?? x.listTitle(kind, CarTripStore.filters, shownKm: shownKm)
        var place = false
        if case .place = kind { place = true }
        let rows = list.map { s in (s, x.nearbyLines(s, price, fromPlace: place), x.pin(s, price), x.pinSub(s, price)) }
        // to samo na ekranie = nie ruszamy mapy
        let now = rows.map { "\($0.0.id)|\($0.1.0)|\($0.1.1)|\($0.2)|\($0.0.state)" }.joined(separator: "\n")
        if now == drawn && !list.isEmpty { return }
        drawn = now
        poi.setPointsOfInterest(rows.map { [usedKw, usedPlugs] s, lines, label, sub in
            ui.point(s.name, s.lat, s.lon, lines, label: label, sub: sub, color: CarPin.color(s)) { [weak ui] in
                if let ui { ui.push(CarStationScreen(ui, s.id, s.name, s.lat, s.lon, s, minKw: usedKw, plugs: usedPlugs)) }
            }
        }, selectedIndex: NSNotFound)
    }
}
