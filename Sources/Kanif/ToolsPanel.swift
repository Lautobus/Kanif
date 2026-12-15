import AppKit
import SwiftUI

/// The panel under the menu bar icon, two pages that swap (see PageSwap): the tools, and Kanif's
/// settings (PanelSettings), wider. The tools: the name and the gear, then one list, each tool with
/// a small pictogram in the colour of its name, only the tools switched on, in Kanif's order and
/// groups or in the Custom one (Settings › Tools). The row under the pointer (or reached with the
/// arrow keys) turns blue; none is blue as the panel opens. The panel is as tall as its tools; on a
/// screen too short for them, the list scrolls, the cut row fading to say so.
struct ToolsPanel: View {
    @ObservedObject var model: ToolboxModel

    /// `row`: highlighted from the start, for the developer aids' pictures.
    init(model: ToolboxModel, row: String? = nil) {
        self.model = model
        self.row = row
    }

    private let row: String?

    var body: some View {
        PageSwap(showing: model.showingSettings, pages: [false, true], animated: model.swapAnimated) { settings in
            if settings {
                PanelSettings(model: model)
            } else {
                ToolList(model: model, row: row)
            }
        }
        .kanifInk()
        .background(KeyCatcher(openings: model.openings, settings: model.showingSettings) { key in
            if model.showingSettings {
                switch key {
                case .close: model.escapeSettings()
                case .selectAll: model.selectAllLines()
                case .delete: model.removeSelectedSeparators()
                default: break
                }
            } else {
                list?(key)
            }
        })
        .onPreferenceChange(ListKeys.self) { list = $0.press }
        // No background of its own: MenuPanel draws it with its frame (a second one, drawn by
        // SwiftUI a frame later, would flicker on the edges while the panel moves).
    }

    /// The list's own handling of the keys, handed up from it.
    @State private var list: ((PanelKey) -> Void)?
}

/// The top of each page: its title on the left, a hairline under it inside the margins.
struct PanelHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: KanifUI.Space.s) {
            Text(title).font(.system(size: KanifUI.Size.secondary, weight: .semibold))
            Spacer(minLength: 0)
            trailing
        }
        .padding(.leading, KanifUI.Space.margin)
        // A pictogram button's box is wider than its drawing: the drawing ends on the margin.
        .padding(.trailing, KanifUI.Space.margin - (24 - KanifUI.Glyph.regular) / 2)
        .frame(height: KanifUI.Space.row)
        .padding(.top, KanifUI.Space.xs)
        .overlay(alignment: .bottom) { KanifUI.lineColor.frame(height: 1).padding(.horizontal, KanifUI.Space.margin) }
    }
}

/// How the list's key handling reaches the panel, which holds the keyboard for both pages.
private struct ListKeys: PreferenceKey {
    struct Handler: Equatable {
        let id = UUID()
        let press: ((PanelKey) -> Void)?
        static func == (a: Handler, b: Handler) -> Bool { a.id == b.id }
    }
    static let defaultValue = Handler(press: nil)
    static func reduce(value: inout Handler, nextValue: () -> Handler) {
        let next = nextValue()
        if next.press != nil { value = next }
    }
}

/// The tools' page.
private struct ToolList: View {
    @ObservedObject var model: ToolboxModel
    @State private var highlighted: String?
    /// The highlight comes from the arrow keys: the list scrolls to keep it in sight.
    @State private var byKeyboard = false
    /// There is more under the edge.
    @State private var moreBelow = false
    /// The tool whose value is under the pointer, and the one whose value's menu is open.
    @State private var overValue: String?
    @State private var openValue: String?
    /// Counts, tool by tool, the menus asked for with →.
    @State private var valueOpenings: [String: Int] = [:]

    init(model: ToolboxModel, row: String?) {
        self.model = model
        _highlighted = State(initialValue: row)
    }

    var body: some View {
        let height = PanelMetrics.visibleHeight(model, room: Self.room)
        VStack(spacing: 0) {
            PanelHeader(title: "Kanif") {
                if let version = model.availableUpdate {
                    UpdatePill(version: version) {
                        model.closePanel()
                        model.updates?.checkNow()
                    }
                }
                SymbolButton(symbol: "gearshape", help: "Settings (⌘,)") { model.openSettings() }
            }
            if let banner = model.banner {
                BannerView(banner: banner) { model.banner = nil }
                    .padding(.horizontal, KanifUI.Space.m)
                    .padding(.vertical, KanifUI.Space.s)
            }
            if model.panelTools.isEmpty {
                Text("Every tool is switched off. The gear brings them back, in Settings › Tools.")
                    .font(.system(size: KanifUI.Size.secondary))
                    .lineSpacing(KanifUI.Space.line)
                    .foregroundStyle(KanifUI.secondaryColor)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, KanifUI.Space.margin)
                    .padding(.vertical, KanifUI.Space.xl)
            } else {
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
        }
        .frame(width: KanifUI.Width.panel)
        .preference(key: ListKeys.self, value: ListKeys.Handler(press: press))
    }

