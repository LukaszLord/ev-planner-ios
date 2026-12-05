// EV Planner – widżet „Najtaniej w okolicy”.
// Pomysł EV Plannera (nie cena za kWh, tylko KOSZT CAŁEJ SESJI 10→80 % dla auta):
// - mały: najtańsza sesja w okolicy + o ile taniej niż najbliższa ładowarka,
// - średni / duży: ranking najtańszych sesji z paskiem kosztu i wolnymi punktami,
// - ekran blokady: jedna linijka „⚡ 87 zł · 2,1 km”.
// Odświeżanie: co ok. 20 minut (iOS sam decyduje o dokładnym czasie).

import WidgetKit
import SwiftUI
import CoreLocation

// MARK: - dane jednego „zdjęcia” widżetu

struct NearbyEntry: TimelineEntry {
    let date: Date
    let stations: [StationDto]   // od najtańszej sesji
    let nearest: StationDto?     // najbliższa ładowarka DC (do porównania „taniej o …”)
    let problem: String?         // komunikat zamiast danych (brak lokalizacji / sieci)

    static let sample = NearbyEntry(date: .now, stations: [
        .init(id: 1, name: "Orlen Charge Mława", operator: "ORLEN Charge", city: "Mława", lat: 0, lon: 0, maxPowerKw: 150,
              availablePoints: 2, totalPoints: 2, minPricePerKwhGross: 1.99, myPricePerKwhGross: nil, chargerPricePerKwhGross: 1.99,
              session80: .init(minutes: 26, costGross: 116.8, batteryKwh: 58.6), distanceKm: 2.3),
        .init(id: 2, name: "GreenWay Galeria", operator: "GreenWay", city: "Mława", lat: 0, lon: 0, maxPowerKw: 100,
              availablePoints: 0, totalPoints: 2, minPricePerKwhGross: 2.29, myPricePerKwhGross: nil, chargerPricePerKwhGross: 2.29,
              session80: .init(minutes: 31, costGross: 134.4, batteryKwh: 58.6), distanceKm: 0.8),
        .init(id: 3, name: "Ionity A2", operator: "IONITY", city: nil, lat: 0, lon: 0, maxPowerKw: 350,
              availablePoints: 4, totalPoints: 6, minPricePerKwhGross: 2.59, myPricePerKwhGross: nil, chargerPricePerKwhGross: 2.59,
              session80: .init(minutes: 21, costGross: 152.0, batteryKwh: 58.6), distanceKm: 11.0),
    ], nearest: nil, problem: nil)
}

// MARK: - dostawca danych (pozycja → API → wpis)

