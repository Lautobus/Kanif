import AppKit
import SwiftUI

/// The panel under the menu bar icon: its name and the gear, then one list that never moves, in
/// groups, each tool with a small pictogram in the colour of its name. The row under the pointer
/// (or reached with the arrow keys) turns blue; none is blue as the panel opens. The panel is as
/// tall as the tools chosen to be always visible; the others come next in the same list, a
/// scroll away, the first of them cut by the edge to say so.
struct ToolsPanel: View {
    @ObservedObject var model: ToolboxModel
    @State private var highlighted: String?
    /// The highlight comes from the arrow keys: the list scrolls to keep it in sight.
    @State private var byKeyboard = false
    /// There is more under the edge.
    @State private var moreBelow = false
    /// Where each row with a menu is, for the menu to open beside it.
    @State private var anchors = RowAnchors()

    /// `row`: highlighted from the start, for the developer aids' pictures.
    init(model: ToolboxModel, row: String? = nil) {
        self.model = model
        _highlighted = State(initialValue: row)
    }

    var body: some View {
        let height = PanelMetrics.visibleHeight(model, room: Self.room)
        VStack(spacing: 0) {
            header
            if let banner = model.banner {
                BannerView(banner: banner) { model.banner = nil }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    list.onGeometryChange(for: Bool.self, of: {
                        // The space under the last tool doesn't count as more.
                        $0.frame(in: .named("panel")).maxY > height + PanelMetrics.bottom + 1
                    }) { moreBelow = $0 }
                }
                .coordinateSpace(.named("panel"))
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.never) // the cut row says it, like in a macOS menu
                .frame(height: height)
                .overlay(alignment: .bottom) { fade.opacity(moreBelow ? 1 : 0) }
                .onChange(of: highlighted) { before, row in
                    if byKeyboard, let row { reveal(row, from: before, proxy) }
                }
                .onChange(of: model.openings) { // the panel opens at the top
                    highlighted = nil
                    proxy.scrollTo(Edge.top, anchor: .top)
                }
            }
        }
        .frame(width: KanifUI.Width.panel)
        .kanifInk()
        .background(KeyCatcher(openings: model.openings, press: press))
        // Also fills the popover's arrow (hasFullSizeContent).
        .background(KanifUI.bodyColor.ignoresSafeArea())
    }

    /// The height left for the list under the menu bar and the panel's header.
    private static var room: CGFloat { max((NSScreen.main?.visibleFrame.height ?? 800) - 80, 300) }

    /// The cut row fades out, so that the edge doesn't look like the end.
    private var fade: some View {
        LinearGradient(colors: [KanifUI.bodyColor.opacity(0), KanifUI.bodyColor], startPoint: .top, endPoint: .bottom)
            .frame(height: 22)
            .allowsHitTesting(false)
    }

    private enum Edge { case top, bottom }

    /// Keeps the row in sight, clear of the edge and its fade: the list scrolls as far as the
    /// next row in the direction the highlight moves, or to the very end of the list. One scroll
    /// only: of two asked for at once, SwiftUI keeps the last.
    private func reveal(_ row: String, from before: String?, _ proxy: ScrollViewProxy) {
        let order = model.panelTools
        guard let index = order.firstIndex(where: { $0.id == row }) else { return }
        let goingUp = before.flatMap { id in order.firstIndex { $0.id == id } }.map { $0 > index } ?? false
        if index == 0 {
            proxy.scrollTo(Edge.top, anchor: .top)
        } else if index == order.count - 1 {
            proxy.scrollTo(Edge.bottom, anchor: .bottom)
        } else {
            proxy.scrollTo(order[goingUp ? index - 1 : index + 1].id)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 0).id(Edge.top)
            let groups = model.mainGroups
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                if index > 0 { separator }
                if let title = group.first?.group.title {
                    groupTitle(title)
                } else if index == 0 {
                    topGap
                }
                rows(group)
            }
            if !model.moreTools.isEmpty {
                if groups.isEmpty { topGap } else { separator }
                rows(model.moreTools)
            }
            Color.clear.frame(height: PanelMetrics.bottom).id(Edge.bottom)
        }
    }

    /// The first tools, clear of the header's line when they have no title.
    private var topGap: some View { Color.clear.frame(height: PanelMetrics.topGap) }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Kanif").font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 0)
            if let version = model.availableUpdate {
                UpdatePill(version: version) {
                    model.closePanel()
                    model.updates?.checkNow()
                }
            }
            SymbolButton(symbol: "gearshape", help: "Settings (⌘,)", size: 15) { model.openSettings() }
        }
        .padding(.leading, 21)
        .padding(.trailing, 15)
        .frame(height: 36)
        .padding(.top, 3)
        .overlay(alignment: .bottom) { KanifUI.lineColor.frame(height: 1).padding(.horizontal, 21) }
    }

    /// The title of one group, over its tools: not of the whole panel.
    private func groupTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(KanifUI.secondaryColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 21)
            .padding(.top, 6)
            .frame(height: PanelMetrics.title)
            .accessibilityAddTraits(.isHeader)
    }

    private var separator: some View {
        KanifUI.lineColor.frame(height: 1).padding(.horizontal, 21).frame(height: PanelMetrics.separator)
    }

    private func rows(_ tools: [Tool]) -> some View {
        VStack(spacing: PanelMetrics.rowSpacing) {
            ForEach(tools) { tool in
                PanelRow(title: tool.name, symbol: tool.symbol, highlighted: highlighted == tool.id,
                         help: tool.help, hover: { hover(tool.id, $0) }) {
                    activate(tool)
                } accessory: {
                    if let isOn = tool.isOn {
                        Toggle(tool.shortName, isOn: .constant(isOn(model)))
                            .kanifSwitch(tint: highlighted == tool.id ? Color.white.opacity(0.35) : KanifUI.blueColor)
                            .allowsHitTesting(false) // the whole row is the switch
                            .accessibilityHidden(true)
                    }
                }
                .id(tool.id)
                .background { if !tool.choices.isEmpty { RowAnchor(id: tool.id, anchors: anchors) } }
                .accessibilityValue(tool.isOn.map { $0(model) ? "On" : "Off" } ?? "")
                .contextMenu {
                    if model.isSecondary(tool) {
                        Button("Always Show “\(tool.shortName)”") { model.setSecondary(tool, false) }
                    } else {
                        Button("Move “\(tool.shortName)” Further Down") { model.setSecondary(tool, true) }
                    }
                    Button("Choose Tools…") { model.openSettings(.tools) }
                }
            }
        }
    }

    // MARK: Using it

    private func hover(_ row: String, _ inside: Bool) {
        byKeyboard = false
        if inside { highlighted = row } else if highlighted == row { highlighted = nil }
    }

    private func activate(_ tool: Tool) {
        guard !tool.choices.isEmpty else {
            model.run(tool)
            return
        }
        let menu = NSMenu()
        for choice in tool.choices {
            let item = ActionItem(title: choice.name) { [model] in choice.run(model) }
            item.image = NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        // Beside the row, like the submenu of a macOS menu.
        if let view = anchors.views[tool.id], view.window != nil {
            menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.maxX - 4, y: view.isFlipped ? 0 : view.bounds.maxY), in: view)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        highlighted = nil
    }

    private func press(_ key: PanelKey) {
        byKeyboard = true
        let order = model.panelTools
        let index = highlighted.flatMap { id in order.firstIndex { $0.id == id } }
        switch key {
        case .down: highlighted = order.isEmpty ? nil : order[index.map { ($0 + 1) % order.count } ?? 0].id
        case .up: highlighted = order.isEmpty ? nil : order[index.map { ($0 + order.count - 1) % order.count } ?? order.count - 1].id
        case .go: if let index { activate(order[index]) }
        case .close: model.closePanel()
        }
    }
}

