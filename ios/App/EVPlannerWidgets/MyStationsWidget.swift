// EV Planner – widżet „Moje stacje”: do 4 wybranych stacji z aktualnym kosztem sesji 10→80 %,
// ceną za kWh i wolnymi punktami. Stacje wybiera się w edycji widżetu (przytrzymaj › Edytuj widżet):
// lista podpowiada stacje w pobliżu, a wpisanie nazwy/miasta szuka w całej bazie.
// (Na iPhonie widżet nie widzi logowania z aplikacji, więc nie czyta ulubionych z konta – wybór jest w widżecie.)

import WidgetKit
import SwiftUI
import AppIntents
import CoreLocation

// MARK: - stacja do wyboru w edycji widżetu

struct StationEntity: AppEntity, Hashable {
    let id: Int
    let name: String
    let subtitle: String
    let lat: Double
    let lon: Double

    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Stacja") }
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(subtitle)")
    }
    static var defaultQuery = StationQuery()

    init(id: Int, name: String, subtitle: String, lat: Double, lon: Double) {
        self.id = id; self.name = name; self.subtitle = subtitle; self.lat = lat; self.lon = lon
    }
    init(_ s: StationDto) {
        self.init(id: s.id, name: s.name, subtitle: [s.operator, s.city].compactMap { $0 }.joined(separator: " · "),
                  lat: s.lat, lon: s.lon)
    }
}

/// Pamięć wybranych/oglądanych stacji (id → nazwa i pozycja). iOS przy każdym odświeżeniu pyta o stacje po id,
/// a serwer nie ma wyszukiwania po samym id – więc pamiętamy, co już widzieliśmy.
enum StationCache {
    private static let key = "evp_station_cache"
    static func put(_ list: [StationEntity]) {
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Any]] ?? [:]
        for e in list { all[String(e.id)] = ["n": e.name, "s": e.subtitle, "lat": e.lat, "lon": e.lon] }
        UserDefaults.standard.set(all, forKey: key)
    }
    static func get(_ id: Int) -> StationEntity? {
        guard let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Any]],
              let d = all[String(id)], let n = d["n"] as? String,
              let lat = d["lat"] as? Double, let lon = d["lon"] as? Double else { return nil }
        return StationEntity(id: id, name: n, subtitle: d["s"] as? String ?? "", lat: lat, lon: lon)
    }
}

/// Skąd edycja widżetu bierze listę stacji: podpowiedzi = najbliższe, wpisany tekst = szukanie po nazwie/mieście.
struct StationQuery: EntityStringQuery {
    func entities(for identifiers: [Int]) async throws -> [StationEntity] {
        identifiers.compactMap { StationCache.get($0) }
    }

    func suggestedEntities() async throws -> [StationEntity] {
        let loc = await OneShotLocation().get() ?? LastPlace.load()
        guard let l = loc else { return [] }
        let list = try await EvApi.stations(lat: l.coordinate.latitude, lon: l.coordinate.longitude,
                                            radiusKm: 25, take: 30, dcOnly: false, sort: "distance")
        let out = list.map(StationEntity.init)
        StationCache.put(out)
        return out
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        let text = string.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return try await suggestedEntities() }
        let list = try await EvApi.search(text: text, near: await OneShotLocation().get() ?? LastPlace.load())
        let out = list.map(StationEntity.init)
        StationCache.put(out)
        return out
    }
}

/// Ustawienia widżetu: lista stacji (do 4).
struct MyStationsIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Moje stacje"
    static var description = IntentDescription("Wybierz stacje, których ceny chcesz mieć na ekranie.")

    @Parameter(title: "Stacje", size: [.systemSmall: 1, .systemMedium: 2, .systemLarge: 4, .accessoryRectangular: 1])
    var stations: [StationEntity]?

    init() {}
}

// MARK: - dane i odświeżanie

struct MyStationsEntry: TimelineEntry {
    let date: Date
    let rows: [StationDto]
    let problem: String?
}

