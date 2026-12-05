// EV Planner – zestaw widżetów iPhone'a (rozszerzenie WidgetKit dołączone do aplikacji).
// Dwa widżety: „Najtaniej w okolicy” (NearbyWidget.swift) i „Moje stacje” (MyStationsWidget.swift).

import WidgetKit
import SwiftUI

@main
struct EVPlannerWidgets: WidgetBundle {
    var body: some Widget {
        NearbyWidget()
        MyStationsWidget()
    }
}