/// The list's measures. They are decisions, not measurements: the panel's height comes out of
/// them before anything is drawn, so the popover opens at the right size.
@MainActor
enum PanelMetrics {
    static let row: CGFloat = 34
    static let rowSpacing: CGFloat = 1
    static let separator: CGFloat = 17
    static let title: CGFloat = 31
    static let topGap: CGFloat = 8
    static let bottom: CGFloat = 10
    /// How much of the next row shows under the tools always visible.
    static let peek: CGFloat = 21

    private static func rows(_ count: Int) -> CGFloat { CGFloat(count) * row + CGFloat(max(count - 1, 0)) * rowSpacing }

    /// The tools always visible, without the space under the last one.
    static func mainHeight(_ groups: [[Tool]]) -> CGFloat {
        groups.enumerated().reduce(0) { height, item in
            let (index, group) = item
            let above = (index > 0 ? separator : 0) + (group.first?.group.title != nil ? title : index == 0 ? topGap : 0)
            return height + above + rows(group.count)
        }
    }

    static func fullHeight(_ groups: [[Tool]], more: Int) -> CGFloat {
        let rest = more == 0 ? 0 : (groups.isEmpty ? topGap : separator) + rows(more)
        return mainHeight(groups) + rest + bottom
    }

    /// What the panel shows of the list: the tools always visible and the top of the next one.
    /// All of it when that would hide a single tool, or when none is always visible; never more
    /// than the screen's room.
    static func visibleHeight(_ model: ToolboxModel, room: CGFloat) -> CGFloat {
        let groups = model.mainGroups, more = model.moreTools.count
        let full = fullHeight(groups, more: more)
        guard more > 1, !groups.isEmpty else { return min(full, room) }
        return min(mainHeight(groups) + separator + peek, room)
    }
}

