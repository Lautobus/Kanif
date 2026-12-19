#if SCROLL_LAB
import AppKit
import AVFoundation
import ScreenCaptureKit
import WebKit

/// Prototype only (built with `-Xswiftc -DSCROLL_LAB`, never in a release): runs one Scrolling Capture on a
/// test window named in a job file, without the selector, and writes the tall picture, a film of the window
/// and the measures. `open -n --env KANIF_SCROLL_LAB=job.json Kanif.app`, so that the app is the one macOS
/// asks the permissions of.
/// The job: {"out": folder, "owner": app name, "title": part of the window's title, "click": [x, y] as
/// shares of the window, "way": "toApp" | "atPointer", "record": true}.
@MainActor
enum ScrollLab {
    struct Job: Decodable {
        let out: String
        let owner: String?
        let title: String?
        let click: [Double]?
        let probe: String?
        let speed: Double?
        let allowWheel: Bool?
        let close: Bool?
        /// Everything, to play the capture again offline: every picture (compressed), when it was taken, what
        /// Kanif scrolled at each moment, each decision.
        let recordAll: Bool?
        /// The test window stops drawing for half a second at this time (seconds from the start): a busy page.
        let stallAt: Double?
        let way: String?
        let record: Bool?
    }

    static func run(_ path: String) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task {
            await perform(path)
            NSApp.terminate(nil)
        }
        app.run()
    }

    /// A capture of a window of Kanif's own, off screen (nothing shows, the pointer isn't needed): a web
    /// page (WebKit, as in Safari) scrolled through its scroll bar.
    private static func own(page: String, job: Job) async {
        let window = NSWindow(contentRect: NSRect(x: -7000, y: -7000, width: 1100, height: 900), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        // A long text, as in Notes or TextEdit: numbered lines, titles, coloured blocks.
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 0, width: 1100, height: 900)
        let text = scroll.documentView as! NSTextView
        text.textContainerInset = NSSize(width: 40, height: 20)
        let words = "alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo lima mike november oscar papa quebec romeo sierra tango".split(separator: " ")
        let doc = NSMutableAttributedString()
        let body: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.black]
        var n = 0
        for section in 1...14 {
            doc.append(NSAttributedString(string: "Section \(section)\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 24), .foregroundColor: NSColor.black]))
            for i in 0..<23 {
                n += 1
                var line = "L" + String(format: "%04d", n) + " · "
                for k in 0..<6 { line += words[(n * 7 + k * 3) % words.count] + " " }
                var attributes = body
                if section % 3 == 1, i >= 14, i < 17 { attributes[.backgroundColor] = NSColor(calibratedHue: CGFloat(section) / 14, saturation: 0.25, brightness: 1, alpha: 1) }
                doc.append(NSAttributedString(string: line + "\n", attributes: attributes))
            }
        }
        doc.append(NSAttributedString(string: "Fin (\(n) lignes)\n", attributes: body))
        text.textStorage?.setAttributedString(doc)
        text.backgroundColor = .white
        window.contentView = scroll
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(2.5))
        // The page's scroll area, found in Kanif's own Accessibility tree.
        func find(_ e: AXUIElement, depth: Int) -> AXUIElement? {
            if ScrollBar.string(e, kAXRoleAttribute) == kAXScrollAreaRole, ScrollBar(area: e) != nil { return e }
            guard depth < 12 else { return nil }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &children)
            for child in (children as? [AXUIElement]) ?? [] { if let found = find(child, depth: depth + 1) { return found } }
            return nil
        }
        let app = AXUIElementCreateApplication(getpid())
        var roles: [String] = []
        func dump(_ e: AXUIElement, depth: Int) {
            roles.append(String(repeating: " ", count: depth) + (ScrollBar.string(e, kAXRoleAttribute) ?? "?"))
            guard depth < 10, roles.count < 80 else { return }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &children)
            for child in (children as? [AXUIElement]) ?? [] { dump(child, depth: depth + 1) }
        }
        dump(app, depth: 0)
        let area = find(app, depth: 0)
        let bar = area.flatMap { ScrollBar(area: $0) }
        // Never the wheel here: it would need the pointer.
        guard let bar, bar.position != nil else {
            write("no scroll bar found: nothing done\n" + roles.joined(separator: "\n"), job.out, "report.json")
            window.orderOut(nil)
            return
        }
        if let stall = job.stallAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + stall + 0.5) { usleep(500_000) }
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let bounds = CGRect(x: window.frame.minX, y: top - window.frame.maxY, width: window.frame.width, height: window.frame.height)
        await capture(job: job, id: CGWindowID(window.windowNumber), pid: getpid(), bounds: bounds, zone: nil,
                      click: NSPoint(x: window.frame.midX, y: window.frame.midY), bar: bar,
                      note: "bar \(bar != nil) position \(bar.position.map { "\(Int($0.y))/\(Int($0.range))" } ?? "-")")
        window.orderOut(nil)
    }

    private static func write(_ text: String, _ out: String, _ name: String) {
        try? text.write(toFile: (out as NSString).appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    private static func perform(_ path: String) async {
        guard let data = FileManager.default.contents(atPath: path), let job = try? JSONDecoder().decode(Job.self, from: data) else { return }
        try? FileManager.default.createDirectory(atPath: job.out, withIntermediateDirectories: true)
        if let page = job.probe {
            await own(page: page, job: job)
            return
        }
        guard let owner = job.owner, let title = job.title else { return }
        if job.close == true {
            // Closes the test window (by its close button, through Accessibility): only one whose title
            // has the test page's name.
            var closed = 0
            for app in NSWorkspace.shared.runningApplications where app.localizedName == owner {
                let ax = AXUIElementCreateApplication(app.processIdentifier)
                var windows: CFTypeRef?
                AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &windows)
                for w in (windows as? [AXUIElement]) ?? [] where (ScrollBar.string(w, kAXTitleAttribute) ?? "").contains(title) {
                    var button: CFTypeRef?
                    if AXUIElementCopyAttributeValue(w, kAXCloseButtonAttribute as CFString, &button) == .success, let button {
                        AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString)
                        closed += 1
                    }
                }
            }
            write("closed \(closed)", job.out, "report.json")
            return
        }
        guard let clickShare = job.click else { return }
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        guard let info = list.first(where: { ($0[kCGWindowOwnerName as String] as? String) == owner
                                            && (($0[kCGWindowName as String] as? String) ?? "").contains(title)
                                            && ($0[kCGWindowLayer as String] as? Int) == 0 }),
              let id = info[kCGWindowNumber as String] as? CGWindowID,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
              bounds.width >= 300, bounds.height >= 300 else {
            let seen = list.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.map {
                "\(($0[kCGWindowOwnerName as String] as? String) ?? "?"): \(($0[kCGWindowName as String] as? String) ?? "-")" }
            write("window not found · screen access \(CGPreflightScreenCaptureAccess()) · AX \(AXIsProcessTrusted())\n" + seen.joined(separator: "\n"),
                  job.out, "report.json")
            return
        }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let click = NSPoint(x: bounds.minX + bounds.width * clickShare[0], y: top - (bounds.minY + bounds.height * clickShare[1]))
        let zone = ScrollZones.zone(at: click, pid: pid).map { $0.intersection(NSRect(x: bounds.minX, y: top - bounds.maxY,
                                                                                         width: bounds.width, height: bounds.height)) }
        await capture(job: job, id: id, pid: pid, bounds: bounds, zone: zone, click: click, bar: nil, note: "")
    }

    private static func capture(job: Job, id: CGWindowID, pid: pid_t, bounds: CGRect, zone: NSRect?, click: NSPoint,
                                bar: ScrollBar?, note: String) async {
        let session = ScrollCapture.shared
        session.labBar = bar
        session.labAllowWheel = job.allowWheel == true
        if let speed = job.speed { ScrollCapture.screensPerSecond = CGFloat(speed) }
        let logPath = (job.out as NSString).appendingPathComponent("log.txt")
        FileManager.default.createFile(atPath: logPath, contents: nil)
        let log = FileHandle(forWritingAtPath: logPath)
        let t = Date()
        session.labLog = { line in log?.write((String(format: "%.3f ", Date().timeIntervalSince(t)) + line + "\n").data(using: .utf8)!) }
        var writer: AVAssetWriter?, input: AVAssetWriterInput?
        var started = false
        if job.record == true {
            let url = URL(fileURLWithPath: (job.out as NSString).appendingPathComponent("film.mov"))
            try? FileManager.default.removeItem(at: url)
            writer = try? AVAssetWriter(outputURL: url, fileType: .mov)
        }
        let lock = NSLock()
        let w = writer
        let recorder = job.recordAll == true ? Recorder(folder: (job.out as NSString).appendingPathComponent("recording")) : nil
        if let recorder {
            ScrollPoster.keepsAll = true
            session.labStart = { first, crop, scale, engine in
                recorder.start(first: first, crop: crop, scale: scale)
                engine.onJoined = { takenAt, step in recorder.joined(takenAt, step) }
            }
            session.labSteer = { decision, state in recorder.steered(decision, state) }
        }
        session.labSamples = { sample in
            recorder?.picture(sample)
            guard let w, let buffer = sample.imageBuffer else { return }
            lock.lock()
            defer { lock.unlock() }
            if input == nil {
                let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: CVPixelBufferGetWidth(buffer),
                    AVVideoHeightKey: CVPixelBufferGetHeight(buffer),
                ])
                i.expectsMediaDataInRealTime = true
                w.add(i)
                input = i
            }
            if !started {
                w.startWriting()
                w.startSession(atSourceTime: sample.presentationTimeStamp)
                started = true
            }
            if input!.isReadyForMoreMediaData { input!.append(sample) }
        }
        let t0 = Date()
        let result: (CGImage?, ScrollCapture.Report) = await withCheckedContinuation { continuation in
            session.labDelivered = { image, report in continuation.resume(returning: (image, report)) }
            Task {
                await session.start(windowID: id, pid: pid, window: bounds, zone: zone, click: click, model: nil)
            }
        }
        let seconds = Date().timeIntervalSince(t0)
        if let w, started {
            input?.markAsFinished()
            await w.finishWriting()
        }
        if let image = result.0, let dest = CGImageDestinationCreateWithURL(
            URL(fileURLWithPath: (job.out as NSString).appendingPathComponent("capture.png")) as CFURL, "public.png" as CFString, 1, nil) {
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
        let s = result.1.engine
        let report = """
        {"seconds": \(String(format: "%.2f", seconds)), "scrolled": \(String(format: "%.2f", result.1.scrolled)), "width": \(result.0?.width ?? 0), "height": \(result.0?.height ?? 0), \
        "pictures": \(s?.pictures ?? 0), "joined": \(s?.joined ?? 0), "lost": \(s?.lost ?? 0), \
        "way": "\(result.1.way?.rawValue ?? "-")", "sent": \(Int(result.1.sent)), \
        "zone": "\(zone.map { "\(Int($0.width))x\(Int($0.height))" } ?? "window")", "window": "\(Int(bounds.width))x\(Int(bounds.height))", "note": "\(note)", "back": \(session.labBack.map(String.init) ?? "null")}
        """
        write(report, job.out, "report.json")
        recorder?.finish(result.1)
    }
}

