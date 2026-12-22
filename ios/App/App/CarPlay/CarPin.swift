// STAN 22.12.2026: szkielet ODŁOŻONY, niekompilowany i niepodpięty do projektu Xcode (co dalej: ev-planner/carplay/STAN-odlozone-2026-12-22.md).
// EV Planner – CarPlay: rysowanie obrazków (pinezka z ceną na mapie, numer postoju na liście).

import UIKit

enum CarPin {
    /// Kolor według zajętości: zielony = coś wolne, szary = wszystko zajęte, niebieski = brak danych o zajętości.
    static func color(free: Int, all: Int) -> UIColor {
        if all == 0 { return .systemBlue }
        return free > 0 ? UIColor(red: 0.12, green: 0.56, blue: 0.31, alpha: 1) : .systemGray
    }

    /// Prostokąt z ceną („2,19”); size podaje CarPlay (nie wolno go przekroczyć).
    static func price(_ text: String, color: UIColor, size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            let h = min(size.height, size.width * 0.62)
            let box = CGRect(x: 1, y: (size.height - h) / 2 + 1, width: size.width - 2, height: h - 2)
            let path = UIBezierPath(roundedRect: box, cornerRadius: h * 0.28)
            color.setFill(); path.fill()
            UIColor.white.setStroke(); path.lineWidth = 1.5; path.stroke()
            draw(text, in: box.insetBy(dx: 2, dy: 1), maxFont: h * 0.6)
        }
    }

    /// Kwadrat z numerem postoju na liście trasy.
    static func number(_ n: Int, size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            let box = CGRect(origin: .zero, size: size)
            UIColor.systemBlue.setFill()
            UIBezierPath(roundedRect: box, cornerRadius: size.width * 0.22).fill()
            draw("\(n)", in: box, maxFont: size.height * 0.55)
        }
    }

    /// Biały tekst na środku, zmniejszany, aż się zmieści.
    private static func draw(_ text: String, in box: CGRect, maxFont: CGFloat) {
        var f = maxFont
        var a: [NSAttributedString.Key: Any] = [:]
        var s = CGSize.zero
        repeat {
            a = [.font: UIFont.systemFont(ofSize: f, weight: .bold), .foregroundColor: UIColor.white]
            s = (text as NSString).size(withAttributes: a)
            f -= 0.5
        } while s.width > box.width && f > 5
        (text as NSString).draw(at: CGPoint(x: box.midX - s.width / 2, y: box.midY - s.height / 2), withAttributes: a)
    }
}
