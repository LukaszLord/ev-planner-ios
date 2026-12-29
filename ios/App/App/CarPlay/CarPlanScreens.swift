// EV Planner – CarPlay: „Wyznacz trasę” – cel, bateria z trzema wariantami i karta wariantu (treść: CarPlan.swift, „Więcej opcji”: CarOptionScreens.swift).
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
            let i = CPListItem(text: ui.text.s("search"), detailText: nil, image: CarPin.icon("magnifyingglass"))
            i.accessoryType = .disclosureIndicator
            i.handler = { [weak self] _, done in
                if let self, let ui = self.ui { ui.push(CarSearchScreen(ui) { [weak self] p in self?.open(p) }) }
                done()
            }
            a.append(i)
        }
        for p in recent.prefix(CarList.maxPins - a.count) { // niektóre auta pokazują w liście najwyżej 12 wierszy
            let i = CPListItem(text: p.name, detailText: p.detail, image: CarPin.icon("clock"))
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

/// Bateria na start i na mecie, trzy warianty do wybranego celu i „Więcej opcji” (jak w telefonie: prosty widok, reszta za jednym stuknięciem).
@MainActor
final class CarPlanScreen: CarScreen {
    /// Zmiany liczymy raz, po powrocie na ten ekran (każde liczenie trwa i kosztuje); chwila zwłoki, gdyby kierowca zaraz otworzył coś jeszcze.
    private static let settleNs: UInt64 = 400_000_000
    /// Po tylu ms pozycja i bateria z planu są nieaktualne.
    private static let oldMs = 10 * 60_000.0

    private let list: CPListTemplate, to: CarSpot
    private var counted = 0.0, countedNo = 0 // kiedy i przy jakim stanie konta policzono trasę
    private weak var ui: CarUI?
    /// Konto z naniesionymi zmianami z ekranu auta; nil = jeszcze nieodczytane albo bez auta.
    private(set) var me: [String: Any]?
    private var edits = CarOptions() // to, czego na koncie jeszcze nie ma
    private var battery: CarPlan.Battery?, plan: CarPlan?, error: String?
    private var busy = true, dirty = false, unsaved = false // dirty = coś zmienione, trasa jeszcze niepoliczona
    private var work: Task<Void, Never>? // nowe liczenie odwołuje poprzednie
    var template: CPTemplate { list }

    init(_ ui: CarUI, _ to: CarSpot) {
        self.ui = ui; self.to = to
        list = CPListTemplate(title: to.name, sections: [])
        show()
    }

    /// Plan sam się nie zmienia, liczymy raz. Po dłuższej jeździe (powrót strzałką z „Trasy”) od nowa: z miejsca, gdzie auto teraz jest.
    func refresh() {
        guard ui?.isTop(self) == true else { return }
        // w aplikacji zmieniono auto, ustawienia planera, abonament albo sposób liczenia cen: trasa jeszcze raz, z nowym kontem
        if !busy, !dirty, edits.isEmpty, me != nil, countedNo != ui?.planNo { me = nil; count(after: 0); return }
        if dirty { count(after: CarPlanScreen.settleNs); return }
        guard work == nil || (!busy && CarTrip.nowMs() - counted >= CarPlanScreen.oldMs) else { return }
        if work != nil { me = nil; battery = nil }
        count(after: 0)
    }
    var batteryText: String { ui?.text.battery(battery) ?? "" }
    func text(_ n: CarOptions.Num) -> String { ui?.text.number(n, me, maxKmh: busy ? nil : plan?.maxKmh) ?? "" }
    func tripChanged() { if countedNo != ui?.planNo { refresh() } }
    func pricesChanged() { } // to samo zgłasza planNo

    // ---------------- zmiany z ekranów obok ----------------

    /// − 5 % / + 5 % baterii na start. Procent odczytany z auta jest pewny, więc bez ręcznej zmiany, tak jak suwak w telefonie.
    func change(up: Bool) {
        guard let b = battery, !b.live else { return }
        battery = b.changed(up: up)
        again()
    }
    /// Ustawienia planera: widać je od razu, na konto idą razem z następnym liczeniem trasy.
    func set(_ key: String, _ value: Any) { if let m = me { me = edits.set(m, key, value); again() } }
    func setLoad(roof: Bool, trailer: String?) { if let m = me { me = edits.setLoad(m, roof: roof, trailer: trailer); again() } }
    func step(_ n: CarOptions.Num, up: Bool) { if let m = me { set(n.key, n.step(n.of(m), up: up)) } }

    private func again() {
        work?.cancel() // liczenie w toku dotyczy starych liczb
        busy = true; dirty = true; error = nil; unsaved = false
        show()
    }

    // ---------------- liczenie ----------------

    private func count(after ns: UInt64) {
        work?.cancel()
        busy = true; error = nil; countedNo = ui?.planNo ?? 0
        show()
        work = Task { [weak self] in
            if ns > 0 { try? await Task.sleep(nanoseconds: ns) }
            guard !Task.isCancelled else { return }
            self?.dirty = false
            guard let r = await self?.answer(), !Task.isCancelled, let self else { return }
            busy = false; plan = r.0; error = r.1; counted = CarTrip.nowMs()
            show()
            if unsaved, let ui, ui.isTop(self) { ui.say(ui.text.s("goalUnsaved")) }
        }
    }

    /// Plan albo zdanie, dlaczego go nie ma; nil = liczenie odwołane.
    private func answer() async -> (CarPlan?, String?)? {
        guard let ui else { return nil }
        let x = ui.text, price = CarTripStore.price
        let ask: CarOptions.Ask = { path, method, body in await CarApi.ask(path, method: method, body: body) }
        if !edits.isEmpty {
            let saved = await edits.save(ask)
            if Task.isCancelled { return nil } // zmiany zostają i zapisze je następne liczenie
            // gdy zapis się nie uda, ta trasa i tak liczy się z tym, co widać na ekranie
            if let saved { me = saved; edits = CarOptions(); ui.planSaved() } else { unsaved = true }
        }
        if me == nil {
            let r = await CarApi.ask("/api/me")
            if Task.isCancelled { return nil }
            guard r.code == 200, let o = r.json else { return (nil, x.s("noNet")) }
            guard CarPlan.hasCar(o) else { return (nil, x.s(CarJson.flag(o, "guest") ? "login" : "planNoCar")) }
            me = edits.isEmpty ? o : edits.over(o)
        }
        guard let me else { return nil }
        if battery == nil {
            let b = CarPlan.battery(me, link: await CarLink.fresh(ask, now: CarTrip.nowMs()), now: CarTrip.nowMs())
            if Task.isCancelled { return nil }
            battery = b
            show() // procent widać, zanim trasa się policzy
        }
        guard let from = await ui.place.find(CarTripStore.running) else { return (nil, x.s(ui.place.allowed ? "noPosition" : "noPermission")) }
        if CarList.km(from.latitude, from.longitude, to.lat, to.lon) < 0.5 { return (nil, x.s("here")) }
        guard !Task.isCancelled, let battery else { return nil }
        let q = CarPlan.request(me, price, lat: from.latitude, lon: from.longitude, to: to, soc: battery.soc)
        let r = await CarApi.ask("/api/planner/route", method: "POST", body: q)
        if r.code == 200, let o = r.json,
           let p = CarPlan.parse(o, price, x, to: to, now: CarTrip.nowMs(), energy: CarPlan.energy(me, request: q, o), soc: battery.soc) { return (p, nil) }
        return (nil, CarPlan.problem(code: r.code, error: r.json.flatMap { CarJson.str($0, "error") }, x))
    }

    // ---------------- wiersze ----------------

    private func show() {
        guard let ui else { return }
        let x = ui.text
        let rows = x.planRows(plan, busy: busy, error: error, CarTripStore.price).map { r -> CPListItem in
            let i = CPListItem(text: r.title, detailText: r.detail)
            if let k = r.variant, let v = plan?.variants[k] {
                i.accessoryType = .disclosureIndicator
                i.handler = { [weak ui] _, done in if let ui { ui.push(CarVariantScreen(ui, ui.text.s(CarPlan.names[k]), v)) }; done() }
            } else if let more = r.more {
                i.accessoryType = .disclosureIndicator
                i.handler = { [weak ui] _, done in ui?.say(more); done() }
            }
            return i
        }
        let goal = me == nil ? "…" : CarText.join(text(.goal), x.s("planCheck"))
        list.updateSections([CPListSection(items: [
            row("planBattery", x.batteryLine(battery), "battery.75", battery.map { !$0.live } ?? false) { $0.push(CarStepScreen($0, $1, nil)) },
            row("goal", goal, "flag.checkered", me != nil) { $0.push(CarStepScreen($0, $1, .goal)) }
        ] + rows + [row("opt", x.optionsLine(me), "slider.horizontal.3", me != nil) { $0.push(CarOptionsScreen($0, $1)) }])])
    }
    /// Wiersz, który otwiera ekran obok; gdy nie ma czego zmieniać (jeszcze albo bateria z auta), sam napis.
    private func row(_ title: String, _ detail: String, _ icon: String, _ ready: Bool, _ open: @escaping (CarUI, CarPlanScreen) -> Void) -> CPListItem {
        let i = CPListItem(text: ui?.text.s(title), detailText: detail, image: CarPin.icon(icon))
        if ready { i.accessoryType = .disclosureIndicator }
        i.handler = { [weak self] _, done in if ready, let self, let ui = self.ui { open(ui, self) }; done() }
        return i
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
