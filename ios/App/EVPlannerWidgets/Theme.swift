// EV Planner – widżety: wspólne kolory i małe elementy wyglądu (nagłówek z piorunem, kropka „wolne”, komunikat).
// Kolory jak w aplikacji: granat #0e1726 + turkus #10a99b.

import SwiftUI

enum Theme {
    static let navy = Color(red: 0.055, green: 0.090, blue: 0.149)      // #0e1726
    static let navy2 = Color(red: 0.090, green: 0.145, blue: 0.231)     // jaśniejszy granat do gradientu
    static let accent = Color(red: 0.063, green: 0.663, blue: 0.608)    // #10a99b
    static let muted = Color(red: 0.62, green: 0.68, blue: 0.75)        // szary opis
    static let busy = Color(red: 0.93, green: 0.45, blue: 0.35)         // zajęte

    /// Tło widżetów: ukośny gradient granatu (rozpoznawalny, nie „biała karta”).
    static var background: some View {
        LinearGradient(colors: [navy2, navy], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Stuknięcie w stację otwiera aplikację na tej stacji (evplanner://stacja/ID; aplikacja zamienia to na stronę /?stacja=ID, patrz SceneDelegate.swift).
    static func stationUrl(_ id: Int) -> URL {
        URL(string: "evplanner://stacja/\(id)")!
    }
}

/// Nagłówek widżetu: piorun w turkusowym kwadracie + tytuł.
struct Header: View {
    let title: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "bolt.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                .frame(width: 16, height: 16).background(RoundedRectangle(cornerRadius: 4).fill(Theme.accent))
            Text(title.uppercased()).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.muted).lineLimit(1)
        }
    }
}

/// Zielona kropka = jest wolny punkt, czerwona = wszystkie zajęte.
struct FreeDot: View {
    let free: Bool
    var body: some View { Circle().fill(free ? Theme.accent : Theme.busy).frame(width: 6, height: 6) }
}

/// Komunikat zamiast danych (brak lokalizacji, brak sieci, brak wybranych stacji).
struct Problem: View {
    let text: String?
    var body: some View {
        Text(text ?? "").font(.caption2).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
    }
}
