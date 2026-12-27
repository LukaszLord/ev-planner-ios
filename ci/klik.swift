// EV Planner: stuknięcie w okno Symulatora na Macu GitHuba (ci/symulator-carplay.sh). Użycie: klik X Y (punkty ekranu Maca).
import CoreGraphics
import Foundation

let a = CommandLine.arguments.compactMap(Double.init)
guard a.count == 2 else { print("klik X Y"); exit(1) }
let p = CGPoint(x: a[0], y: a[1])
for t in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
    CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(120_000)
}
