// EV Planner – CarPlay: obrazki rysowane w kodzie (pinezka z ceną na mapie, numer postoju i meta na liście).

import UIKit

enum CarPin {
    /// Kolor EV Plannera (#087A70), ten sam co w Android Auto.
    static let accent = UIColor(red: 0x08 / 255, green: 0x7A / 255, blue: 0x70 / 255, alpha: 1)

    /// Kolor zajętości, jak na mapie: zielony = wolne, żółty = zajęte, czerwony = nie działa, szary = nie wiadomo.
    static func color(_ s: CarStation?) -> UIColor {
        switch s?.state ?? .unknown {
        case .free: return UIColor(red: 0.12, green: 0.56, blue: 0.31, alpha: 1)
        case .busy: return UIColor(red: 0.75, green: 0.48, blue: 0, alpha: 1)
        case .broken: return UIColor(red: 0.78, green: 0.16, blue: 0.16, alpha: 1)
        case .unknown: return UIColor(white: 0.42, alpha: 1)
        }
    }

    /// Tabliczka z ceną; wymiar podaje CarPlay (nie wolno go przekroczyć).
    static func price(_ text: String, _ color: UIColor, _ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            let h = min(size.height, size.width * 0.62)
            let box = CGRect(x: 1, y: (size.height - h) / 2 + 1, width: size.width - 2, height: h - 2)
            let path = UIBezierPath(roundedRect: box, cornerRadius: h * 0.28)
            color.setFill(); path.fill()
            UIColor.white.setStroke(); path.lineWidth = 1.5; path.stroke()
            draw(text, box.insetBy(dx: 3, dy: 1), h * 0.6)
        }
    }

    /// Kółko z numerem postoju albo literą mety.
    static func dot(_ text: String, _ color: UIColor, _ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            let d = min(size.width, size.height)
            let box = CGRect(x: (size.width - d) / 2, y: (size.height - d) / 2, width: d, height: d)
            color.setFill(); UIBezierPath(ovalIn: box).fill()
            draw(text, box.insetBy(dx: d * 0.15, dy: 0), d * 0.52)
        }
    }

    /// Biały napis na środku, zmniejszany, aż się zmieści.
    private static func draw(_ text: String, _ box: CGRect, _ maxFont: CGFloat) {
        var f = maxFont, a: [NSAttributedString.Key: Any], s: CGSize
        repeat {
            a = [.font: UIFont.systemFont(ofSize: f, weight: .bold), .foregroundColor: UIColor.white]
            s = (text as NSString).size(withAttributes: a)
            f -= 0.5
        } while s.width > box.width && f > 5
        (text as NSString).draw(at: CGPoint(x: box.midX - s.width / 2, y: box.midY - s.height / 2), withAttributes: a)
    }
}
