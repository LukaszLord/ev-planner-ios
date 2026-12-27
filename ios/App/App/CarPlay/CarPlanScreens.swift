// EV Planner – CarPlay: „Wyznacz trasę” – cel, bateria z trzema wariantami i karta wariantu (treść: CarPlan.swift).
// Limit Apple to pięć ekranów, dlatego po wyborze celu Menu i szukanie znikają: W pobliżu › Warianty › Wariant (albo Trasa) › Postoje › Karta.

import CarPlay

/// Cel: ostatnie cele z planera, a od iOS 27 także szukanie (wcześniej Apple nie dawało go tej kategorii).
@MainActor
final class CarDestScreen: CarScreen {
    private let list: CPListTemplate
    private weak var ui: CarUI?
    private var asked = false
    var template: CPTemplate { list }

    init(_ ui: CarUI) {
        self.ui = ui
        list = CPListTemplate(title: ui.text.s("planHint"), sections: [])
        show([], "…")
    }
    func tripChanged() { }

    func refresh() {
        guard !asked, let ui else { return }
        asked = true
        Task {
            let me = await CarApi.ask("/api/me")
            let l = me.code == 200 ? CarPlan.recent(me.json ?? [:]) : []
            show(l, l.isEmpty ? ui.text.s(me.code == 200 ? "noRecent" : "noNet") : nil)
            if me.code != 200 { asked = false } // bez sieci: spróbujemy przy następnym odświeżeniu
        }
    }

    private func show(_ recent: [CarSpot], _ message: String?) {
        guard let ui else { return }
        var a: [CPListItem] = []
        if #available(iOS 27.0, *) {
            let i = CPListItem(text: ui.text.s("search"), detailText: nil, image: UIImage(systemName: "magnifyingglass"))
            i.accessoryType = .disclosureIndicator
            i.handler = { [weak self] _, done in
                if let self, let ui = self.ui { ui.push(CarSearchScreen(ui) { [weak self] p in self?.open(p) }) }
                done()
            }
            a.append(i)
        }
        for p in recent.prefix(CarList.maxPins - a.count) { // niektóre auta pokazują w liście najwyżej 12 wierszy
            let i = CPListItem(text: p.name, detailText: p.detail, image: UIImage(systemName: "clock"))
            i.handler = { [weak self] _, done in self?.open(p); done() }
            a.append(i)
        }
        if let message {
            let i = CPListItem(text: message, detailText: nil)
            i.isEnabled = false
            a.append(i)
        }
        list.updateSections([CPListSection(items: a)])
    }

    private func open(_ p: CarSpot) { ui?.home { [weak ui] in if let ui { ui.push(CarPlanScreen(ui, p)) } } }
}

/// Bateria na start (stuknięcie otwiera CarBatteryScreen) i trzy warianty do wybranego celu.
@MainActor
final class CarPlanScreen: CarScreen {
    /// Kierowca stuka − / + kilka razy z rzędu; liczymy dopiero, gdy skończy.
    private static let settleNs: UInt64 = 1_500_000_000

    /// Po tylu ms pozycja i bateria z planu są nieaktualne.
    private static let oldMs = 10 * 60_000.0

    private let list: CPListTemplate, to: CarSpot
    private var counted = 0.0
    private weak var ui: CarUI?
    private var me: [String: Any]?, battery: CarPlan.Battery?, plan: CarPlan?, error: String?
    private var busy = true
    private var work: Task<Void, Never>? // nowe liczenie odwołuje poprzednie
    var template: CPTemplate { list }

    init(_ ui: CarUI, _ to: CarSpot) {
        self.ui = ui; self.to = to
        list = CPListTemplate(title: to.name, sections: [])
        show()
    }
    deinit { work?.cancel() }

    /// Plan sam się nie zmienia, liczymy raz. Po dłuższej jeździe (powrót strzałką z „Trasy”) od nowa: z miejsca, gdzie auto teraz jest.
    func refresh() {
        guard ui?.isTop(self) == true, work == nil || (!busy && CarTrip.nowMs() - counted >= CarPlanScreen.oldMs) else { return }
        if work != nil { me = nil; battery = nil }
        count(after: 0)
    }
    var batteryText: String { ui?.text.battery(battery) ?? "" }
    func tripChanged() { }

    func change(up: Bool) {
        guard let b = battery else { return }
        battery = b.changed(up: up)
        count(after: CarPlanScreen.settleNs)
    }

    private func count(after ns: UInt64) {
        work?.cancel()
        busy = true; error = nil
        show()
        work = Task { [weak self] in
            if ns > 0 { try? await Task.sleep(nanoseconds: ns) }
            guard !Task.isCancelled, let r = await self?.answer(), !Task.isCancelled, let self else { return }
            busy = false; plan = r.0; error = r.1; counted = CarTrip.nowMs()
            show()
        }
    }

