// EV Planner – CarPlay: Menu, Filtry, wybór wartości filtra i „Szukaj miejsca”.

import CarPlay

/// Menu – wszystko, co aplikacja umie w aucie, w jednym miejscu.
@MainActor
final class CarMenuScreen: CarScreen {
    private let list: CPListTemplate
    private weak var ui: CarUI?
    private var trip: Bool?
    var template: CPTemplate { list }

    init(_ ui: CarUI) {
        self.ui = ui
        list = CPListTemplate(title: ui.text.s("menu"), sections: [])
        tripChanged()
    }
    func refresh() { }

    func tripChanged() {
        guard trip != (CarTripStore.running != nil) else { return }
        trip = CarTripStore.running != nil
        var a: [CPListItem] = []
        if trip == true { a.append(item("trip", "tripSub", "arrow.triangle.turn.up.right.diamond") { $0.openTrip() }) }
        a.append(item("plan", "planSub", "flag.checkered") { $0.push(CarDestScreen($0)) })
        a.append(item("cheapest", "cheapestSub", "tag") { $0.push(CarNearbyScreen($0, .cheap)) })
        a.append(item("mine", "mineSub", "star") { $0.push(CarNearbyScreen($0, .mine)) })
        // szukanie z klawiaturą Apple dopuszcza w tej kategorii od iOS 27; wcześniej szablon zamknąłby aplikację
        if #available(iOS 27.0, *) { a.append(item("search", "searchSub", "magnifyingglass") { ui in
            ui.push(CarSearchScreen(ui) { [weak ui] p in if let ui { ui.push(CarNearbyScreen(ui, .place(p.name, p.lat, p.lon))) } })
        }) }
        a.append(item("filters", "filtersSub", "slider.horizontal.3") { $0.push(CarFilterScreen($0)) })
        a.append(item("data", "dataSub", "battery.75") { $0.push(CarDataScreen($0)) })
        list.updateSections([CPListSection(items: a)])
    }

    private func item(_ title: String, _ sub: String, _ icon: String, _ run: @escaping (CarUI) -> Void) -> CPListItem {
        let i = CPListItem(text: ui?.text.s(title), detailText: ui?.text.s(sub), image: CarPin.icon(icon))
        i.accessoryType = .disclosureIndicator
        i.handler = { [weak ui] _, done in if let ui { run(ui) }; done() }
        return i
    }
}

/// Filtry – promień, moc, tylko wolne, kolejność i przełącznik pozostałych filtrów z aplikacji. Zmiana od razu się zapisuje, a lista układa się po powrocie.
@MainActor
final class CarFilterScreen: CarScreen {
    private let list: CPListTemplate
    private weak var ui: CarUI?
    private var drawn = ""
    var template: CPTemplate { list }

    init(_ ui: CarUI) {
        self.ui = ui
        list = CPListTemplate(title: ui.text.s("filters"), sections: [])
        refresh()
    }
    /// Zmiana w aplikacji, gdy ten ekran jest otwarty: nowe wartości pojawiają się od razu.
    func tripChanged() { refresh() }

    func refresh() {
        guard let ui else { return }
        let f = CarTripStore.filters, x = ui.text, app = x.phoneFilters(f.phone, CarTripStore.price)
        guard drawn != f.saved + app else { return } // w jeździe wołane co chwilę
        drawn = f.saved + app
        // zawsze ten sam wiersz; przełącznik tylko wtedy, gdy w aplikacji jest co wyłączać
        let other = CPListItem(text: x.s("phTitle"), detailText: app, image: nil,
                               accessoryImage: f.phone.any ? CarPin.icon(f.phoneOn ? "checkmark.circle.fill" : "circle") : nil, accessoryType: .none)
        other.handler = { [weak self] _, done in if f.phone.any { CarTripStore.filters.phoneOn.toggle(); self?.refresh() }; done() }
        let free = CPListItem(text: x.s("onlyFree"), detailText: x.s("onlyFreeSub"), image: nil,
                              accessoryImage: CarPin.icon(f.onlyFree ? "checkmark.circle.fill" : "circle"), accessoryType: .none)
        free.handler = { [weak self] _, done in CarTripStore.filters.onlyFree.toggle(); self?.refresh(); done() }
        list.updateSections([CPListSection(items: [
            choice("radius", CarFilters.radii.map { "\($0) km" }, CarFilters.radii.firstIndex(of: f.radius)) { CarTripStore.filters.radius = CarFilters.radii[$0] },
            choice("power", f.powerChoices.map(x.powerName), f.powerChoices.firstIndex(of: f.power)) { CarTripStore.filters.power = f.powerChoices[$0] },
            free,
            choice("order", CarFilters.orders.map(x.orderName), CarFilters.orders.firstIndex(of: f.order)) { CarTripStore.filters.order = CarFilters.orders[$0] },
            other
        ])])
    }

