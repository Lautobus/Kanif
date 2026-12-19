// Ruban 0.6.1 (capture défilante, Lautobus), repris tel quel dans Kanif. Voir ScrollCapture.swift.
import AppKit
import ApplicationServices
import ScreenCaptureKit

// Le pointeur reste dans la liste principale. Pour les panneaux frères, seuls
// les ascenseurs verticaux de la même fenêtre peuvent être sollicités.
@MainActor final class NativePane {
    let rect: CGRect
    let bar: AXUIElement
    let initial: Double
    private(set) var requested: Double
    private var lastPost = 0.0
    private var step = 0.012
    private var available = false
    private(set) var done = false
    private(set) var writes = 0

    init?(_ element:AXUIElement, rect:CGRect) {
        guard WindowTarget.attribute(element,kAXRoleAttribute) as? String == kAXScrollBarRole,
              let n = WindowTarget.attribute(element,kAXValueAttribute) as? NSNumber,
              (0.0...1.0).contains(n.doubleValue) else { return nil }
        bar = element
        self.rect = rect
        initial = n.doubleValue
        requested = initial
        var writable = DarwinBoolean(false)
        available = AXUIElementIsAttributeSettable(bar,kAXValueAttribute as CFString,&writable) == .success && writable.boolValue
        done = initial >= 1
    }
    var value:Double? { (WindowTarget.attribute(bar,kAXValueAttribute) as? NSNumber)?.doubleValue }
    var canWrite:Bool { available }

    // L'appelant a vérifié l'identifiant de la fenêtre au point visé. On
    // remonte à partir de la ligne affichée, même si les cadres des groupes
    // AX sont absents ou si le serveur de fenêtres rapporte une autre origine.
    static func atPoint(_ point:CGPoint, in window:SCWindow) -> NativePane? {
        guard let app = WindowTarget.app(window),let owner = window.owningApplication,
              window.frame.contains(point) else { return nil }
        func pane(_ node:AXUIElement) -> NativePane? {
            let rect = WindowTarget.frame(node) ?? window.frame
            let norm = CGRect(x:(rect.minX-window.frame.minX)/window.frame.width,
                              y:(rect.minY-window.frame.minY)/window.frame.height,
                              width:rect.width/window.frame.width,height:rect.height/window.frame.height)
            if let v = WindowTarget.attribute(node,kAXVerticalScrollBarAttribute),
               CFGetTypeID(v) == AXUIElementGetTypeID(),let found = NativePane(v as! AXUIElement,rect:norm) { return found }
            guard let children = WindowTarget.attribute(node,kAXChildrenAttribute) as? [AXUIElement] else { return nil }
            let bars = children.prefix(12).filter { WindowTarget.attribute($0,kAXRoleAttribute) as? String == kAXScrollBarRole }
            for bar in bars {
                let direction = WindowTarget.attribute(bar,kAXOrientationAttribute) as? String
                if direction == kAXHorizontalOrientationValue { continue }
                if direction == kAXVerticalOrientationValue || bars.count == 1 {
                    if let found = NativePane(bar,rect:norm) { return found }
                }
            }
            return nil
        }
        var element:AXUIElement?
        if AXUIElementCopyElementAtPosition(app,Float(point.x),Float(point.y),&element) != .success {
            AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),Float(point.x),Float(point.y),&element)
        }
        var pid:pid_t = 0
        for _ in 0..<12 {
            guard let node = element,AXUIElementGetPid(node,&pid) == .success,pid == owner.processID else { break }
            let role = WindowTarget.attribute(node,kAXRoleAttribute) as? String
            if role == kAXScrollAreaRole, let axis = pane(node) { return axis }
            if role == kAXWindowRole || role == kAXApplicationRole || role == "AXWebArea" { break }
            guard let parent = WindowTarget.attribute(node,kAXParentAttribute),CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = (parent as! AXUIElement)
        }
        return nil
    }
    // La valeur AX est une fraction de la course, jamais un décalage d'image.
    // Les pixels assemblés proviennent exclusivement du déplacement observé.
    func drive(now:Double,pixels:Int,rate:Double,height:Int) {
        guard available,!done,now-lastPost >= 0.027 else { return }
        guard let actual = value else { available = false;return }
        if actual >= 0.999999 { done = true; return }
        if requested > actual+0.002 && now-lastPost < 0.085 { return }
        if writes > 0 && actual < requested-0.01 { available = false;return }
        if pixels > 1,actual > initial {
            let travel = Double(pixels)/(actual-initial)
            let jump = min(Double(height)*0.10,rate*0.035)
            step = min(0.10,step*2.0,max(0.00001,jump/max(1,travel)))
        } else if writes > 0 {
            step = min(0.05,step*1.6)
        }
        let target = min(1,max(actual,requested)+step)
        guard AXUIElementSetAttributeValue(bar,kAXValueAttribute as CFString,NSNumber(value:target)) == .success else {
            available = false;return
        }
        requested = target
        lastPost = now
        writes += 1
    }

    // Recherche bornée dans les groupes de disposition. Ne pas parcourir le
    // contenu des documents, ni prendre une liste imbriquée pour un panneau frère.
    static func discover(_ target: SCWindow) -> [NativePane] {
        guard let win = WindowTarget.matchingWindow(target) else { return [] }
        let frame = target.frame
        let deadline = ProcessInfo.processInfo.systemUptime + 0.18
        var group = [(AXUIElement,Int)]()
        group.append((win,0))
        var seen = 0
        while !group.isEmpty, seen < 34, ProcessInfo.processInfo.systemUptime < deadline {
            let (node,depth) = group.removeFirst()
            seen += 1
            guard let children = WindowTarget.attribute(node,kAXChildrenAttribute) as? [AXUIElement] else { continue }
            var panes = [NativePane]()
            for child in children.prefix(30) {
                guard let role = WindowTarget.attribute(child,kAXRoleAttribute) as? String else { continue }
                if role != kAXScrollAreaRole {
                    if depth < 4 && [kAXSplitGroupRole,kAXGroupRole,kAXTabGroupRole].contains(role) {
                        group.append((child,depth+1))
                    }
                    continue
                }
                guard let area = WindowTarget.frame(child) else { continue }
                let box = frame.intersection(area)
                guard !box.isNull, box.width >= 48,box.height > frame.height*0.45 else { continue }
                let norm = CGRect(x:(box.minX-frame.minX)/frame.width,y:(box.minY-frame.minY)/frame.height,
                                  width:box.width/frame.width,height:box.height/frame.height)
                var vertical: AXUIElement?
                if let item = WindowTarget.attribute(child,kAXVerticalScrollBarAttribute),CFGetTypeID(item) == AXUIElementGetTypeID() {
                    vertical = (item as! AXUIElement)
                } else if let contents = WindowTarget.attribute(child,kAXChildrenAttribute) as? [AXUIElement] {
                    vertical = contents.prefix(10).first {
                        WindowTarget.attribute($0,kAXRoleAttribute) as? String == kAXScrollBarRole &&
                        WindowTarget.attribute($0,kAXOrientationAttribute) as? String == kAXVerticalOrientationValue
                    }
                }
                if let bar = vertical, let pane = NativePane(bar,rect:norm) { panes.append(pane) }
            }
            guard (2...6).contains(panes.count) else { continue }
            panes.sort { $0.rect.minX < $1.rect.minX }
            // Écarter les contrôles superposés ou séparés par un panneau manquant.
            guard panes.first!.rect.minX < 0.09,panes.last!.rect.maxX > 0.91,
                  zip(panes,panes.dropFirst()).allSatisfy({ a,b in
                      b.rect.minX >= a.rect.maxX-0.003 && b.rect.minX < a.rect.maxX+0.045
                  }) else { continue }
            return panes
        }
        return []
    }

    var report:[String:Any] {
        ["x":rect.minX,"y":rect.minY,"width":rect.width,"height":rect.height,
         "start":initial,"end":value ?? -1,"writes":writes]
    }
}

