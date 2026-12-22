import SpriteKit
import UIKit

/// Small pictures the prototype paints in code (art.js / board.js). They are drawn once into textures here, so the
/// board never creates an SKShapeNode during play and every piece batches with the other sprites.
final class BooArt {
    static let shared = BooArt()

    private var cache: [String: SKTexture] = [:]
    private var images: [String: SKTexture] = [:]

    /// Catalog picture, loaded once.
    func image(_ name: String) -> SKTexture {
        if let found = images[name] { return found }
        let made = SKTexture(imageNamed: name)
        images[name] = made
        return made
    }

    /// The middle band of fx_glow: the soft column that glows behind a ghost inside its jar (board.js draw()).
    lazy var glowBand: SKTexture = {
        return SKTexture(rect: CGRect(x: 0.2, y: 0, width: 0.6, height: 1), in: self.image("fx_glow"))
    }()

    private func render(_ key: String, size: CGSize, draw: (CGContext) -> Void) -> SKTexture {
        if let found = cache[key] { return found }
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 3
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            draw(context.cgContext)
        }
        let texture = SKTexture(image: picture)
        cache[key] = texture
        return texture
    }

    private static func rgba(_ rgb: UInt32, _ alpha: CGFloat) -> CGColor {
        return UIColor(rgb: rgb).withAlphaComponent(alpha).cgColor
    }

    // MARK: Counter row (track() in board.js)

    /// 64 pt circle, radius 29, dark fill and lilac ring.
    var counterDisc: SKTexture {
        return render("counterDisc", size: CGSize(width: 64, height: 64)) { c in
            let rect = CGRect(x: 3, y: 3, width: 58, height: 58)
            c.setFillColor(BooArt.rgba(0x140934, 0.72))
            c.fillEllipse(in: rect)
            c.setStrokeColor(BooArt.rgba(0xBEAAFF, 0.38))
            c.setLineWidth(3.2)
            c.strokeEllipse(in: rect)
        }
    }

    /// White version, tinted with the family color: fill at 30%, full ring.
    var counterDiscLit: SKTexture {
        return render("counterDiscLit", size: CGSize(width: 64, height: 64)) { c in
            let rect = CGRect(x: 3, y: 3, width: 58, height: 58)
            c.setFillColor(UIColor(white: 1, alpha: 0.30).cgColor)
            c.fillEllipse(in: rect)
            c.setStrokeColor(UIColor.white.cgColor)
            c.setLineWidth(3.2)
            c.strokeEllipse(in: rect)
        }
    }

    /// The rounded bar behind the counter circles.
    func counterPill(width: CGFloat, height: CGFloat) -> SKTexture {
        let w = max(10, width.rounded())
        let h = max(10, height.rounded())
        return render("pill-\(w)-\(h)", size: CGSize(width: w + 2, height: h + 2)) { c in
            let rect = CGRect(x: 1, y: 1, width: w, height: h)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: h / 2).cgPath
            c.addPath(path)
            c.setFillColor(BooArt.rgba(0x120832, 0.62))
            c.fillPath()
            c.addPath(path)
            c.setStrokeColor(BooArt.rgba(0x9476F0, 0.45))
            c.setLineWidth(1.5)
            c.strokePath()
        }
    }

    // MARK: Ghost marks

    /// badge() in board.js: the two arrows of a shy ghost. 48 pt canvas, circle radius 20.
    var shyBadge: SKTexture {
        return render("shy", size: CGSize(width: 48, height: 48)) { c in
            let r: CGFloat = 20
            let x: CGFloat = 24
            let y: CGFloat = 24
            c.setFillColor(UIColor(rgb: 0xFFF6E6).cgColor)
            c.setStrokeColor(UIColor(rgb: 0x5A2FB0).cgColor)
            c.setLineWidth(r * 0.18)
            c.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            c.drawPath(using: .fillStroke)
            c.setStrokeColor(UIColor(rgb: 0xE0357F).cgColor)
            c.setLineWidth(r * 0.26)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            for s in [CGFloat(-1), CGFloat(1)] {
                let q = x + s * r * 0.32
                c.move(to: CGPoint(x: q, y: y + s * r * 0.48))
                c.addLine(to: CGPoint(x: q, y: y - s * r * 0.48))
                c.move(to: CGPoint(x: q - r * 0.24, y: y - s * r * 0.2))
                c.addLine(to: CGPoint(x: q, y: y - s * r * 0.5))
                c.addLine(to: CGPoint(x: q + r * 0.24, y: y - s * r * 0.2))
                c.strokePath()
            }
        }
    }

    /// drawSym() in art.js: the white helper shape of a family. 96 pt canvas, r = 24 (the sprite is 4 r wide).
    func symbol(_ family: GhostFamily) -> SKTexture {
        return render("sym-\(family.id)", size: CGSize(width: 96, height: 96)) { c in
            let r: CGFloat = 24
            c.translateBy(x: 48, y: 48)
            let path = BooArt.symbolPath(family, r: r)
            c.setLineJoin(.round)
            c.setLineWidth(r * 0.34)
            c.setStrokeColor(UIColor(red: 25 / 255, green: 12 / 255, blue: 55 / 255, alpha: 0.85).cgColor)
            c.addPath(path)
            c.strokePath()
            c.setFillColor(UIColor.white.cgColor)
            c.addPath(path)
            c.fillPath(using: .evenOdd)
        }
    }

    private static func symbolPath(_ family: GhostFamily, r: CGFloat) -> CGPath {
        let p = CGMutablePath()
        func poly(_ points: [(CGFloat, CGFloat)]) {
            for (i, q) in points.enumerated() {
                let point = CGPoint(x: q.0 * r, y: q.1 * r)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
        }
        switch family {
        case .ember: poly([(0, -1), (0.95, 0.8), (-0.95, 0.8)])
        case .nox: poly([(0, -1.1), (0.8, 0), (0, 1.1), (-0.8, 0)])
        case .cocoa: poly([(-0.8, -0.8), (0.8, -0.8), (0.8, 0.8), (-0.8, 0.8)])
        case .merlo:
            for i in 0..<10 {
                let a = -CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / 5
                let q: CGFloat = i % 2 == 1 ? 0.48 : 1.1
                let point = CGPoint(x: cos(a) * q * r, y: sin(a) * q * r)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
        case .dot:
            p.addEllipse(in: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
            p.addEllipse(in: CGRect(x: -r * 0.42, y: -r * 0.42, width: r * 0.84, height: r * 0.84))
        case .nap:
            p.addArc(center: .zero, radius: r, startAngle: 0.9, endAngle: 5.4, clockwise: false)
            p.addQuadCurve(to: CGPoint(x: r * cos(0.9), y: r * sin(0.9)), control: CGPoint(x: -r * 0.3, y: 0))
            p.closeSubpath()
        case .rosie:
            p.move(to: CGPoint(x: 0, y: r))
            p.addCurve(to: CGPoint(x: 0, y: -0.45 * r), control1: CGPoint(x: -1.7 * r, y: -0.2 * r),
                       control2: CGPoint(x: -0.8 * r, y: -1.4 * r))
            p.addCurve(to: CGPoint(x: 0, y: r), control1: CGPoint(x: 0.8 * r, y: -1.4 * r),
                       control2: CGPoint(x: 1.7 * r, y: -0.2 * r))
            p.closeSubpath()
        case .patch:
            let q: CGFloat = 0.36
            poly([(-q, -1), (q, -1), (q, -q), (1, -q), (1, q), (q, q), (q, 1), (-q, 1), (-q, q), (-1, q), (-1, -q), (-q, -q)])
        case .rex: poly([(-1, 0.75), (-1, -0.6), (-0.45, 0.05), (0, -0.95), (0.45, 0.05), (1, -0.6), (1, 0.75)])
        case .pip:
            p.move(to: CGPoint(x: -r, y: r * 0.8))
            p.addQuadCurve(to: CGPoint(x: r, y: -r), control: CGPoint(x: -1.1 * r, y: -r))
            p.addQuadCurve(to: CGPoint(x: -r, y: 0.8 * r), control: CGPoint(x: 1.1 * r, y: r))
            p.closeSubpath()
        case .fizz:
            p.addEllipse(in: CGRect(x: -0.85 * r, y: 0.2 * r, width: r, height: 0.8 * r))
            poly([(0.05, 0.6), (0.05, -1), (0.9, -0.6), (0.9, -0.1), (0.35, -0.4), (0.35, 0.6)])
        case .moss:
            for i in 0..<5 {
                let a = CGFloat(i) * 1.257 - 1.57
                let center = CGPoint(x: cos(a) * r * 0.62, y: sin(a) * r * 0.62)
                p.addEllipse(in: CGRect(x: center.x - r * 0.45, y: center.y - r * 0.45, width: r * 0.9, height: r * 0.9))
            }
        }
        return p
    }

    // MARK: Jar parts

    /// plaque(): the round sign on crystal and candle jars, without its ghost. Disc radius 40 in a 100 pt canvas.
    var plaque: SKTexture {
        return render("plaque", size: CGSize(width: 100, height: 100)) { c in
            let r: CGFloat = 40
            let center = CGPoint(x: 50, y: 50)
            c.setFillColor(BooArt.rgba(0x0A041E, 0.4))
            c.fillEllipse(in: CGRect(x: center.x - r * 1.05, y: center.y + r * 0.12 - r * 1.05, width: r * 2.1, height: r * 2.1))
            let disc = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            c.saveGState()
            c.addEllipse(in: disc)
            c.clip()
            let colors = [UIColor(rgb: 0xFFF3DA).cgColor, UIColor(rgb: 0xE9C79A).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: center.y - r), end: CGPoint(x: 0, y: center.y + r), options: [])
            }
            c.restoreGState()
            c.setStrokeColor(UIColor(rgb: 0x8A4F3A).cgColor)
            c.setLineWidth(r * 0.14)
            c.strokeEllipse(in: disc)
        }
    }

    /// One chain of lock() for W = 60: 1.5 W long. The sprite is 96 x 12 pt (W x 1.6 by W x 0.2).
    var chain: SKTexture {
        return render("chain", size: CGSize(width: 96, height: 12)) { c in
            let w: CGFloat = 60
            let length = w * 1.5
            c.translateBy(x: 48, y: 6)
            let colors = [UIColor(rgb: 0xDFE5FF).cgColor, UIColor(rgb: 0x8B93C8).cgColor, UIColor(rgb: 0x4A4F86).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.5, 1])
            for i in -4...4 {
                let odd = i % 2 != 0
                let h = w * (odd ? 0.07 : 0.12)
                let rect = CGRect(x: CGFloat(i) * length / 9 - length / 15, y: -h / 2, width: length / 7.5, height: h)
                c.saveGState()
                c.addPath(UIBezierPath(roundedRect: rect, cornerRadius: min(w * 0.06, h / 2)).cgPath)
                c.clip()
                if let gradient = gradient {
                    c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -w * 0.07), end: CGPoint(x: 0, y: w * 0.07), options: [])
                }
                c.restoreGState()
            }
        }
    }

    /// Round white dot for the dotted hint arc.
    var dot: SKTexture {
        return render("dot", size: CGSize(width: 16, height: 16)) { c in
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in: CGRect(x: 2, y: 2, width: 12, height: 12))
        }
    }

    /// The bright thin core of a light ribbon: a white bar with soft long edges. Stretched along each segment.
    var ribbonCore: SKTexture {
        return render("core", size: CGSize(width: 8, height: 16)) { c in
            let colors = [UIColor(white: 1, alpha: 0).cgColor, UIColor.white.cgColor,
                          UIColor.white.cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.3, 0.7, 1]) {
                c.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 16), options: [])
            }
        }
    }
}

extension UIColor {
    /// mixc() in art.js.
    func mixed(with other: UIColor, _ t: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}