    private func choice(_ title: String, _ names: [String], _ now: Int?, _ set: @escaping (Int) -> Void) -> CPListItem {
        let i = CPListItem(text: ui?.text.s(title), detailText: names[now ?? 0])
        i.accessoryType = .disclosureIndicator
        i.handler = { [weak ui] _, done in if let ui { ui.push(CarChoiceScreen(ui, title, names, now ?? 0, set)) }; done() }
        return i
    }
}

/// Wybór jednej wartości filtra; jedno stuknięcie zapisuje i wraca.
@MainActor
final class CarChoiceScreen: CarScreen {
    private let list: CPListTemplate
    var template: CPTemplate { list }

    init(_ ui: CarUI, _ title: String, _ names: [String], _ now: Int, _ set: @escaping (Int) -> Void) {
        let items = names.enumerated().map { n, name -> CPListItem in
            let i = CPListItem(text: name, detailText: nil, image: nil, accessoryImage: n == now ? CarPin.icon("checkmark") : nil, accessoryType: .none)
            i.handler = { [weak ui] _, done in set(n); ui?.back(); done() }
            return i
        }
        list = CPListTemplate(title: ui.text.s(title), sections: [CPListSection(items: items)])
    }
    func refresh() { }
    func tripChanged() { }
}

/// Szukanie miasta albo adresu: „Szukaj miejsca” (potem ładowarki w okolicy) i cel w „Wyznacz trasę”. Klawiaturę daje CarPlay; wiele aut blokuje ją w jeździe.
@MainActor
final class CarSearchScreen: NSObject, CarScreen, CPSearchTemplateDelegate {
    private let search = CPSearchTemplate()
    private weak var ui: CarUI?
    private var last = ""
    private let picked: (CarSpot) -> Void
    var template: CPTemplate { search }

    init(_ ui: CarUI, _ picked: @escaping (CarSpot) -> Void) {
        self.ui = ui; self.picked = picked
        super.init()
        search.delegate = self
    }
    func refresh() { }
    func tripChanged() { }

    func searchTemplate(_ t: CPSearchTemplate, updatedSearchText text: String, completionHandler done: @escaping ([CPListItem]) -> Void) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        last = q
        guard q.count >= 3 else { done([]); return }
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000) // pytamy serwer dopiero, gdy kierowca przestanie pisać
            guard q == last, let ui else { done([]); return }
            let r = await CarApi.places(q, ui.place.fresh?.coordinate)
            guard q == last else { done([]); return } // odpowiedź na starszy napis
            guard let r, !r.isEmpty else {
                let i = CPListItem(text: ui.text.s(r == nil ? "noNet" : "searchNone"), detailText: nil)
                i.isEnabled = false
                done([i])
                return
            }
            done(r.prefix(12).map { p in
                let i = CPListItem(text: p.name, detailText: p.detail)
                i.userInfo = p
                return i
            })
        }
    }

    func searchTemplate(_ t: CPSearchTemplate, selectedResult item: CPListItem, completionHandler done: @escaping () -> Void) {
        if let p = item.userInfo as? CarSpot { picked(p) }
        done()
    }
}