struct MyStationsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MyStationsEntry {
        MyStationsEntry(date: .now, rows: Array(NearbyEntry.sample.stations.prefix(2)), problem: nil)
    }

    func snapshot(for configuration: MyStationsIntent, in context: Context) async -> MyStationsEntry {
        if context.isPreview { return placeholder(in: context) }
        return await load(configuration)
    }

    func timeline(for configuration: MyStationsIntent, in context: Context) async -> Timeline<MyStationsEntry> {
        let e = await load(configuration)
        let next = Calendar.current.date(byAdding: .minute, value: e.problem == nil ? 20 : 5, to: .now)!
        return Timeline(entries: [e], policy: .after(next))
    }

    /// Aktualne dane każdej wybranej stacji (równolegle).
    private func load(_ c: MyStationsIntent) async -> MyStationsEntry {
        let chosen = c.stations ?? []
        if chosen.isEmpty { return MyStationsEntry(date: .now, rows: [], problem: L.pickStations) }
        let rows: [StationDto] = await withTaskGroup(of: (Int, StationDto?).self) { g in
            for (i, s) in chosen.enumerated() {
                g.addTask { (i, try? await EvApi.station(id: s.id, lat: s.lat, lon: s.lon)) }
            }
            var out: [(Int, StationDto)] = []
            for await (i, r) in g { if let r { out.append((i, r)) } }
            return out.sorted { $0.0 < $1.0 }.map { $0.1 } // kolejność taka, jak wybrana w edycji
        }
        return MyStationsEntry(date: .now, rows: rows, problem: rows.isEmpty ? L.noData : nil)
    }
}

// MARK: - wygląd

struct MyStationsView: View {
    @Environment(\.widgetFamily) var family
    let entry: MyStationsEntry

    var body: some View {
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                if let s = entry.rows.first {
                    Text(s.session80.map { "\(L.session) \(Fmt.money0($0.costGross))" } ?? Fmt.perKwh(s.priceGross))
                        .font(.headline).widgetAccentable()
                    Text(s.name).font(.caption).lineLimit(1)
                    Text(s.hasFree ? "\(L.free) \(s.availablePoints)/\(s.totalPoints)" : L.busy).font(.caption2)
                } else { Text(entry.problem ?? "").font(.caption2) }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Header(title: L.myStations)
                if entry.rows.isEmpty { Spacer(); Problem(text: entry.problem); Spacer() }
                ForEach(entry.rows, id: \.id) { s in
                    Link(destination: Theme.stationUrl(s.id)) { StationTile(s: s, compact: family == .systemSmall) }
                }
                Spacer(minLength: 0)
            }
            .widgetURL(entry.rows.first.map { Theme.stationUrl($0.id) })
        }
    }
}

/// Kafelek stacji: nazwa, koszt sesji (duży), cena za kWh, wolne punkty jako „klocki”.
struct StationTile: View {
    let s: StationDto
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(s.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(compact ? 2 : 1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(s.session80.map { Fmt.money0($0.costGross) } ?? "–")
                    .font(.system(size: compact ? 28 : 20, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
                Text(L.session).font(.system(size: 9)).foregroundStyle(Theme.muted)
                if !compact { Spacer(); Text(Fmt.perKwh(s.priceGross)).font(.caption2).foregroundStyle(Theme.muted) }
            }
            if compact { Text(Fmt.perKwh(s.priceGross)).font(.caption2).foregroundStyle(Theme.muted) }
            Points(free: s.availablePoints, total: s.totalPoints)
        }
    }
}

/// Punkty ładowania jako małe klocki: turkusowy = wolny, szary = zajęty (maks. 8 klocków).
struct Points: View {
    let free: Int
    let total: Int
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<min(max(total, 0), 8), id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(i < free ? Theme.accent : Color.white.opacity(0.18))
                    .frame(width: 10, height: 5)
            }
            Text(total > 0 ? "\(free)/\(total) \(L.free)" : "").font(.system(size: 9)).foregroundStyle(Theme.muted)
        }
    }
}

// MARK: - definicja widżetu

struct MyStationsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "EvMyStations", intent: MyStationsIntent.self, provider: MyStationsProvider()) { entry in
            MyStationsView(entry: entry).containerBackground(for: .widget) { Theme.background }
        }
        .configurationDisplayName(L.myStations)
        .description(L.t("Twoje stacje: koszt sesji 10→80%, cena za kWh i wolne punkty.",
                         "Your stations: 10→80% session cost, price per kWh and free points.",
                         "Ваші станції: вартість сесії 10→80%, ціна за кВт·год і вільні точки."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}
