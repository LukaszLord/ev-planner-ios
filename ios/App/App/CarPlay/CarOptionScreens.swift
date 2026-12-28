// EV Planner – CarPlay: „Więcej opcji” planera, ekran jednej liczby z − 5 / + 5 i „Dane z auta” (jak w Android Auto 1.1.7).

import CarPlay

/// „Więcej opcji” – jak w planerze w telefonie: prosty ekran i pełniejszy za jednym stuknięciem, w tej samej kolejności i z tymi samymi nazwami.
@MainActor
final class CarOptionsScreen: CarScreen {
    private let list: CPListTemplate, plan: CarPlanScreen
    private weak var ui: CarUI?
    var template: CPTemplate { list }

    init(_ ui: CarUI, _ plan: CarPlanScreen) {
        self.ui = ui; self.plan = plan
        list = CPListTemplate(title: ui.text.s("opt"), sections: [])
        refresh()
    }
    func tripChanged() { }

    func refresh() {
        guard let ui, let me = plan.me else { return }
        let x = ui.text, plan = self.plan, on = CarOptions.roof(me), trailer = CarOptions.trailer(me)
        let roof = CPListItem(text: x.s("optRoof"), detailText: nil, image: nil, accessoryImage: CarPin.icon(on ? "checkmark.circle.fill" : "circle"), accessoryType: .none)
        roof.handler = { [weak self] _, done in plan.setLoad(roof: !on, trailer: trailer); self?.refresh(); done() }
        let rows: [CPListItem] = [
            roof,
            choice("optTrailer", CarText.trailers.map(x.trailerName), CarText.trailers.firstIndex(of: trailer) ?? 0) { plan.setLoad(roof: on, trailer: CarText.trailers[$0]) },
            choice("optAvoid", x.avoidNames, CarText.avoid(me)) {
                plan.set("avoidTolls", $0 & 1 != 0)
                plan.set("avoidFerries", $0 & 2 != 0)
            }
        ] + [CarOptions.Num.reserve, .max, .speed].map { n in
            row(n.title, plan.text(n)) { $0.push(CarStepScreen($0, plan, n)) }
        }
        list.updateSections([CPListSection(items: rows)])
    }

    private func choice(_ title: String, _ names: [String], _ now: Int, _ set: @escaping (Int) -> Void) -> CPListItem {
        row(title, names[now]) { $0.push(CarChoiceScreen($0, title, names, now, set)) }
    }
    private func row(_ title: String, _ detail: String, _ open: @escaping (CarUI) -> Void) -> CPListItem {
        let i = CPListItem(text: ui?.text.s(title), detailText: detail)
        i.accessoryType = .disclosureIndicator
        i.handler = { [weak ui] _, done in if let ui { open(ui) }; done() }
        return i
    }
}

/// Jedna liczba planera i dwa duże przyciski: bateria na start (what = nil) albo liczba z ustawień. Trasa liczy się na nowo po
/// powrocie na ekran wariantów.
@MainActor
final class CarStepScreen: CarScreen {
    private let info: CPInformationTemplate, plan: CarPlanScreen, what: CarOptions.Num?
    private weak var ui: CarUI?
    var template: CPTemplate { info }

    init(_ ui: CarUI, _ plan: CarPlanScreen, _ what: CarOptions.Num?) {
        self.ui = ui; self.plan = plan; self.what = what
        info = CPInformationTemplate(title: ui.text.s(what?.title ?? "planBattery"), layout: .leading, items: [], actions: [])
        let unit = what.map(ui.text.unit) ?? "%"
        info.actions = [step("− 5 " + unit, up: false), step("+ 5 " + unit, up: true)]
        refresh()
    }
    func refresh() { if let ui { info.items = [CPInformationItem(title: ui.text.s(what?.title ?? "planBattery"), detail: what.map { plan.text($0) } ?? plan.batteryText),
                                         CPInformationItem(title: ui.text.s("planBack"), detail: nil)] } }
    func tripChanged() { }

    private func step(_ title: String, up: Bool) -> CPTextButton {
        CPTextButton(title: title, textStyle: .normal) { [weak self] _ in
            guard let self else { return }
            if let what { plan.step(what, up: up) } else { plan.change(up: up) }
            refresh()
        }
    }
}

/// „Dane z auta”: co wiemy o baterii i skąd. Samego auta przez CarPlay zapytać się nie da, zostaje „Połącz auto” i wyliczenie z jazdy.
@MainActor
final class CarDataScreen: CarScreen {
    private let info: CPInformationTemplate
    private weak var ui: CarUI?
    private var rows: [CarText.Row] = []
    var template: CPTemplate { info }

    init(_ ui: CarUI) {
        self.ui = ui
        info = CPInformationTemplate(title: ui.text.s("data"), layout: .leading, items: [], actions: [])
        tripChanged()
    }
    func refresh() {
        Task { [weak self] in
            await CarDrive.shared.link.look(key: CarTripStore.carKey, now: CarTrip.nowMs())
            self?.tripChanged()
        }
    }
    func tripChanged() {
        guard let ui else { return }
        let l = CarDrive.shared.link, new = ui.text.dataRows(CarTripStore.running, soc: l.soc, readAt: l.readAt, why: l.why, now: CarTrip.nowMs())
        if new != rows { rows = new; info.items = new.map { CPInformationItem($0) } }
    }
}