    /// The height left for the list under the menu bar and the panel's header.
    private static var room: CGFloat { max((NSScreen.main?.visibleFrame.height ?? 800) - 80, 300) }

    /// The cut row fades out, so that the edge doesn't look like the end.
    private var fade: some View {
        LinearGradient(colors: [KanifUI.bodyColor.opacity(0), KanifUI.bodyColor], startPoint: .top, endPoint: .bottom)
            .frame(height: KanifUI.Space.xl)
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
            ForEach(Array(model.panelSections.enumerated()), id: \.offset) { index, section in
                if index > 0 { separator } else { Color.clear.frame(height: PanelMetrics.topGap) }
                rows(section)
            }
            Color.clear.frame(height: PanelMetrics.bottom).id(Edge.bottom)
        }
    }

    private var separator: some View {
        KanifUI.lineColor.frame(height: 1).padding(.horizontal, KanifUI.Space.margin).frame(height: PanelMetrics.separator)
    }

    private func rows(_ tools: [Tool]) -> some View {
        VStack(spacing: PanelMetrics.rowSpacing) {
            ForEach(tools) { tool in
                let value = tool.shownValue(in: model)
                // On its value, only the value lights up: a click there opens its menu, nothing else.
                let lit = highlighted == tool.id && !(value != nil && (overValue == tool.id || openValue == tool.id))
                PanelRow(title: tool.name, symbol: tool.symbol, highlighted: lit,
                         help: tool.help, hover: { hover(tool.id, $0) }) {
                    model.run(tool)
                } accessory: {
                    HStack(spacing: KanifUI.Space.s) {
                        if let value { valueLabel(value, of: tool.id, onBlue: lit) }
                        // What a tool app has at work: to read, not to click.
                        if let work = model.work[tool.id]?.text {
                            ValueLabel(text: work, size: KanifUI.Size.secondary, opens: false, onBlue: lit).fixedSize()
                        }
                        if let isOn = tool.isOn {
                            Toggle(tool.shortName, isOn: .constant(isOn(model)))
                                .kanifSwitch(tint: lit ? Color.white.opacity(0.35) : KanifUI.blueColor)
                                .allowsHitTesting(false) // the whole row is the switch
                                .accessibilityHidden(true)
                        }
                    }
                }
                .overlay(alignment: .trailing) {
                    if let value {
                        // As tall as the row, from the name to halfway to the switch, or to the row's end.
                        let end = tool.isOn == nil ? KanifUI.Space.m : KanifUI.Space.xs
                        valueLabel(value, of: tool.id).hidden()
                            .padding(.leading, KanifUI.Space.s)
                            .padding(.trailing, end)
                            .frame(height: PanelMetrics.row)
                            .opensMenu(value.label, value: value.text(model, .now), edge: tool.isOn == nil ? .trailing : .leading,
                                       help: value.help(model), inset: tool.isOn == nil ? end : KanifUI.Space.s,
                                       openings: valueOpenings[tool.id, default: 0], hover: { over in
                                           if over { overValue = tool.id } else if overValue == tool.id { overValue = nil }
                                       }, opened: { openValue = $0 ? tool.id : nil }) { value.lines(model, tool) }
                            .padding(.trailing, KanifUI.Space.margin - end + (tool.isOn == nil ? 0 : KanifUI.switchSize.width + KanifUI.Space.s))
                    }
                }
                .id(tool.id)
                .accessibilityValue(tool.isOn.map { $0(model) ? "On" : "Off" } ?? model.work[tool.id]?.text ?? "")
            }
        }
    }

    private func valueLabel(_ value: ToolValue, of id: String, onBlue: Bool = false) -> some View {
        func label(_ now: Date) -> ValueLabel {
            ValueLabel(text: value.text(model, now), size: KanifUI.Size.secondary, lit: overValue == id || openValue == id, onBlue: onBlue)
        }
        return Group {
            if value.counts { TimelineView(.periodic(from: .now, by: 1)) { label($0.date) } } else { label(.now) }
        }
        .fixedSize()
        .accessibilityHidden(true)
    }

    // MARK: Using it

    private func hover(_ row: String, _ inside: Bool) {
        byKeyboard = false
        if inside { highlighted = row } else if highlighted == row { highlighted = nil }
    }

    private func press(_ key: PanelKey) {
        byKeyboard = true
        let order = model.panelTools
        let index = highlighted.flatMap { id in order.firstIndex { $0.id == id } }
        switch key {
        case .down: highlighted = order.isEmpty ? nil : order[index.map { ($0 + 1) % order.count } ?? 0].id
        case .up: highlighted = order.isEmpty ? nil : order[index.map { ($0 + order.count - 1) % order.count } ?? order.count - 1].id
        case .go: if let index { model.run(order[index]) }
        case .right:
            if let index, order[index].shownValue(in: model) != nil { valueOpenings[order[index].id, default: 0] += 1 }
        case .close: model.dismissPanel()
        case .selectAll, .delete: break
        }
    }
}