/// One line of the list: 34 pt high, the highlight from edge to edge but for a small margin.
private struct PanelRow<Accessory: View>: View {
    let title: String
    let symbol: PanelSymbol
    let highlighted: Bool
    let help: String?
    let hover: (Bool) -> Void
    let action: () -> Void
    @ViewBuilder let accessory: Accessory

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                PanelPictogram(symbol: symbol).frame(width: 24, height: 24)
                Text(title).font(.system(size: 15)).lineLimit(1).padding(.leading, 16)
                Spacer(minLength: 8)
                accessory
            }
            .foregroundStyle(highlighted ? Color.white : KanifUI.inkColor)
            .padding(.horizontal, 12)
            .frame(height: PanelMetrics.row)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(highlighted ? KanifUI.selectionColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false) // the list has the keyboard, not the rows (see KeyCatcher)
        .onHover(perform: hover)
        .help(help ?? "")
        .padding(.horizontal, 9)
    }
}

// MARK: - Keyboard, menus

enum PanelKey { case up, down, go, close }

/// Takes the panel's keyboard: arrows, Return or Space, Esc. First in line each time the panel opens.
private struct KeyCatcher: NSViewRepresentable {
    let openings: Int
    let press: (PanelKey) -> Void

    func makeNSView(context: Context) -> KeyView { KeyView() }

    func updateNSView(_ view: KeyView, context: Context) {
        view.press = press
        guard view.openings != openings else { return }
        view.openings = openings
        // The popover's window comes just after this pass.
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }

    final class KeyView: NSView {
        var press: (PanelKey) -> Void = { _ in }
        var openings = 0

        override var acceptsFirstResponder: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }

        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 125: press(.down)
            case 126: press(.up)
            case 36, 76, 49: press(.go)
            case 53: press(.close)
            default: super.keyDown(with: event)
            }
        }
    }
}

/// The AppKit views behind the rows that open a menu.
@MainActor
private final class RowAnchors {
    var views: [String: NSView] = [:]
}

private struct RowAnchor: NSViewRepresentable {
    let id: String
    let anchors: RowAnchors

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchors.views[id] = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(title: String, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}

// MARK: - The popover

/// The panel as the popover shows it: the popover takes the panel's size (see WindowFit), and
/// the panel stays pinned under the arrow while it animates, its background below it meanwhile.
struct PopoverPanel: View {
    @ObservedObject var model: ToolboxModel
    let fit: WindowFit

    var body: some View {
        ToolsPanel(model: model)
            .environment(\.windowFit, fit)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { fit.contentChanged(to: $0) }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .background(KanifUI.bodyColor.ignoresSafeArea())
    }
}

struct BannerView: View {
    let banner: Banner
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(banner.text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if let title = banner.actionTitle, let action = banner.action {
                    Button(title, action: action).buttonStyle(KanifButtonStyle())
                }
                Spacer()
                Button("Dismiss", action: dismiss).buttonStyle(KanifButtonStyle(prominent: false))
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(KanifUI.softColor))
    }
}
