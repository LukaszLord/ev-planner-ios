// EV Planner – CarPlay: karta jednej ładowarki. Od razu z tym, co wiemy, potem świeże dane; „Jedź” i „Zapisz” / „Usuń”.

import CarPlay

@MainActor
final class CarStationScreen: CarScreen {
    private let id: Int, minKw: Int, plugs: String, lat: Double, lon: Double
    private let card: CPInformationTemplate
    private weak var ui: CarUI?
    private var s: CarStation?   // nil = jeszcze nie pobrana
    private var saving = false, shownPrice = CarPrice()
    var template: CPTemplate { card }

    /// minKw i plugs = filtr mocy i złączy listy, z której przyszliśmy: cena z tych samych złączy.
    init(_ ui: CarUI, _ id: Int, _ name: String, _ lat: Double, _ lon: Double, _ known: CarStation?, minKw: Int = 0, plugs: String = CarFilters.dc) {
        self.minKw = minKw; self.plugs = plugs; self.ui = ui; self.id = id; self.lat = lat; self.lon = lon; s = known
        card = CPInformationTemplate(title: name, layout: .twoColumn, items: [], actions: [])
        show(loading: true)
    }
    func tripChanged() { if s != nil, CarTripStore.price != shownPrice { show() } } // sposób liczenia cen mógł się zmienić

    func refresh() {
        Task {
            guard let x = await CarApi.byIds([id], minKw: minKw, plugs: plugs)?.first else { show(); return } // bez sieci zostaje to, co było
            let old = s
            s = x
            if let o = old { s?.distanceKm = o.distanceKm } // kilometry znamy z listy albo z trasy
            if saving, let o = old { s?.favorite = o.favorite } // trwa zapis gwiazdki: serwer mógł oddać stan sprzed niego
            show()
        }
    }

    /// Zapisz / Usuń: to samo co gwiazdka w telefonie.
    private func save() {
        guard !saving, let x = s else { return }
        saving = true
        Task {
            let c = await CarApi.favorite(id, !x.favorite)
            saving = false
            if (200..<300).contains(c) { s?.favorite = !x.favorite; show(); return } // widać po napisie na przycisku
            // limit konta: w aucie piszemy tylko, że miejsca już nie ma, bez cen i zakupu
            ui?.message(c == 401 ? "login" : c == 0 || c >= 500 ? "noNet" : "mineFull")
        }
    }

    private func show(loading: Bool = false) {
        guard let ui else { return }
        shownPrice = CarTripStore.price
        card.items = s == nil && loading ? [] : ui.text.stationRows(s, shownPrice).map { CPInformationItem($0) }
        card.actions = [ui.goButton([[lat, lon]])]
        if let x = s {
            card.actions.append(CPTextButton(title: ui.text.s(x.favorite ? "remove" : "save"), textStyle: .normal) { [weak self] _ in self?.save() })
        }
    }
}
