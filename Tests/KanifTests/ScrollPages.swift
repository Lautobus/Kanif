import CoreGraphics
import CoreText
import Foundation

@testable import Kanif

// Scrolling Capture's test pages, as Ruban draws them for its own checks.

/// Pages drawn the same on every Mac, without a screen (Ruban's, from Ruban 0.6.1, unchanged).
final class Paper {
    let c: CGContext
    let w: Int, h: Int
    init(_ width: Int, _ height: Int, _ fill: Int) {
        w = width
        h = height
        c = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h))
        c.scaleBy(x: 1, y: -1)
        rect(0, 0, CGFloat(w), CGFloat(h), fill)
    }
    func color(_ rgb: Int) -> CGColor {
        CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ rgb: Int, _ r: CGFloat = 0) {
        c.setFillColor(color(rgb))
        c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerWidth: r, cornerHeight: r, transform: nil))
        c.fillPath()
    }
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ rgb: Int, _ font: String = "HelveticaNeue-Medium") {
        let attr = NSAttributedString(
            string: text,
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(rgb),
            ])
        c.saveGState()
        c.textMatrix = .identity
        c.translateBy(x: x, y: y)
        c.scaleBy(x: 1, y: -1)
        c.textPosition = .zero
        CTLineDraw(CTLineCreateWithAttributedString(attr), c)
        c.restoreGState()
    }
    func draw(_ img: CGImage, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        c.saveGState()
        c.translateBy(x: x, y: y + height)
        c.scaleBy(x: 1, y: -1)
        c.interpolationQuality = .high
        c.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        c.restoreGState()
    }
    var raster: Raster { Raster(w: w, h: h, data: Data(bytes: c.data!, count: w * h * 4)) }
}

enum RubanSpecimen {
    static let viewHeight = 620
    static let doc: Raster = {
        let p = Paper(760, 3100, 0xF9F7F1)
        let ink = 0x182827
        p.label("CARNET  01     /     BRUXELLES", 36, 46, 16, ink, "Menlo-Bold")
        p.label("Douze promenades", 32, 127, 70, ink, "Georgia")
        p.label("Un atlas graphique de la ville à pied", 36, 171, 24, 0x526962)
        let places = [
            ("Les Marolles", "Pavés et façades", "Place du Jeu de Balle"),
            ("Les Étangs", "Au fil de l’eau", "Ixelles"),
            ("Le Botanique", "Sous les verrières", "Saint-Josse"),
            ("Le Canal", "Ponts et reflets", "Quai des Péniches"),
            ("Le Sablon", "Passages et galeries", "Petit Sablon"),
            ("Flagey", "Autour de la place", "Maison de la Radio"),
            ("Le Cinquantenaire", "Sous les arcades", "Quartier européen"),
            ("Le Châtelain", "Petites rues et ateliers", "Rue du Page"),
            ("Le parc Duden", "Dans la hêtraie", "Forest"),
            ("Saint-Gilles", "Détails Art nouveau", "Parvis de Saint-Gilles"),
            ("Le bois de la Cambre", "Au bord du lac", "Avenue Louise"),
            ("La Grand-Place", "La ville à la tombée du jour", "Hôtel de Ville"),
        ]
        let colors = [0x204F44, 0x2A5297, 0xB44C2B, 0x644785, 0x8B3E5F, 0x146B76]
        for (i, item) in places.enumerated() {
            let y = CGFloat(208 + i * 232)
            let tone = colors[i % colors.count]
            p.rect(36, y, 688, 1, 0xC8CDC6)
            p.rect(36, y + 22, 250, 188, tone, 10)
            let g = p.c
            g.saveGState()
            g.addPath(
                CGPath(roundedRect: CGRect(x: 36, y: y + 22, width: 250, height: 188), cornerWidth: 10, cornerHeight: 10, transform: nil))
            g.clip()
            g.setStrokeColor(p.color(0xF6EAC4))
            g.setLineWidth(1.7)
            for k in 0..<26 {
                let t = CGFloat(k)
                let a = CGFloat(i)
                g.move(to: CGPoint(x: 24, y: y + 6 + t * 8))
                g.addCurve(
                    to: CGPoint(x: 301, y: y + t * 10 + 12 * cos(a + t / 6)),
                    control1: CGPoint(x: 88 + 30 * cos(a), y: y - 75 + 9 * t + 68 * cos(a + t / 7)),
                    control2: CGPoint(x: 182 + 54 * sin(a + t / 9), y: y + 155 + 7 * t + 42 * sin(a)))
                g.strokePath()
            }
            g.setFillColor(p.color(0xFBD265))
            g.fillEllipse(in: CGRect(x: CGFloat(65 + (i * 43) % 157), y: y + CGFloat(46 + (i * 17) % 90), width: 38, height: 38))
            g.restoreGState()
            p.label(String(format: "N° %02d    /    À PIED", i + 1), 317, y + 50, 16, tone, "Menlo-Bold")
            p.label(item.0, 315, y + 107, i == 6 ? 35 : 40, ink, "Georgia")
            p.label(item.1, 317, y + 148, 22, ink)
            p.label(item.2, 317, y + 187, 18, 0x556660)
        }
        p.rect(36, 2992, 688, 1, 0xC8CDC6)
        p.label("FIN DU CARNET      12 / 12", 36, 3054, 17, ink, "Menlo-Bold")
        return p.raster
    }()
    static func viewport(_ offset: Int, _ height: Int = viewHeight) -> Raster {
        Raster(w: doc.w, h: height, data: doc.slice(offset, offset + height))
    }
}