/// The list's measures, from Kanif's (KanifUI.Space). They are decisions, not measurements: the
/// panel's height comes out of them before anything is drawn, so the panel opens at its size.
@MainActor
enum PanelMetrics {
    static let row = KanifUI.Space.row
    static let rowSpacing = KanifUI.Space.rowGap
    /// A hairline between groups and the room on each side of it.
    static let separator = 2 * KanifUI.Space.s + 1
    static let topGap = KanifUI.Space.s
    static let bottom = KanifUI.Space.s

    private static func rows(_ count: Int) -> CGFloat { CGFloat(count) * row + CGFloat(max(count - 1, 0)) * rowSpacing }

    /// The whole list, the space under the last tool included.
    static func fullHeight(_ sections: [[Tool]]) -> CGFloat {
        sections.enumerated().reduce(bottom) { height, item in
            height + (item.offset > 0 ? separator : topGap) + rows(item.element.count)
        }
    }

    /// All of it, unless the screen is too short for it.
    static func visibleHeight(_ model: ToolboxModel, room: CGFloat) -> CGFloat {
        min(fullHeight(model.panelSections), room)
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
                Text(title).font(.system(size: KanifUI.Size.body)).lineLimit(1).padding(.leading, KanifUI.Space.l)
                Spacer(minLength: KanifUI.Space.s)
                accessory
            }
            .foregroundStyle(highlighted ? Color.white : KanifUI.inkColor)
            .padding(.horizontal, KanifUI.Space.m)
            .frame(height: PanelMetrics.row)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(highlighted ? KanifUI.selectionColor : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false) // the list has the keyboard, not the rows (see KeyCatcher)
        .onHover(perform: hover)
        .help(help ?? "")
        // The highlight's edge, so that the pictograms start on the margin.
        .padding(.horizontal, KanifUI.Space.margin - KanifUI.Space.m)
    }
}

// MARK: - Keyboard

enum PanelKey { case up, down, right, go, close, selectAll, delete }

/// Takes the panel's keyboard: arrows, Return or Space, Esc. First in line each time the panel
/// opens. With the settings showing: Esc (a selection first, then back to the tools), and in
/// Settings › Tools ⌘A and Delete for the lines of the Custom list.
private struct KeyCatcher: NSViewRepresentable {
    let openings: Int
    /// Back from the settings, where a tab or a switch may have taken the keyboard: it comes back here.
    let settings: Bool
    let press: (PanelKey) -> Void

    func makeNSView(context: Context) -> KeyView { KeyView() }

    func updateNSView(_ view: KeyView, context: Context) {
        view.press = press
        guard view.openings != openings || view.settings != settings else { return }
        view.openings = openings
        view.settings = settings
        // The panel's window comes just after this pass.
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
    }

    final class KeyView: NSView {
        var press: (PanelKey) -> Void = { _ in }
        var openings = 0
        var settings = false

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
            case 124: press(.right)
            case 36, 76, 49: press(.go)
            case 53: press(.close)
            case 51, 117: press(.delete)
            default:
                if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "a" {
                    press(.selectAll)
                } else {
                    super.keyDown(with: event)
                }
            }
        }

        /// ⌘A as Edit › Select All sends it, while a Kanif window has its menus.
        override func selectAll(_ sender: Any?) { press(.selectAll) }
    }
}

// MARK: - In the panel

/// The panel's content as MenuPanel holds it: the panel takes its size, width and height (see
/// WindowFit), and the content stays pinned to the top, centred, while the panel moves.
struct PanelContent: View {
    @ObservedObject var model: ToolboxModel
    let fit: WindowFit

    var body: some View {
        ToolsPanel(model: model)
            .environment(\.windowFit, fit)
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { fit.contentChanged(to: $0) }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

struct BannerView: View {
    let banner: Banner
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: KanifUI.Space.s) {
            Text(banner.text)
                .font(.system(size: KanifUI.Size.secondary))
                .lineSpacing(KanifUI.Space.line)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if let title = banner.actionTitle, let action = banner.action {
                    Button(title, action: action).buttonStyle(KanifButtonStyle())
                }
                Spacer()
                Button("Dismiss", action: dismiss).buttonStyle(KanifButtonStyle(prominent: false))
            }
        }
        .padding(KanifUI.Space.m)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(KanifUI.softColor))
    }
}
