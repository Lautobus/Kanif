// From Ruban 0.6.1 (Lautobus's scrolling capture app). Kanif's changes: `zone` (the part of the window filmed),
// `Glide.sent`; without Ruban's measuring mode and drawing helper. See ScrollCapture.swift.
import AppKit
import ApplicationServices
import CoreMedia
import ScreenCaptureKit

struct Reading {
    let width: Int, height: Int, lost: Int, delta: Int, back: Int
    let centers: [Double], offsets: [Int], active: Int
    let atLimit: Bool
    let preview: CGImage?
}

/// Films the window and joins each picture as it comes, on one queue of its own, without waiting for the wheel's loop.
final class Camera: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.ruban.images", qos: .userInitiated)
    private let ribbon = WindowRibbon()
    func setAreas(_ frames: [CGRect]) { queue.async { self.ribbon.nativeAreas = frames } }
    func focus(_ ratio: Double) { queue.async { self.ribbon.focus = ratio } }
    private var stream: SCStream?
    private(set) var pixelScale: CGFloat = 1
    private var crop = CGRect.zero
    private var previousPreview = 0.0
    var read: ((Reading) -> Void)?
    var problem: ((String) -> Void)?

    /// `zone`: the part of the window filmed, in points from its top-left corner (Kanif: the scroll area that
    /// lit up when the window was chosen); nil, the whole window, as Ruban does.
    @MainActor func start(_ window: SCWindow, zone: CGRect? = nil) async throws {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let s = max(1, CGFloat(filter.pointPixelScale))
        pixelScale = s
        let cfg = SCStreamConfiguration()
        cfg.width = Int((filter.contentRect.width * s).rounded())
        cfg.height = Int((filter.contentRect.height * s).rounded())
        cfg.ignoreShadowsSingleWindow = true
        cfg.showsCursor = false
        cfg.captureResolution = .best
        cfg.preservesAspectRatio = true
        cfg.scalesToFit = false
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        cfg.queueDepth = 4
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.colorSpaceName = CGColorSpace.sRGB
        crop = CGRect(x: 0, y: 0, width: cfg.width, height: cfg.height)
        if let zone {
            let part = CGRect(
                x: (zone.minX * s).rounded(), y: (zone.minY * s).rounded(), width: (zone.width * s).rounded(),
                height: (zone.height * s).rounded())
            crop = part.intersection(crop)
        }
        guard crop.width >= 80, crop.height >= 80, crop.width * crop.height <= 18_000_000 else { throw CaptureError.size }
        let source = SCStream(filter: filter, configuration: cfg, delegate: self)
        try source.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        stream = source
        try await source.startCapture()
    }
    @MainActor func stop() async -> Raster? {
        if let source = stream {
            try? await source.stopCapture()
            try? source.removeStreamOutput(self, type: .screen)
        }
        stream = nil
        return await withCheckedContinuation { result in
            queue.async { result.resume(returning: self.ribbon.composed()) }
        }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async { self.problem?(error.localizedDescription) }
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
            let meta = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let code = meta.first?[.status] as? Int, SCFrameStatus(rawValue: code) == .complete,
            let buf = sample.imageBuffer, let frame = Self.copy(buf, crop: crop)
        else { return }
        let step = ribbon.take(frame)
        let now = ProcessInfo.processInfo.systemUptime
        let refresh = now - previousPreview > 0.2
        if refresh { previousPreview = now }
        var preview: CGImage?
        if refresh {
            let w = 188
            let h = max(1, min(320, w * frame.h / frame.w))
            let small = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            small?.interpolationQuality = .high
            small?.draw(frame.image, in: CGRect(x: 0, y: 0, width: w, height: h))
            preview = small?.makeImage()
        }
        let value = Reading(
            width: ribbon.width, height: ribbon.height, lost: ribbon.failures,
            delta: step == .advance || step == .returning ? ribbon.lastDelta : 0,
            back: ribbon.backtrack, centers: ribbon.centers, offsets: ribbon.offsets, active: ribbon.active, atLimit: ribbon.limit,
            preview: preview)
        DispatchQueue.main.async { self.read?(value) }
    }

    static func copy(_ buf: CVPixelBuffer, crop: CGRect) -> Raster? {
        let x = Int(crop.minX)
        let y = Int(crop.minY)
        let w = Int(crop.width)
        let h = Int(crop.height)
        guard x >= 0, y >= 0, w > 0, h > 0,
            x + w <= CVPixelBufferGetWidth(buf), y + h <= CVPixelBufferGetHeight(buf),
            CVPixelBufferGetPixelFormatType(buf) == kCVPixelFormatType_32BGRA,
            CVPixelBufferLockBaseAddress(buf, .readOnly) == kCVReturnSuccess
        else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buf, .readOnly) }
        guard let src = CVPixelBufferGetBaseAddress(buf) else { return nil }
        let pitch = CVPixelBufferGetBytesPerRow(buf)
        var data = Data(count: w * h * 4)
        data.withUnsafeMutableBytes { base in
            for line in 0..<h {
                memcpy(base.baseAddress! + line * w * 4, src + (y + line) * pitch + x * 4, w * 4)
            }
        }
        return Raster(w: w, h: h, data: data)
    }
}
enum CaptureError: LocalizedError {
    case size, noWindow
    var errorDescription: String? {
        switch self {
        case .size: return "This window's size doesn't suit: resize it, then try again."
        case .noWindow: return "Choose a window shown on this desktop."
        }
    }
}

/// Scrolls with plain wheel events where the pointer really is: the pointer stays yours.
@MainActor final class Glide {
    private var running = false
    var usePhases = false
    private var previous = 0.0, residual = 0.0
    /// Kanif: points sent down, in all (the way back up is measured with it).
    private(set) var sent = 0
    private var location = CGPoint.zero
    private var pid: pid_t = 0
    func move(to point: CGPoint, owner: pid_t, speed: Double, time: Double) {
        let dt = running ? max(0, min(time - previous, 0.033)) : 1.0 / 60
        previous = time
        residual += dt * speed
        let amount = Int(residual)
        if amount == 0 { return }
        residual -= Double(amount)
        location = point
        pid = owner
        post(-amount, running ? .changed : .began)
        sent += amount
        running = true
    }
    func end() {
        if running && usePhases { post(0, .ended) }
        running = false
        residual = 0
    }
    private func post(_ amount: Int, _ phase: CGScrollPhase) {
        guard
            let e = CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                wheel1: Int32(amount), wheel2: 0, wheel3: 0)
        else { return }
        e.location = location
        if usePhases { e.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        if phase == .ended { e.postToPid(pid) } else { e.post(tap: .cgSessionEventTap) }
    }
}
