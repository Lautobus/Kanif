// Ruban 0.6.1 (capture défilante, Lautobus), repris tel quel dans Kanif. Voir ScrollCapture.swift.
import Foundation
import CoreGraphics

extension Verification {
    static func sidebar() {
        let w = 1320, h = 620, left = 148, end = 556, top = 72
        let a = 109, b = 1279
        let sidebar = Paper(left,h-top+a,0xDEDEDE)
        let main = Paper(w-left,end-top+b,0xFFFFFF)
        for i in 0..<18 {
            sidebar.label("Tag \(i*641%991)",11,CGFloat(i*35+28),14,0x262626,"Menlo")
        }
        for i in 0..<55 {
            main.label("Fichier \(i)  ·  \(i*9881%3211)",12,CGFloat(i*32+22),15,0x131313,"Menlo")
            main.rect(CGFloat(w-left-90),CGFloat(i*32),CGFloat(18+i*71%68),17,0x654730)
        }
        let length = h-top+a
        sidebar.rect(8,CGFloat(length-20),116,13,0x3513D1)
        sidebar.rect(0,CGFloat(length-1),81,1,0xCCCCCE)
        let side = sidebar.raster, list = main.raster
        func render(_ x:Int,_ y:Int,_ final:Bool = false) -> Raster {
            let extra = final ? b : 0
            let p = Paper(w,h+extra,0x154035)
            let rows = final ? side.h : h-top
            let files = final ? list.h : end-top
            p.draw(Raster(w:left,h:rows,data:side.slice(x,x+rows)).image,0,CGFloat(top),CGFloat(left),CGFloat(rows))
            p.draw(Raster(w:w-left,h:files,data:list.slice(y,y+files)).image,CGFloat(left),CGFloat(top),CGFloat(w-left),CGFloat(files))
            if final {
                p.rect(0,CGFloat(top+rows),CGFloat(left),CGFloat(b-a),0xDEDEDE)
                p.rect(0,CGFloat(top+rows),81,CGFloat(b-a),0xCCCCCE)
            }
            p.rect(CGFloat(left-1),0,1,CGFloat(h+extra),0x7B7B7B)
            p.label("Pied de la liste de fichiers",240,CGFloat(end+extra+30),16,0xFFFFFF)
            return p.raster
        }
        let r = WindowRibbon(), plain = WindowRibbon()
        let split = CGFloat(left)/CGFloat(w)
        r.nativeAreas = [CGRect(x:0,y:0,width:split,height:1),CGRect(x:split,y:0,width:1-split,height:CGFloat(end)/CGFloat(h))]
        for i in 0...40 {
            let f = render(min(a,i*9),min(b,i*34))
            r.take(f)
            plain.take(f)
        }
        let expected = render(0,0,true)
        for run in [r,plain] {
            let image = run.composed()!
            print("Bord et liste",run.slices,run.offsets,run.footers,run.bounds)
            // Le filet de séparation de 1 px peut être rattaché à l'une ou l'autre vue.
            precondition(run.slices.count == 2 && (left-1...left).contains(run.slices[1].lowerBound) && run.offsets == [a,b],"Découpage ou déplacement incorrect")
            if image.data != expected.data {
                let first = image.data.indices.first(where:{image.data[$0] != expected.data[$0]})!
                print("Écart x",first/4%w,"y",first/4/w,run.footers,run.bounds)
            }
            precondition(image.data == expected.data)
        }
        print("OK  Arborescence étroite et liste simultanées, fin latérale complète, pied limité à droite")
    }
}