    /// Plan albo zdanie, dlaczego go nie ma; nil = liczenie odwołane.
    private func answer() async -> (CarPlan?, String?)? {
        guard let ui else { return nil }
        let x = ui.text, price = CarTripStore.price
        if me == nil {
            let r = await CarApi.ask("/api/me")
            guard r.code == 200, let o = r.json else { return (nil, x.s("noNet")) }
            guard CarPlan.hasCar(o) else { return (nil, x.s(CarJson.flag(o, "guest") ? "login" : "planNoCar")) }
            me = o
        }
        guard let me else { return nil }
        if battery == nil {
            let b = CarPlan.battery(me, link: await CarApi.ask("/api/me/car-link").json, now: CarTrip.nowMs())
            if battery == nil { battery = b }
            show() // procent widać, zanim trasa się policzy
        }
        guard let from = await ui.place.find(CarTripStore.running) else { return (nil, x.s(ui.place.allowed ? "noPosition" : "noPermission")) }
        if CarList.km(from.latitude, from.longitude, to.lat, to.lon) < 0.5 { return (nil, x.s("here")) }
        guard !Task.isCancelled, let battery else { return nil }
        let r = await CarApi.ask("/api/planner/route", body: CarPlan.request(me, price, lat: from.latitude, lon: from.longitude, to: to, soc: battery.soc))
        if r.code == 200, let p = r.json.flatMap({ CarPlan.parse($0, price, x, to: to, now: CarTrip.nowMs()) }) { return (p, nil) }
        return (nil, CarPlan.problem(code: r.code, error: r.json.flatMap { CarJson.str($0, "error") }, x))
    }

    private func show() {
        guard let ui else { return }
        let b = CPListItem(text: ui.text.s("planBattery"), detailText: ui.text.batteryLine(battery), image: UIImage(systemName: "battery.75"))
        b.accessoryType = .disclosureIndicator
        b.handler = { [weak self] _, done in if let self, let ui = self.ui, battery != nil { ui.push(CarBatteryScreen(ui, self)) }; done() }
        let rows = ui.text.planRows(plan, busy: busy, error: error, CarTripStore.price).map { r -> CPListItem in
            let i = CPListItem(text: r.title, detailText: r.detail)
            if let k = r.variant, let v = plan?.variants[k] {
                i.accessoryType = .disclosureIndicator
                i.handler = { [weak ui] _, done in if let ui { ui.push(CarVariantScreen(ui, r.title, v)) }; done() }
            }
            return i
        }
        list.updateSections([CPListSection(items: [b] + rows)])
    }
}

/// Bateria na start: duże „− 5 %” i „+ 5 %”. Trasa liczy się na nowo na ekranie wariantów pod spodem.
@MainActor
final class CarBatteryScreen: CarScreen {
    private let info: CPInformationTemplate, plan: CarPlanScreen
    private weak var ui: CarUI?
    var template: CPTemplate { info }

    init(_ ui: CarUI, _ plan: CarPlanScreen) {
        self.ui = ui; self.plan = plan
        info = CPInformationTemplate(title: ui.text.s("planBattery"), layout: .leading, items: [], actions: [])
        info.actions = [step("− 5 %", up: false), step("+ 5 %", up: true)]
        refresh()
    }
    func refresh() { if let ui { info.items = [CPInformationItem(title: plan.batteryText, detail: ui.text.s("planBack"))] } }
    func tripChanged() { }

    private func step(_ title: String, up: Bool) -> CPTextButton {
        CPTextButton(title: title, textStyle: .normal) { [weak self] _ in self?.plan.change(up: up); self?.refresh() }
    }
}

/// Jeden wariant: czas, koszt, postoje. „Jedź” zaczyna jazdę: Trasa na wariantach (strzałka z Trasy do nich wraca), a potem Mapy Apple z całą trasą i postojami.
@MainActor
final class CarVariantScreen: CarScreen {
    let v: CarPlan.Variant
    private let info: CPInformationTemplate
    private weak var ui: CarUI?
    var template: CPTemplate { info }

    init(_ ui: CarUI, _ title: String, _ v: CarPlan.Variant) {
        self.ui = ui; self.v = v
        info = CPInformationTemplate(title: CarText.join(title, v.trip?.trip.to), layout: .twoColumn, items: [], actions: [])
        info.actions = [CPTextButton(title: ui.text.s("drive"), textStyle: .confirm) { [weak self] _ in self?.drive() }]
        if let t = v.trip?.trip, !t.stops.isEmpty {
            info.actions.append(CPTextButton(title: ui.text.s("stops"), textStyle: .normal) { [weak ui] _ in if let ui { ui.push(CarStopsScreen(ui, t)) } })
        }
        show([:])
    }
    func tripChanged() { }

    func refresh() {
        guard !v.stops.isEmpty else { return }
        Task { if let l = await CarApi.byIds(v.stops.map(\.id)) { show(Dictionary(l.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })) } }
    }

    private func show(_ live: [Int: CarStation]) {
        guard let ui else { return }
        info.items = ui.text.variantRows(v, CarTripStore.price, live: live).map { CPInformationItem($0) }
    }

    func drive(maps: Bool = true) {
        guard let ui, let t = v.trip else { return }
        CarTripStore.startOwn(t)
        ui.back { [weak ui] in if let ui { ui.push(CarTripScreen(ui)) { [weak ui] in if maps { ui?.drive(t.trip.route) } } } } // pod spodem zawsze są warianty
    }
}
