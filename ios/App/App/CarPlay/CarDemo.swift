// EV Planner – CarPlay: zdalne sterowanie ekranem auta przy robieniu zdjęć w symulatorze (ci/symulator-carplay.sh).
// Istnieje tylko w budowie na symulator; w aplikacji na telefon tego kodu nie ma.
// Co sekundę pyta serwer próbny (ci/serwer-probny.py) o następne polecenie i odpowiada, jakie ekrany są na stosie.

#if targetEnvironment(simulator)
import CarPlay

@MainActor
enum CarDemo {
    /// Serwer próbny zamiast prawdziwego: przykładowe ładowarki i trasa, bez logowania.
    nonisolated static let base = "http://localhost:8123"

    static func start(_ ui: CarUI) {
        Task { [weak ui] in
            var stack = ""
            while let ui {
                let r = await CarApi.ask("/pokaz?stos=" + stack)
                if let c = r.json?["co"] as? String { run(c, ui) }
                stack = ui.demoStack
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    /// Polecenia: „w-dol” = na sam spód, „menu” / „trasa” / „postoje” / „karta” = otwórz ekran, „jedz” = ruszaj wariantem
    /// (bez map), „mapy” = podaj trasę Mapom Apple, „wstecz” = strzałka,
    /// „malo” = auto podało za mało baterii na plan, „dane” = Dane z auta, „stuknij Nazwa” = stuknij wiersz listy zaczynający się tą nazwą,
    /// „pierwszy” = pierwszy wiersz listy (cele mają nazwy z konta).
    private static func run(_ c: String, _ ui: CarUI) {
        switch c {
        case "w-dol": ui.home()
        case "wstecz": ui.back()
        case "menu": ui.push(CarMenuScreen(ui))
        case "trasa": ui.openTrip()
        case "postoje": ui.push(CarStopsScreen(ui))
        case "postoje-wariantu": if let v = ui.demoTop as? CarVariantScreen { ui.push(CarStopsScreen(ui, v.v.trip?.trip)) }
        case "karta": ui.push(CarStationScreen(ui, 101, "Orlen Charge Marki", 52.325, 21.105, nil))
        case "jedz": (ui.demoTop as? CarVariantScreen)?.drive(maps: false)
        case "mapy": if let t = CarTripStore.running { ui.drive(t.route) }
        case "malo": CarTripStore.reading(30, at: CarTrip.nowMs())
        case "dane": ui.push(CarDataScreen(ui))
        default:
            let items = (ui.demoTop?.template as? CPListTemplate)?.sections.flatMap(\.items).compactMap { $0 as? CPListItem } ?? []
            let name = c.replacingOccurrences(of: "stuknij ", with: "")
            let i = c == "pierwszy" ? items.first : items.first { $0.text?.hasPrefix(name) == true }
            if let i { i.handler?(i) { } } else { print("zdjęcia: nie ma wiersza \(c)") }
        }
    }
}
#endif
