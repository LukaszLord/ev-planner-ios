// EV Planner – CarPlay: trwająca jazda (dane podaje strona, zob. CarTrip.swift).

import CarPlay
import MapKit

/// Trasa: następny postój, bateria, ładowanie, wolne miejsca i meta.
@MainActor
final class CarTripScreen: CarScreen {
    private let info: CPInformationTemplate
    private weak var ui: CarUI?
    private var rows: [CarText.Row] = [], buttons = ""
    var template: CPTemplate { info }

    init(_ ui: CarUI) {
        self.ui = ui
        info = CPInformationTemplate(title: ui.text.s("trip"), layout: .twoColumn, items: [], actions: [])
        show()
    }

    func refresh() {
        tripChanged()
        ui?.refreshStops(CarTripStore.running) { [weak self] in self?.show() }
    }
    /// Po końcu jazdy zostaje „W pobliżu”.
    func tripChanged() { if CarTripStore.running == nil { ui?.home() } else { show() } }

    private var loud: Bool?
    /// Przy trasie z auta u góry ekranu: głos włącz / wycisz i „Dane z auta”.
    private func corner(_ own: Bool) {
        let now = own ? CarTripStore.voice : nil
        guard now != loud else { return }
        loud = now
        guard let now, let sound = UIImage(systemName: now ? "speaker.wave.2.fill" : "speaker.slash.fill"), let battery = UIImage(systemName: "battery.75") else {
            info.trailingNavigationBarButtons = []
            return
        }
        info.trailingNavigationBarButtons = [
            CPBarButton(image: sound) { [weak self] _ in CarTripStore.voice = !now; self?.corner(true) },
            CPBarButton(image: battery) { [weak ui] _ in if let ui { ui.push(CarDataScreen(ui)) } }
        ]
    }

    private func show() {
        guard let ui, let t = CarTripStore.running else { return }
        let n = t.ahead.first, new = ui.text.nextRows(t, live: n.flatMap { ui.live[$0.id] }, now: CarTrip.nowMs())
        info.title = ui.text.nextTitle(t)
        corner(t.own)
        if new != rows { rows = new; info.items = new.map { CPInformationItem($0) } }
        // przyciski zmieniamy tylko wtedy, gdy prowadzą gdzie indziej: podmiana w chwili stuknięcia gubi stuknięcie
        let route = t.route, key = "\(route),\(n != nil),\(t.own)"
        guard key != buttons else { return }
        buttons = key
        var a: [CPTextButton] = []
        if !route.isEmpty { a.append(ui.goButton(route)) } // cała reszta trasy, nie tylko najbliższy postój
        if n != nil { a.append(CPTextButton(title: ui.text.s("stops"), textStyle: .normal) { [weak ui] _ in if let ui { ui.push(CarStopsScreen(ui)) } }) }
        // trasę wyznaczoną w aucie kończy się w aucie; jazdę ze śledzeniem w telefonie
        if t.own { a.append(CPTextButton(title: ui.text.s("endTrip"), textStyle: .cancel) { _ in CarTripStore.endOwn() }) }
        info.actions = a
    }
}

/// Postoje trwającej jazdy (te przed autem) albo dopiero wybieranego wariantu (variant), na mapie Apple: numer i wolne miejsca na pinezce. Linii trasy i mety Apple tu nie dopuszcza.
@MainActor
final class CarStopsScreen: NSObject, CarScreen, CPPointOfInterestTemplateDelegate {
    private let poi: CPPointOfInterestTemplate
    private weak var ui: CarUI?
    private var drawn = "", plan: [Int] = []
    private let variant: CarTrip?
    private var trip: CarTrip? { variant ?? CarTripStore.running }
    private var quiet = Date.distantPast // kierowca ma otwartą kartę postoju: nie przerysowujemy
    var template: CPTemplate { poi }

    init(_ ui: CarUI, _ variant: CarTrip? = nil) {
        self.ui = ui; self.variant = variant
        poi = CPPointOfInterestTemplate(title: ui.text.s("stops"), pointsOfInterest: [], selectedIndex: NSNotFound)
        super.init()
        poi.pointOfInterestDelegate = self
        show()
    }

    func refresh() {
        if Date() >= quiet { show() }
        ui?.refreshStops(trip) { [weak self] in if let self, Date() >= self.quiet { self.show() } }
    }
    /// Kilometry zmieniają się co chwilę i czekają na pełną minutę; nowy plan albo miniony postój widać od razu.
    func tripChanged() { if let t = trip, t.ahead.map(\.id) != plan { show() } }

    func pointOfInterestTemplate(_ t: CPPointOfInterestTemplate, didChangeMapRegion region: MKCoordinateRegion) { }
    func pointOfInterestTemplate(_ t: CPPointOfInterestTemplate, didSelectPointOfInterest p: CPPointOfInterest) { quiet = Date().addingTimeInterval(60) }

    private func show() {
        guard let ui, let t = trip else { return } // koniec jazdy zamyka wszystko CarTripScreen (leży pod spodem)
        plan = t.ahead.map(\.id)
        poi.title = t.ahead.isEmpty ? ui.text.s("noMore") : ui.text.stopsTitle(t)
        let rows = t.ahead.prefix(CarList.maxPins).enumerated().map { i, p in (p, ui.live[p.id], ui.text.stopLines(p, ui.live[p.id]), ui.text.stopPin(i, ui.live[p.id])) }
        let now = rows.map { "\($0.0.id)|\($0.2.0)|\($0.2.1)|\($0.3)|\(String(describing: $0.1?.state))" }.joined(separator: "\n")
        guard now != drawn else { return }
        drawn = now
        poi.setPointsOfInterest(rows.map { p, live, lines, label in
            ui.point(p.name, p.lat, p.lon, lines, label: label, color: CarPin.color(live)) { [weak ui] in
                var x = live
                if let km = p.km { x?.distanceKm = km } // kilometry po trasie, nie w linii prostej
                if let ui { ui.push(CarStationScreen(ui, p.id, p.name, p.lat, p.lon, x)) }
            }
        }, selectedIndex: NSNotFound)
    }
}
