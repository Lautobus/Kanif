// From Ruban 0.6.1 (Lautobus's scrolling capture app): its WindowPicker.swift, without Ruban's system picker and
// `point` (Kanif aims where you clicked). See ScrollCapture.swift.
import AppKit
import ScreenCaptureKit

/// The window chosen, through Accessibility: brought to the front, found among its app's windows, and its
/// elements' attributes and frames.
@MainActor enum WindowTarget {
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    static func frame(_ element: AXUIElement) -> CGRect? {
        guard let pos = attribute(element, kAXPositionAttribute), CFGetTypeID(pos) == AXValueGetTypeID(),
            let size = attribute(element, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var p = CGPoint.zero
        var s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return CGRect(origin: p, size: s)
    }
    static func app(_ window: SCWindow) -> AXUIElement? {
        guard AXIsProcessTrusted(), let pid = window.owningApplication?.processID else { return nil }
        let a = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(a, 0.12)
        return a
    }
    static func raise(_ window: SCWindow) {
        guard let pid = window.owningApplication?.processID, let target = NSRunningApplication(processIdentifier: pid) else { return }
        NSApp.yieldActivation(to: target)
        target.activate(options: [])
        if let ax = matchingWindow(window) {
            AXUIElementPerformAction(ax, kAXRaiseAction as CFString)
        }
    }
    static func matchingWindow(_ window: SCWindow) -> AXUIElement? {
        guard let app = app(window), let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        let candidates = windows.filter { item in
            guard let box = frame(item) else { return false }
            let w = window.frame
            return abs(box.minX - w.minX) < 3 && abs(box.minY - w.minY) < 3 && abs(box.width - w.width) < 3
                && abs(box.height - w.height) < 3
        }
        if candidates.count == 1 { return candidates.first }
        let exact = candidates.filter { (attribute($0, kAXTitleAttribute) as? String) == window.title }
        return exact.count == 1 ? exact.first : nil
    }
}
