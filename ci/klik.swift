// EV Planner: stuknięcie w okno Symulatora na Macu GitHuba (ci/symulator-carplay.sh). Użycie: klik X Y (punkty ekranu Maca).
import CoreGraphics
import Foundation

let a = CommandLine.arguments.compactMap(Double.init)
guard a.count == 2 else { print("klik X Y"); exit(1) }
let p = CGPoint(x: a[0], y: a[1]), src = CGEventSource(stateID: .hidSystemState)
print("zgoda na stukanie: \(CGPreflightPostEventAccess())")
func wyslij(_ t: CGEventType, _ czekaj: UInt32) {
    let e = CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left)
    e?.setIntegerValueField(.mouseEventClickState, value: t == .mouseMoved ? 0 : 1)
    e?.post(tap: .cghidEventTap)
    usleep(czekaj)
}
wyslij(.mouseMoved, 400_000); wyslij(.leftMouseDown, 250_000); wyslij(.leftMouseUp, 200_000) // krótszego dotknięcia Symulator nie zauważa
print("kursor: \(CGEvent(source: nil)?.location ?? .zero)")