/// Lab: writes down a capture, to play it again offline (see the replay tool in the lab folder).
final class Recorder: @unchecked Sendable {
    let folder: String
    private let lock = NSLock()
    private let work = DispatchQueue(label: "tools.kanif.lab.record", attributes: .concurrent)
    private let room = DispatchSemaphore(value: 8)
    private var index = 0, dropped = 0
    private var pictures: [[String: Any]] = []
    private var joins: [[String: Any]] = []
    private var steers: [[String: Any]] = []
    private var meta: [String: Any] = [:]
    private let group = DispatchGroup()

    init(folder: String) {
        self.folder = folder
        try? FileManager.default.removeItem(atPath: folder)
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    func start(first: ScrollFrame, crop: CGRect, scale: CGFloat) {
        FileManager.default.createFile(atPath: folder + "/first.raw", contents: Data(first.pixels))
        lock.withLock {
            meta["first"] = ["width": first.width, "height": first.height]
            meta["crop"] = [crop.minX, crop.minY, crop.width, crop.height]
            meta["scale"] = scale
            meta["startedAt"] = mach_absolute_time()
        }
    }

    /// Every picture of the film: copied at once (the stream needs its buffers back), compressed aside.
    func picture(_ sample: CMSampleBuffer) {
        guard let buffer = sample.imageBuffer else { return }
        let takenAt = CMClockConvertHostTimeToSystemUnits(sample.presentationTimeStamp)
        let arrivedAt = mach_absolute_time()
        guard room.wait(timeout: .now()) == .success else {
            lock.withLock { dropped += 1 }
            return
        }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), stride = CVPixelBufferGetBytesPerRow(buffer)
        let data = Data(bytes: CVPixelBufferGetBaseAddress(buffer)!, count: stride * h)
        CVPixelBufferUnlockBaseAddress(buffer, .readOnly)
        let i = lock.withLock { () -> Int in
            index += 1
            pictures.append(["i": index, "takenAt": takenAt, "arrivedAt": arrivedAt])
            meta["buffer"] = ["width": w, "height": h, "stride": stride]
            return index
        }
        group.enter()
        work.async {
            defer { self.room.signal(); self.group.leave() }
            if let packed = try? (data as NSData).compressed(using: .lz4) {
                packed.write(toFile: self.folder + String(format: "/%05d.lz4", i), atomically: false)
            }
        }
    }

