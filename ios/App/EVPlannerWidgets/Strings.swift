// EV Planner – widżety: teksty w trzech językach (PL / EN / UA), wybierane po języku telefonu,
// oraz formatowanie kwot i odległości po polsku (przecinek dziesiętny, „zł”).

import Foundation

enum L {
    /// Język telefonu: "uk" (ukraiński), "pl" (polski), inaczej angielski.
    static let lang: String = {
        let code = Locale.preferredLanguages.first?.lowercased() ?? "pl"
        if code.hasPrefix("uk") { return "uk" }
        if code.hasPrefix("pl") { return "pl" }
        return "en"
    }()

    /// Tekst w języku telefonu: podajemy wersję polską, angielską i ukraińską.
    static func t(_ pl: String, _ en: String, _ uk: String) -> String {
        switch lang { case "pl": return pl; case "uk": return uk; default: return en }
    }

    // --- napisy używane w widżetach ---
    static var cheapestNearby: String { t("Najtaniej w okolicy", "Cheapest nearby", "Найдешевше поруч") }
    static var session: String { t("10→80%", "10→80%", "10→80%") }
    static var free: String { t("wolne", "free", "вільно") }
    static var busy: String { t("zajęte", "busy", "зайнято") }
    static var noLocation: String {
        t("Otwórz EV Planner i zezwól na lokalizację", "Open EV Planner and allow location", "Відкрийте EV Planner і дозвольте геолокацію")
    }
    static var noData: String { t("Brak połączenia – spróbuję za chwilę", "No connection – will retry soon", "Немає з'єднання – спробую пізніше") }
    static var noStations: String { t("Brak ładowarek DC w promieniu 30 km", "No DC chargers within 30 km", "Немає DC-зарядок у радіусі 30 км") }
    static var pickStations: String { t("Przytrzymaj widżet › Edytuj, aby wybrać stacje", "Hold the widget › Edit to pick stations", "Утримуйте віджет › Редагувати, щоб вибрати станції") }
    static var myStations: String { t("Moje stacje", "My stations", "Мої станції") }
    static var saveVsNearest: String { t("taniej niż najbliższa o", "cheaper than the nearest by", "дешевше за найближчу на") }
    static var updated: String { t("akt.", "upd.", "онов.") }
}

enum Fmt {
    /// 87,40 zł → „87 zł” (pełne złote w dużych liczbach, czytelniej na małym widżecie).
    static func money0(_ v: Double) -> String { "\(Int(v.rounded())) zł" }
    /// 2,39 zł/kWh
    static func perKwh(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",") + " zł/kWh"
    }
    /// 0,8 km / 12 km
    static func km(_ v: Double) -> String {
        v < 10 ? String(format: "%.1f km", v).replacingOccurrences(of: ".", with: ",") : "\(Int(v.rounded())) km"
    }
    /// 26 min
    static func minutes(_ m: Int) -> String { "\(m) min" }
    /// godzina ostatniego odświeżenia, np. „14:05”
    static func time(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
    }
}
