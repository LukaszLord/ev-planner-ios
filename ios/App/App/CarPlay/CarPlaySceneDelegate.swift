// EV Planner – ekran auta (Apple CarPlay, kategoria „EV charging”), gotowe szablony Apple. Układ jak w Android Auto 1.1.1:
//   W pobliżu (na spodzie) – mapa Apple z cenami na pinezkach i lista; u góry Menu, Filtry, a w czasie jazdy Trasa (CarNearbyScreen),
//   Menu    – Trasa, Wyznacz trasę, Najtańsze, Moje stacje, Szukaj miejsca, Filtry (CarMenuScreens),
//   Filtry  – promień, moc, tylko wolne, kolejność (CarMenuScreens),
//   Trasa   – następny postój, bateria, ładowanie, wolne miejsca, meta; „Postoje” otwiera ich mapę (CarTripScreens),
//   Wyznacz trasę – cel, bateria na start i na mecie, trzy warianty, karta wariantu z „Jedź” (CarPlanScreens), „Więcej opcji” (CarOptionScreens),
//   Dane z auta – co wiemy o baterii i skąd (CarOptionScreens),
//   Karta   – cena, koszt 10 → 80 %, wolne miejsca, dojazd; „Jedź” i „Zapisz” (CarStationScreen).
// Czego Apple nie pozwala w tej kategorii: własna mapa z linią trasy (tylko aplikacje nawigacyjne), meta na mapie
// (tylko ładowarki) i więcej niż 12 pinezek naraz.
// Jazdę trasą z auta liczy w tle i mówi o niej CarDrive. Samo auto przez CarPlay nie poda nam baterii.
// iOS pokaże aplikację w aucie dopiero, gdy Apple przyzna uprawnienie com.apple.developer.carplay-charging
// (App/EVPlannerCarPlay.entitlements).

