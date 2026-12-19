// Ruban 0.6.1 (capture défilante, Lautobus), repris tel quel dans Kanif. Voir ScrollCapture.swift.
import AppKit
import ScreenCaptureKit
import ImageIO

// Disponible uniquement à côté du répertoire d'essai créé par le développeur.
// N'archive jamais une capture ordinaire. Chaque essai est limité au document de test choisi.
final class Measure: @unchecked Sendable {
    static var folder: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("work/Mesures",isDirectory:true)
    }
    static var available: Bool { FileManager.default.fileExists(atPath:folder.path) }
    static func allowed(_ w:SCWindow) -> Bool {
        guard let app = w.owningApplication,
              ["com.apple.finder","com.apple.Safari","com.google.Chrome","com.apple.TextEdit","com.apple.Preview","com.microsoft.VSCode","org.mozilla.firefox","local.ruban.collections"].contains(app.bundleIdentifier) else { return false }
        return w.isOnScreen && w.windowLayer == 0 && (w.title ?? "").contains("Ruban-Essai")
    }
    let dir:URL
    private let writer = DispatchQueue(label:"local.ruban.observations",qos:.utility)
    private let gate = DispatchSemaphore(value:6)
    private var frame = 0
    private var last = -1.0
    private var origin = 0.0
    private var rows = "frame,seconds,step,offset_px,assembled_px,failures,analysis_ms,thumbnail,pane,positions_px,footers_px\n"
    init(_ window:SCWindow,_ zone:CGRect,_ speed:Double,automatic:Bool) throws {
        guard Self.available,Self.allowed(window),let owner = window.owningApplication else { throw CaptureError.noWindow }
        let name = owner.bundleIdentifier + "-" + String(Int(Date().timeIntervalSince1970))
        dir = Self.folder.appendingPathComponent(name,isDirectory:true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        let metadata:[String:Any] = ["app":owner.applicationName,"bundle":owner.bundleIdentifier,"id":Int(window.windowID),
            "speed":speed,"automatic":automatic,"width_pt":zone.width,"height_pt":zone.height,
            "window_width_pt":window.frame.width,"window_height_pt":window.frame.height,"scale":SCContentFilter(desktopIndependentWindow:window).pointPixelScale,
            "left":zone.minX-window.frame.minX,"top":zone.minY-window.frame.minY,"date":ISO8601DateFormatter().string(from:Date())]
        try JSONSerialization.data(withJSONObject:metadata,options:[.prettyPrinted,.sortedKeys]).write(to:dir.appendingPathComponent("run.json"))
    }
    func recordScale(_ factor:NSNumber?,content:NSNumber?,w:Int,h:Int) {
        guard frame == 0 else { return }
        let info:[String:Any] = ["scaleFactor":factor ?? 0,"contentScale":content ?? 0,"width":w,"height":h]
        try? JSONSerialization.data(withJSONObject:info,options:[.prettyPrinted,.sortedKeys]).write(to:dir.appendingPathComponent("source.json"))
    }
    // Called on the camera serial queue only, with the original presentation timestamp.
    func observe(_ f:Raster, _ step:Ribbon.Result, _ r:WindowRibbon, _ timestamp:Double, _ ms:Double) {
        if frame == 0 { origin = timestamp }
        let t = timestamp-origin
        // Les trames de diagnostic permettent de rejouer un essai à résolution native hors ligne.
        if frame < 360 && gate.wait(timeout:.now()) == .success {
            let raw = dir.appendingPathComponent(String(format:"%05d.bgra.lz4",frame))
            writer.async { [gate] in
                defer { gate.signal() }
                autoreleasepool { try? (f.data as NSData).compressed(using:.lz4).write(to:raw) }
            }
        }
        var item = ""
        if t-last >= 0.028 && frame < 2400 && gate.wait(timeout:.now()) == .success {
            let name = String(format:"%05d.jpg",frame)
            item = name
            last = t
            let dst = dir.appendingPathComponent(name)
            writer.async { [gate] in
                defer { gate.signal() }
                autoreleasepool {
                    let scale = min(1.0,960.0/Double(f.w),900.0/Double(f.h))
                    let w = Int(Double(f.w)*scale), h = Int(Double(f.h)*scale)
                    let p = Paper(w,h,0xFFFFFF)
                    p.draw(f.image,0,0,CGFloat(w),CGFloat(h))
                    if let image = p.c.makeImage(),let out = CGImageDestinationCreateWithURL(dst as CFURL,"public.jpeg" as CFString,1,nil) {
                        CGImageDestinationAddImage(out,image,[kCGImageDestinationLossyCompressionQuality:0.91] as CFDictionary)
                        CGImageDestinationFinalize(out)
                    }
                }
            }
        }
        rows += "\(frame),\(t),\(step),\(r.maximum-r.backtrack),\(r.height),\(r.failures),\(ms),\(item),\(r.active),\(r.offsets.map(String.init).joined(separator:"|")),\(r.footers.map(String.init).joined(separator:"|"))\n"
        frame += 1
    }
    func save(_ img:Raster?,reason:String) async -> String {
        await withCheckedContinuation { result in
            writer.async {
                do {
                    try self.rows.write(to:self.dir.appendingPathComponent("frames.csv"),atomically:true,encoding:.utf8)
                    try reason.write(to:self.dir.appendingPathComponent("end.txt"),atomically:true,encoding:.utf8)
                    guard let img else { result.resume(returning:"Aucune image");return }
                    try img.save(self.dir.appendingPathComponent("capture.png"))
                    result.resume(returning:"Mesure enregistrée · \(self.frame) images reçues")
                } catch { result.resume(returning:error.localizedDescription) }
            }
        }
    }

}
