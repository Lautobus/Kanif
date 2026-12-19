// Ruban 0.6.1 (capture défilante, Lautobus), repris tel quel dans Kanif ; Specimen y devient RubanSpecimen (Kanif a le sien).
import Foundation
import CoreVideo
import CoreGraphics

enum Verification {
    static func check() throws {
        try quality()
        columns()
        sidebar()
        func run(_ title: String, _ path: [Int], _ h: Int = 620, bars: Bool = false) {
            let r = Ribbon()
            var high = 0
            for y in path {
                var f = RubanSpecimen.viewport(y,h)
                let n = 4*f.w
                if bars {
                    f.data.replaceSubrange(0..<56*n,with:RubanSpecimen.doc.slice(0,56))
                    f.data.replaceSubrange((h-39)*n..<h*n,with:RubanSpecimen.doc.slice(3061,3100))
                }
                r.take(f)
                high = max(high,y)
                precondition(high == r.maximum,"\(title) / \(y) / \(r.maximum)")
            }
            var expected = RubanSpecimen.doc.slice(0,high+h)
            if bars { expected.replaceSubrange((high+h-39)*3040..<(high+h)*3040,with:RubanSpecimen.doc.slice(3061,3100)) }
            precondition(r.composed()?.data == expected)
            print("OK  \(title) • \(path.count) images • \(r.width) × \(r.height) px • identique octet par octet")
        }
        run("Défilement continu", (0...300).map { $0 * 2480 / 300 })
        run("Geste lent",Array(0...40))
        run("En-tête et pied fixes",Array(stride(from:0,through:2480,by:31)),bars:true)
        run("Arrêt et retour arrière",[0,10,50,50,130,80,40,90,120,130,142,145,145])
        run("Images sautées",[0,7,130,285,315,500,700,888,1060])
        run("Zone basse",[0,13,22,44,55,61,97,128,139],240)
        let r = Ribbon()
        r.take(RubanSpecimen.viewport(0))
        precondition(r.take(RubanSpecimen.viewport(1640)) == .uncertain && r.maximum == 0)
        precondition(r.take(RubanSpecimen.viewport(22)) == .advance && r.maximum == 22)
        precondition(r.take(RubanSpecimen.viewport(22,400)) == .resized)
        print("OK  Rupture de continuité refusée, reprise et redimensionnement détecté")
        let uniform = Raster(w:160,h:240,data:Data(repeating:255,count:160*240*4))
        let blank = Ribbon()
        blank.take(uniform)
        precondition(blank.take(uniform) == .steady && blank.height == 240)
        print("OK  Aplat uniforme sans ajout fictif")
        // Entrée au format du flux macOS, avec décalage d'origine et pas de ligne non imposé.
        var optional:CVPixelBuffer?
        precondition(CVPixelBufferCreate(nil,803,700,kCVPixelFormatType_32BGRA,nil,&optional) == kCVReturnSuccess)
        let buffer = optional!
        let viaCamera = Ribbon()
        for y in stride(from:0,through:2480,by:62) {
            let frame = RubanSpecimen.viewport(y)
            CVPixelBufferLockBaseAddress(buffer,[])
            let base = CVPixelBufferGetBaseAddress(buffer)!, pitch = CVPixelBufferGetBytesPerRow(buffer)
            frame.data.withUnsafeBytes { src in
                for j in 0..<620 { memcpy(base+(j+31)*pitch+17*4,src.baseAddress!+j*3040,3040) }
            }
            CVPixelBufferUnlockBaseAddress(buffer,[])
            let crop = CGRect(x:17,y:31,width:760,height:620)
            viaCamera.take(Camera.copy(buffer,crop:crop)!)
        }
        precondition(viaCamera.composed()?.data == RubanSpecimen.doc.data)
        print("OK  Recadrage de 41 images CVPixelBuffer BGRA puis assemblage exact")
        for dark in [true,false] {
            let p = Paper(920,2400,dark ? 0x142031 : 0xFFFFFF)
            for i in 0..<74 {
                let text = dark ? "    let offset_\(i) = reader.next(index: \(i*137))" : "Document \(i+1)     •     Rapport du projet \(i*41+8)"
                p.label(String(format:"%03d",i+1),22,CGFloat(i*32+24),16,0x759584,"Menlo")
                p.label(text,95,CGFloat(i*32+24),18,dark ? 0xBFE1FB : 0x212B37,dark ? "Menlo" : "HelveticaNeue")
            }
            let doc = p.raster
            let m = Ribbon()
            for offset in stride(from:0,through:1800,by:12) {
                m.take(Raster(w:doc.w,h:600,data:doc.slice(offset,offset+600)))
            }
            precondition(m.composed()?.data == doc.data,"Échec du texte \(dark) à \(m.maximum)")
            print(dark ? "OK  Éditeur sombre simulé, numéros de ligne" : "OK  Liste claire simulée, rangées répétitives")
        }
    }

    // Vidéo reproductible. Les deux vues sont produites avec les entrées et les sorties réelles du moteur.
    static func film(_ output: URL) throws {
        let r = Ribbon()
        let navy = 0x112A2C, mint = 0x7EE5C2, white = 0xFCFCF7
        for i in 0...405 {
            let t = min(1.0,max(0,Double(i-27)/315))
            let y = Int((2480*t).rounded())
            let f = RubanSpecimen.viewport(y)
            r.take(f)
            precondition(r.maximum == y)
            let result = r.composed()!
            let p = Paper(1280,840,navy)
            let done = t >= 1
            p.label("Ruban",48,68,38,white,"HelveticaNeue-Bold")
            p.label("DÉMO LOCALE    /    DOCUMENT TEST",221,63,16,mint,"Menlo-Bold")
            p.rect(982,30,248,50,mint,25)
            p.label(done ? "Capture terminée" : "Défilement continu",1008,62,21,navy,"HelveticaNeue-Bold")
            p.label("Zone visible",48,134,22,white)
            p.label("760 × 620 px",637,133,18,0xB4C9C4,"Menlo")
            p.label("Image assemblée",874,134,22,white)
            p.draw(f.image,48,154,760,620)
            p.rect(874,154,356,620,0x1C393B,8)
            let scale = min(320.0/760,588.0/Double(r.height))
            let w = 760*scale, h = Double(r.height)*scale
            let x = 1052-w/2
            p.draw(result.image,x,170,w,h)
            p.c.setStrokeColor(p.color(mint)); p.c.setLineWidth(4)
            p.c.stroke(CGRect(x:x-2,y:168+h-620*scale,width:w+4,height:620*scale+4))
            p.rect(48,804,760,5,0x416260,2)
            p.rect(48,804,max(4,760*t),5,mint,2)
            p.label("760 × \(r.height) px",874,815,20,mint,"Menlo-Bold")
            if done { p.label("0 écart",1141,815,19,white) }
            try FileHandle.standardOutput.write(contentsOf:p.raster.data)
        }
        precondition(r.composed()?.data == RubanSpecimen.doc.data)
        try r.composed()!.save(output)
    }
}