// Un pilote par vue secondaire. Les gestes de secours sont bornés et dirigés
// vers l'identifiant de fenêtre choisi. Ils cessent sans réponse de cette vue.
@MainActor final class Companion {
    let index:Int
    let point:CGPoint
    let axis:NativePane?
    private var lastPost = 0.0, lastMovement = 0.0
    private var attempts = 0, offset = 0, posted = 0
    private(set) var exhausted = false
    init(index:Int,point:CGPoint,axis:NativePane?) {
        self.index = index; self.point = point; self.axis = axis
    }
    func update(now:Double,pixels:Int,rate:Double,height:Int,pid:pid_t,id:CGWindowID) {
        guard !exhausted else { return }
        if pixels > offset { lastMovement = now; offset = pixels;attempts = 0 }
        if let axis,axis.canWrite {
            axis.drive(now:now,pixels:pixels,rate:rate,height:height)
            if axis.done && (axis.initial >= 1 || pixels > 0) { exhausted = true }
            if axis.writes > 0 || axis.done { return }
        }
        guard now-lastPost >= 0.03 else { return }
        if offset > 0 && now-lastMovement > 0.48 && attempts >= 4 { exhausted = true;return }
        if attempts >= 4 { return }
        guard let e = CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:1,
                              wheel1:-Int32(min(offset == 0 ? 20 : 88, max(1,rate*0.032))),wheel2:0,wheel3:0) else { return }
        e.location = point
        e.setIntegerValueField(.scrollWheelEventIsContinuous,value:1)
        e.setIntegerValueField(.mouseEventWindowUnderMousePointer,value:Int64(id))
        e.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,value:Int64(id))
        e.postToPid(pid)
        attempts += 1; posted += 1; lastPost = now
    }
    var report:[String:Any] {
        var result = axis?.report ?? [:]
        result["pane"] = index
        result["directed"] = posted
        return result
    }
}