struct NearbyProvider: TimelineProvider {
    func placeholder(in context: Context) -> NearbyEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (NearbyEntry) -> Void) {
        // podgląd w galerii widżetów: przykładowe dane, żeby od razu było widać wygląd
        if context.isPreview { completion(.sample); return }
        Task { completion(await load()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NearbyEntry>) -> Void) {
        Task {
            let entry = await load()
            // przy błędzie próbujemy szybciej (5 min), normalnie co 20 min
            let next = Calendar.current.date(byAdding: .minute, value: entry.problem == nil ? 20 : 5, to: .now)!
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }

    /// Pozycja telefonu → najtańsze sesje DC w promieniu 30 km + najbliższa ładowarka.
    private func load() async -> NearbyEntry {
        var loc = await OneShotLocation().get()
        if let l = loc { LastPlace.save(l) } else { loc = LastPlace.load() }
        guard let l = loc else { return NearbyEntry(date: .now, stations: [], nearest: nil, problem: L.noLocation) }
        do {
            let lat = l.coordinate.latitude, lon = l.coordinate.longitude
            async let cheap = EvApi.stations(lat: lat, lon: lon, radiusKm: 30, take: 8)
            async let near = EvApi.stations(lat: lat, lon: lon, radiusKm: 30, take: 1, sort: "distance")
            let list = try await cheap.filter { $0.session80 != nil }
            let nearest = try? await near.first
            return NearbyEntry(date: .now, stations: list, nearest: nearest,
                               problem: list.isEmpty ? L.noStations : nil)
        } catch {
            return NearbyEntry(date: .now, stations: [], nearest: nil, problem: L.noData)
        }
    }
}

// MARK: - wygląd

struct NearbyView: View {
    @Environment(\.widgetFamily) var family
    let entry: NearbyEntry

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryRectangular: rectangular
        case .accessoryCircular: circular
        case .systemSmall: small
        default: list(count: family == .systemLarge ? 6 : 3)
        }
    }

    // --- ekran blokady ---
    private var inline: some View {
        if let s = entry.stations.first, let c = s.session80 {
            Text("⚡ \(Fmt.money0(c.costGross)) · \(Fmt.km(s.distanceKm))")
        } else { Text("⚡ EV Planner") }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let s = entry.stations.first, let c = s.session80 {
                Text("\(L.session) \(Fmt.money0(c.costGross))").font(.headline).widgetAccentable()
                Text(s.name).font(.caption).lineLimit(1)
                Text("\(Fmt.km(s.distanceKm)) · \(s.hasFree ? L.free : L.busy)").font(.caption2)
            } else {
                Text("EV Planner").font(.headline)
                Text(entry.problem ?? "").font(.caption2).lineLimit(2)
            }
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: "bolt.fill").font(.caption2)
                Text(entry.stations.first?.session80.map { "\(Int($0.costGross.rounded()))" } ?? "–")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text("zł").font(.system(size: 9))
            }
        }
    }

    // --- mały widżet: jedna najlepsza sesja ---
    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            Header(title: L.cheapestNearby)
            Spacer(minLength: 0)
            if let s = entry.stations.first, let c = s.session80 {
                Text(Fmt.money0(c.costGross))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white).minimumScaleFactor(0.6).lineLimit(1)
                Text("\(L.session) · \(Fmt.minutes(c.minutes))").font(.caption2).foregroundStyle(Theme.muted)
                Text(s.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                HStack(spacing: 4) {
                    FreeDot(free: s.hasFree)
                    Text(Fmt.km(s.distanceKm)).font(.caption2).foregroundStyle(Theme.muted)
                    if let save = saving(s) {
                        Text("−\(Fmt.money0(save))").font(.caption2.weight(.bold)).foregroundStyle(Theme.accent)
                    }
                }
            } else {
                Problem(text: entry.problem)
            }
        }
        .widgetURL(entry.stations.first.map { Theme.stationUrl($0.id) })
    }

    // --- średni / duży: ranking sesji z paskiem kosztu ---
    private func list(count: Int) -> some View {
        let rows = Array(entry.stations.prefix(count))
        let maxCost = rows.compactMap { $0.session80?.costGross }.max() ?? 1
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Header(title: L.cheapestNearby)
                Spacer()
                Text("\(L.updated) \(Fmt.time(entry.date))").font(.system(size: 9)).foregroundStyle(Theme.muted)
            }
            if rows.isEmpty { Spacer(); Problem(text: entry.problem); Spacer() }
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, s in
                Link(destination: Theme.stationUrl(s.id)) {
                    RankRow(rank: i + 1, s: s, maxCost: maxCost)
                }
            }
            if count > 3, let best = rows.first, let save = saving(best) {
                Spacer(minLength: 0)
                Text("\(best.name): \(L.saveVsNearest) \(Fmt.money0(save))")
                    .font(.caption2).foregroundStyle(Theme.accent).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    /// O ile najtańsza sesja jest tańsza od sesji na najbliższej ładowarce (tylko gdy to różne stacje, min. 3 zł).
    private func saving(_ s: StationDto) -> Double? {
        guard let n = entry.nearest, n.id != s.id, let a = s.session80?.costGross, let b = n.session80?.costGross,
              b - a >= 3 else { return nil }
        return b - a
    }
}

/// Jeden wiersz rankingu: miejsce, nazwa, pasek kosztu (dłuższy = drożej), kwota, wolne punkty.
struct RankRow: View {
    let rank: Int
    let s: StationDto
    let maxCost: Double

    var body: some View {
        HStack(spacing: 8) {
            Text("\(rank)").font(.caption2.weight(.heavy)).foregroundStyle(Theme.navy)
                .frame(width: 18, height: 18).background(Circle().fill(rank == 1 ? Theme.accent : Theme.muted))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(s.name).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(s.session80.map { Fmt.money0($0.costGross) } ?? "–")
                        .font(.caption.weight(.bold)).foregroundStyle(rank == 1 ? Theme.accent : .white)
                }
                GeometryReader { g in
                    let frac = (s.session80?.costGross ?? maxCost) / max(maxCost, 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.10))
                        Capsule().fill(rank == 1 ? Theme.accent : Theme.muted.opacity(0.7))
                            .frame(width: max(8, g.size.width * frac))
                    }
                }.frame(height: 4)
                HStack(spacing: 4) {
                    FreeDot(free: s.hasFree)
                    Text("\(Fmt.km(s.distanceKm)) · \(Int(s.maxPowerKw)) kW · \(Fmt.perKwh(s.priceGross))")
                        .font(.system(size: 9)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        }
    }
}

// MARK: - definicja widżetu

struct NearbyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "EvNearby", provider: NearbyProvider()) { entry in
            NearbyView(entry: entry).containerBackground(for: .widget) { Theme.background }
        }
        .configurationDisplayName(L.cheapestNearby)
        .description(L.t("Najtańsza sesja 10→80% w okolicy dla Twojego auta i o ile taniej niż najbliższa ładowarka.",
                         "The cheapest 10→80% session nearby for your car, and how much you save vs the nearest charger.",
                         "Найдешевша сесія 10→80% поруч для вашого авто і скільки ви заощадите порівняно з найближчою зарядкою."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
    }
}
