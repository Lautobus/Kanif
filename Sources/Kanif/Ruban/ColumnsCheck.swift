// Ruban 0.6.1 (capture défilante, Lautobus), repris tel quel dans Kanif. Voir ScrollCapture.swift.
import Foundation
import CoreGraphics

extension Verification {
    static func columns() {
        let w = 980, h = 720, head = 144, foot = 654
        let cuts = [0,270,678,w], amounts = [451,1297,803]
        let panels = amounts.enumerated().map { index,amount -> Raster in
            let width = cuts[index+1]-cuts[index], height = amount+foot-head
            let p = Paper(width,height,0xFDF8E0)
            for i in 0...height/50 {
                p.rect(0,CGFloat(i*50),CGFloat(width),50,i%2 == 0 ? 0xD4EEEA : 0xFBF6DB)
                p.label(String(format:"Article %03d · %d",i+1,6659*i%1853),14,CGFloat(i*50+31),16,0x184044,"Menlo")
                p.rect(CGFloat(width-52),CGFloat(i*50+15),CGFloat(9+(i*19)%31),20,0x78572A)
            }
            p.rect(0,CGFloat(height-65),CGFloat(width),65,0x336677)
            p.rect(0,CGFloat(height-1),CGFloat(width),1,0xA72A33)
            p.rect(0,CGFloat(height-1),CGFloat(width/2),1,0x482352)
            return p.raster
        }
        func shot(_ offsets:[Int],final:Bool = false) -> Raster {
            let extra = final ? amounts.max()! : 0
            let p = Paper(w,h+extra,0x133436)
            p.label("En-tête fixe",20,64,22,0xFFFFFF)
            p.label("Pied de page",18,CGFloat(foot+extra+41),18,0xFFFFFF)
            for i in 0..<3 {
                let x = cuts[i], doc = panels[i]
                let first = final ? 0 : offsets[i], count = final ? doc.h : foot-head
                let strip = Raster(w:doc.w,h:count,data:doc.slice(first,first+count))
                p.draw(strip.image,CGFloat(x),CGFloat(head),CGFloat(doc.w),CGFloat(count))
                if final && amountLeft(i)>0 {
                    let row = Raster(w:doc.w,h:1,data:doc.slice(doc.h-1,doc.h))
                    for y in (head+doc.h)..<(foot+extra) {
                        p.draw(row.image,CGFloat(x),CGFloat(y),CGFloat(doc.w),1)
                    }
                }
                if i > 0 { p.rect(CGFloat(x-1),78,2,CGFloat(foot+extra-78),0x384442) }
            }
            p.rect(432,CGFloat(foot+extra-46),186,35,0x832467)
            return p.raster
        }
        func amountLeft(_ i:Int) -> Int { amounts.max()!-amounts[i] }
        let win = WindowRibbon()
        var y = [0,0,0]
        win.take(shot(y))
        for i in [1,0,2] {
            win.focus = Double(cuts[i]+cuts[i+1])/Double(2*w)
            while y[i] < amounts[i] {
                y[i] = min(amounts[i],y[i]+43)
                let step = win.take(shot(y))
                if step != .advance { print("raccord",step,y,win.slices,win.offsets) }
            }
        }
        let actual = win.composed()!
        let ref = shot(y,final:true)
        print("Panneaux",win.slices,win.offsets,win.footers,win.bounds,actual.data == ref.data)
        if actual.data != ref.data {
            for y in 0..<min(actual.h,ref.h) where actual.slice(y,y+1) != ref.slice(y,y+1) {
                print("Premier écart à la ligne",y);break
            }
        }
        precondition(win.offsets == amounts && actual.data == ref.data)
        print("OK  Trois défilements indépendants, encart fixe, prolongement pixel par pixel et pied unique")
    }
}
