// Ruban 0.6.1 (capture défilante, Lautobus), repris dans Kanif, sans le contrôle du sélecteur de fenêtre
// de Ruban (PickTarget), que Kanif n'utilise pas. Voir ScrollCapture.swift.
import CoreGraphics
import Foundation
import ImageIO

extension Verification {
    static func quality() throws {
        let p = Paper(768,584,0xF5F5F5)
        for i in 0..<14 {
            if i%2 == 0 { p.rect(0,CGFloat(i*40),768,40,0xFFFFFF) }
            p.label("Fichier \(i)  ·  Aperçu 2026.pdf",36,CGFloat(i*40+27),25,0x222222)
        }
        p.rect(690,0,1,584,0x202020)
        var sample = p.raster
        sample.pixelScale = 2
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ruban-"+UUID().uuidString+".png")
        defer { try? FileManager.default.removeItem(at:url) }
        try sample.save(url)
        let source = CGImageSourceCreateWithURL(url as CFURL,nil)!
        let image = CGImageSourceCreateImageAtIndex(source,0,nil)!
        let props = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as! [CFString:Any]
        let dpi = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 0
        let decoded = Paper(sample.w,sample.h,0xFFFFFF)
        decoded.draw(image,0,0,CGFloat(sample.w),CGFloat(sample.h))
        precondition(abs(dpi-144)<0.05 && image.width == sample.w && image.height == sample.h)
        precondition(sample.data == decoded.raster.data)
        print("OK  Texte Retina et trait de 1 px, PNG 144 ppp, décodage identique")
        let screen = Paper(420,440,0xFFFFFF)
        screen.rect(404,382,12,48,0x7F7F7F)
        let long = Paper(420,1200,0xFFFFFF)
        for y in [210,440,660,896,1142] { long.rect(404,CGFloat(y),12,48,0x7F7F7F) }
        long.rect(390,0,4,1200,0x000000)
        var pixels = long.raster.data
        pixels.withUnsafeMutableBytes { out in
            screen.raster.data.withUnsafeBytes { last in
                ScrollIndicator.reconcile(out,with:last,width:420,height:440,total:1200,part:0..<420,footer:440)
            }
        }
        let expected = Paper(420,1200,0xFFFFFF)
        expected.rect(390,0,4,1200,0x000000)
        expected.rect(404,1142,12,48,0x7F7F7F)
        precondition(pixels == expected.raster.data)
        print("OK  Un seul ascenseur, pixels voisins intacts")
    }
}
