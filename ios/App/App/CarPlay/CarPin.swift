// EV Planner – CarPlay: obrazki rysowane w kodzie (pinezka z ceną albo numerem postoju).

import UIKit

enum CarPin {
    /// Kolor zajętości, ten sam co w Android Auto 1.1.1 (PinArt.java); biały napis ma na każdym kontrast co najmniej 4,5:1.
    static func color(_ s: CarStation?) -> UIColor {
        switch s?.state ?? .unknown {
        case .free: return rgb(0x1B7F45)
        case .busy: return rgb(0x9A6500)
        case .broken: return rgb(0xC0392B)
        case .unknown: return rgb(0x5F6368)
        }
    }
    private static func rgb(_ v: Int) -> UIColor {
        UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    /// Ikona wiersza listy w kolorze EV Planner: czytelna na ciemnym tle i na jasnym podświetleniu (bez koloru wychodziła czarna).
    /// Rysowana jako zwykły obrazek: samemu symbolowi CarPlay zabiera kolor (zdjęcie z 28.12). Stałe pole wyrównuje też napisy w wierszach.
    static func icon(_ name: String) -> UIImage? {
        let font = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        guard let i = UIImage(systemName: name, withConfiguration: font)?.withTintColor(rgb(0x1FB5A6), renderingMode: .alwaysOriginal) else { return nil }
        let box = CGSize(width: 40, height: 40), k = min(1, 38 / max(i.size.width, i.size.height))
        let w = i.size.width * k, h = i.size.height * k
        return UIGraphicsImageRenderer(size: box).image { _ in i.draw(in: CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)) }
            .withRenderingMode(.alwaysOriginal)
    }

    /// Plakietka z napisem; wymiar podaje CarPlay (nie wolno go przekroczyć).
    static func pin(_ text: String, _ color: UIColor, _ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            let h = min(size.height, size.width * 0.62)
            let box = CGRect(x: 1, y: (size.height - h) / 2 + 1, width: size.width - 2, height: h - 2)
            let path = UIBezierPath(roundedRect: box, cornerRadius: h * 0.28)
            color.setFill(); path.fill()
            UIColor.white.setStroke(); path.lineWidth = 1.5; path.stroke()
            draw(text, box.insetBy(dx: 3, dy: 1), h * 0.6)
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