    func joined(_ takenAt: UInt64, _ step: ScrollStitcher.Step) {
        lock.withLock { joins.append(["takenAt": takenAt, "step": "\(step)"]) }
    }

    func steered(_ decision: ScrollSteering.Decision, _ state: ScrollEngine.State) {
        lock.withLock {
            steers.append(["at": mach_absolute_time(), "decision": "\(decision)", "travelled": state.travelled,
                           "lostRun": state.lostRun, "heldBack": state.heldBack, "likeness": state.likeness, "pace": state.pace,
                           "scrollingRows": state.scrollingRows ?? -1])
        }
    }

    func finish(_ report: ScrollCapture.Report) {
        group.wait()
        lock.withLock {
            meta["pictures"] = pictures
            meta["dropped"] = dropped
            meta["joined"] = joins
            meta["steer"] = steers
            meta["poster"] = report.poster.map { [$0.at, $0.path, $0.forward, $0.speed] as [Any] }
            meta["part"] = report.part
            meta["wanted"] = report.wanted
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            meta["timebase"] = [timebase.numer, timebase.denom]
        }
        if let data = try? JSONSerialization.data(withJSONObject: meta, options: []) {
            FileManager.default.createFile(atPath: folder + "/meta.json", contents: data)
        }
    }
}
#endif