import CarPlay
import MapKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var ui: CarUI?
    private var timer: Timer?, account: Timer?
    /// Czy telefon jest połączony z CarPlay (dla planera w telefonie: „Wyślij do auta”).
    private(set) static var connected = false { didSet { NotificationCenter.default.post(name: CarTripStore.linkChanged, object: nil) } }

    func templateApplicationScene(_ s: CPTemplateApplicationScene, didConnect c: CPInterfaceController) {
        ui = CarUI(c, s)
        ui?.start()
        #if targetEnvironment(simulator)
        if let ui { CarDemo.start(ui) }
        #endif
        NotificationCenter.default.addObserver(self, selector: #selector(tripChanged), name: CarTripStore.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(tripSent), name: CarTripStore.sent, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(phoneSaved), name: CarTripStore.saved, object: nil)
        CarDrive.shared.check() // trasa z auta mogła trwać, zanim iOS zamknął aplikację
        CarPlaySceneDelegate.connected = true
        timer = Timer.scheduledTimer(timeInterval: 60, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        account = Timer.scheduledTimer(timeInterval: CarUI.accountEvery, target: self, selector: #selector(askAccount), userInfo: nil, repeats: true)
    }

    func templateApplicationScene(_ s: CPTemplateApplicationScene, didDisconnectInterfaceController c: CPInterfaceController) {
        timer?.invalidate(); timer = nil; account?.invalidate(); account = nil
        NotificationCenter.default.removeObserver(self)
        ui?.place.stop()
        ui = nil
        CarPlaySceneDelegate.connected = false
    }

    // GPS i zapytania tylko wtedy, gdy EV Planner jest na ekranie auta
    func sceneDidBecomeActive(_ scene: UIScene) { ui?.visible(true) }
    func sceneDidEnterBackground(_ scene: UIScene) { ui?.visible(false) }

    @objc private func tripChanged() { ui?.tripChanged() }
    @objc private func tripSent() { ui?.openTrip() }
    @objc private func tick() { ui?.tick() }
    @objc private func askAccount() { if let ui { Task { await ui.account() } } }
    @objc private func phoneSaved() { ui?.phoneSaved() }
}

/// Jeden ekran w aucie: szablon Apple i kod, który go wypełnia.
@MainActor
protocol CarScreen: AnyObject {
    var template: CPTemplate { get }
    /// Ekran się pokazał, wrócił na wierzch albo minęła minuta.
    func refresh()
    /// Strona podała nowe dane jazdy albo ustawienia.
    func tripChanged()
    /// W aplikacji zmieniono coś, od czego zależą ceny z serwera (abonament, auto): zapytać o stacje jeszcze raz.
    func pricesChanged()
}
extension CarScreen { func pricesChanged() { refresh() } }

/// To, co wszystkie ekrany jednego połączenia z autem mają wspólne: przechodzenie, język, pozycja, „Jedź”.
@MainActor
final class CarUI: NSObject, CPInterfaceControllerDelegate {
    /// Głębokość dozwolona przez Apple w kategorii EV charging (razem ze spodem); głębiej = wyjątek i zamknięcie aplikacji.
    static let maxDepth = 5

    private let controller: CPInterfaceController
    private weak var scene: CPTemplateApplicationScene?
    let place = CarPlace()
    private(set) var text = CarText(CarTripStore.lang)
    /// Świeża zajętość postojów (numer stacji → stacja), wspólna dla Trasy, Postojów i kart.
    var live: [Int: CarStation] = [:]
    private var screens: [CarScreen] = [] // pilnuje, żeby kod ekranu żył tak długo jak jego szablon
    private var pushing = false, onScreen = true, accountAsked = Date.distantPast

    init(_ c: CPInterfaceController, _ s: CPTemplateApplicationScene) {
        controller = c; scene = s
        super.init()
        c.delegate = self
        place.moved = { [weak self] in
            (self?.screens.first as? CarNearbyScreen)?.moved()
            (self?.top as? CarNearbyScreen)?.moved()
        }
    }

    func start() {
        place.start()
        build()
        // język z ciasteczka strony, czyli ten, który aplikacja ma teraz w telefonie; wygrywa z zapamiętanym
        Task { if let l = await CarApi.lang(), l != CarTripStore.lang { CarTripStore.lang = l; tripChanged() } }
    }

    /// Ekrany od spodu: przy podłączeniu auta i po zmianie języka. W czasie jazdy od razu widać Trasę.
    private func build() {
        let root = CarNearbyScreen(self, .near)
        screens = [root]
        controller.setRootTemplate(root.template, animated: false) { [weak self] _, _ in
            Task { @MainActor in
                root.refresh()
                if let self, CarTripStore.running != nil { self.push(CarTripScreen(self)) }
            }
        }
    }

    // MARK: - przechodzenie między ekranami

    private var top: CarScreen? { controller.topTemplate.flatMap { t in screens.first { $0.template === t } } }
    #if targetEnvironment(simulator)
    var demoTop: CarScreen? { top }
    var demoStack: String { controller.templates.map { t in screens.first { $0.template === t }.map { String(describing: type(of: $0)) } ?? "?" }.joined(separator: "-") }
    #endif
    func isTop(_ s: CarScreen) -> Bool { controller.topTemplate === s.template }

    func push(_ s: CarScreen, then: (() -> Void)? = nil) {
        guard !pushing, controller.templates.count < CarUI.maxDepth else { return } // podwójne stuknięcie albo za głęboko
        pushing = true
        // ekrany, z których kierowca już wrócił, nie są potrzebne
        screens.removeAll { x in !controller.templates.contains { $0 === x.template } }
        screens.append(s)
        controller.pushTemplate(s.template, animated: true) { [weak self] _, _ in Task { @MainActor in self?.pushing = false; then?() } }
    }
    func back(then: (() -> Void)? = nil) { controller.popTemplate(animated: true) { _, _ in Task { @MainActor in then?() } } }
    func home(then: (() -> Void)? = nil) {
        controller.popToRootTemplate(animated: true) { _, _ in Task { @MainActor in then?() } }
    }
    /// Trasa zawsze leży prosto na „W pobliżu”, żeby starczyło głębokości na Postoje i kartę.
    func openTrip(then: (() -> Void)? = nil) {
        guard CarTripStore.running != nil else { return }
        if controller.templates.count <= 1 { push(CarTripScreen(self), then: then); return }
        home { [weak self] in if let self { self.push(CarTripScreen(self), then: then) } }
    }

    nonisolated func templateDidAppear(_ t: CPTemplate, animated: Bool) {
        Task { @MainActor in self.screens.first { $0.template === t }?.refresh() }
    }

    // MARK: - zdarzenia

    func visible(_ on: Bool) {
        onScreen = on
        if on { place.start(); CarDrive.shared.check(); tick() } else { place.stop() }
    }

    /// Co minutę: wiek danych, zajętość, kilometry; jazda mogła też wygasnąć (12 h ciszy).
    func tick() {
        guard onScreen else { return }
        Task { await account() }
        tripChanged()
        top?.refresh()
    }

    func tripChanged() {
        let new = CarText(CarTripStore.lang)
        if new.lang != text.lang { text = new; build(); return }
        for s in screens { s.tripChanged() }
    }

    // MARK: - zmiany z aplikacji (ZASADA z 29.12: co ustawione na stałe w Koncie i widać w aucie, ma być w aucie takie samo, samo z siebie)

    /// Co ile widoczny ekran auta pyta konto o zmiany (jedno małe pytanie); zmiana z tego telefonu przychodzi od razu, zob. phoneSaved.
    static let accountEvery = 15.0
    private var seen = CarAccount(), saving: Task<Void, Never>?
    /// Rośnie, gdy w aplikacji zmieniono coś, przez co policzona trasa jest nieaktualna.
    private(set) var planNo = 0
    /// Ile razy aplikacja w tym telefonie zapisała coś na koncie; „Moje stacje” poznają po tym, że mogła dojść gwiazdka.
    private(set) var saves = 0
    /// Ekran auta sam zapisał ustawienia planera na koncie.
    func planSaved() { seen.saved() }

    /// Ceny, filtry, język, auto i ustawienia planera prosto z konta.
    func account(now: Bool = false) async {
        guard onScreen, now || -accountAsked.timeIntervalSinceNow > CarUI.accountEvery - 1 else { return }
        accountAsked = Date()
        guard let r = await CarApi.account() else { return }
        let was = CarTripStore.price
        var news = r.price.map(CarTripStore.savePrice) ?? false
        if CarTripStore.accountFilters(r.me) { news = true }
        if CarTripStore.accountLang(r.me) { news = true }
        let c = seen.read(r.me)
        if c.plan || CarTripStore.price != was { planNo += 1; news = true }
        if news { tripChanged() }
        if c.prices { for s in screens { s.pricesChanged() } }
    }

    /// Aplikacja w tym telefonie zapisała coś na koncie. Kilka zapisów naraz (np. suwak) = jedno pytanie.
    func phoneSaved() {
        saving?.cancel()
        saving = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self else { return }
            await account(now: true)
            saves += 1
            tripChanged()
        }
    }

    /// Pytanie o świeżą zajętość wszystkich postojów przed autem.
    func refreshStops(_ t: CarTrip?, _ done: @escaping () -> Void) {
        guard let ids = t?.ahead.map(\.id), !ids.isEmpty else { return }
        Task {
            guard let l = await CarApi.byIds(ids) else { return } // bez sieci zostają poprzednie dane
            live = Dictionary(l.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            done()
        }
    }

    // MARK: - wspólne klocki

    func message(_ key: String, then: (() -> Void)? = nil) { say(text.s(key), then: then) }
    func say(_ sentence: String, then: (() -> Void)? = nil) {
        guard controller.presentedTemplate == nil else { return }
        let ok = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.controller.dismissTemplate(animated: true) { _, _ in Task { @MainActor in then?() } }
        }
        controller.presentTemplate(CPAlertTemplate(titleVariants: [sentence], actions: [ok]), animated: true, completion: nil)
    }

    /// „Jedź”: jeden punkt albo cała trasa (postoje i meta).
    func goButton(_ points: [[Double]]) -> CPTextButton {
        CPTextButton(title: text.s("drive"), textStyle: .confirm) { [weak self] _ in self?.drive(points) }
    }
    /// Mapy Apple na ekranie auta (scene.open – tak każe Apple; UIApplication.open otworzyłoby je na telefonie).
    func drive(_ points: [[Double]]) {
        var whole = false
        if #available(iOS 18.4, *) { whole = true }
        guard let u = CarTrip.mapsUrl(points, whole: whole).flatMap(URL.init) else { return }
        scene?.open(u, options: nil) { [weak self] ok in Task { @MainActor in if !ok { self?.message("noNav") } } }
    }

    /// Punkt na mapie Apple: pinezka z napisem, dwie linijki, „Jedź” i „Szczegóły”.
    func point(_ name: String, _ lat: Double, _ lon: Double, _ lines: (String, String), label: String, sub: String? = nil, color: UIColor, details: @escaping () -> Void) -> CPPointOfInterest {
        var size = CGSize(width: 40, height: 40), big = size // iOS 15 nie podaje wymiaru
        if #available(iOS 16.0, *) { size = CPPointOfInterest.pinImageSize; big = CPPointOfInterest.selectedPinImageSize }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: .init(latitude: lat, longitude: lon)))
        item.name = name
        let p = CPPointOfInterest(location: item, title: name, subtitle: lines.0, summary: lines.1,
                                  detailTitle: name, detailSubtitle: lines.0, detailSummary: lines.1, pinImage: CarPin.pin(label, sub, color, size))
        if #available(iOS 16.0, *) { p.selectedPinImage = CarPin.pin(label, sub, color, big) }
        p.primaryButton = goButton([[lat, lon]])
        p.secondaryButton = CPTextButton(title: text.s("details"), textStyle: .normal) { _ in details() }
        return p
    }
}

extension CPInformationItem {
    /// Twarda spacja przed kropką: przy zawijaniu kropka zostaje na końcu linijki, a nie na początku następnej.
    convenience init(_ r: CarText.Row) { self.init(title: r.title, detail: r.detail.replacingOccurrences(of: " · ", with: "\u{A0}· ")) }
}
