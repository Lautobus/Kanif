import AppKit
import SwiftUI

// Kanif's window base (see DESIGN.md): one background, white or dark gray, hairlines between the
// zones, blue for what is chosen or at work, and every window as tall as its content. Modules below
// are combined by each tool; a new tool is a new combination.

enum KanifUI {
    /// Each window has its width; the height follows the content.
    enum Width {
        /// Room for the longest capture and its result, « Capture Window… » and « Record ».
        static let panel: CGFloat = 274
        static let settings: CGFloat = 420
        /// Convert Media and Download Media: one window, one width.
        static let media: CGFloat = 416
        /// The Color Studio: the editor and the values side by side under the palette.
        static let color: CGFloat = 632
        /// QR Code: the Media tools' width, a window of tabs like theirs.
        static let code: CGFloat = media
    }

    // MARK: Measures (DESIGN.md, "Measures")
    // Every screen takes its text sizes and spaces from here, and from nowhere else: change one
    // and all of Kanif follows. They start from the panel's: 15 pt names, 34 pt rows, 21 pt margins.

    /// Text sizes, by role. Weights stay with each text.
    enum Size {
        /// What is read first: a tool's name, a setting, a value, a field, a confirmation.
        static let body: CGFloat = 15
        /// What explains or completes it: the help under a setting, a status, a file's details.
        /// Also the text of buttons, tabs and chips, and a title (semibold).
        static let secondary: CGFloat = 13
        /// The title of a section or of a field (medium).
        static let caption: CGFloat = 12
        /// Figures under the colour bands, counters, badges.
        static let small: CGFloat = 11
        /// One big value: a colour's code, the contrast specimen, a QR code's address.
        static let display: CGFloat = 24
    }

    /// Pictograms drawn with text (SF Symbols), by role.
    enum Glyph {
        /// Chevrons and ticks inside a control.
        static let tiny: CGFloat = 9
        /// Beside secondary text: a folder, a close cross.
        static let small: CGFloat = 13
        /// An action of its own: copy, save, the eyedropper, the gear.
        static let regular: CGFloat = 15
        /// The panel's tools.
        static let pictogram: CGFloat = 16
        /// An empty zone's, above its text.
        static let large: CGFloat = 34
        /// The same, in a zone without a frame.
        static let medium: CGFloat = 24
    }

    /// Spaces, on one scale.
    enum Space {
        /// Left and right of everything, in the panel and in every window.
        static let margin: CGFloat = 21
        /// A line of a list: the panel's tools, a setting, a colour's value.
        static let row: CGFloat = 34
        /// Between two lines of the panel, so their highlights don't touch.
        static let rowGap: CGFloat = 1
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        /// Also each side of a hairline between groups.
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
        /// Between the lines of a text that takes several.
        static let line: CGFloat = 2
        /// A hairline between groups and its room each side (`RowDivider`): the panel, the menus.
        static let divider: CGFloat = 2 * s + 1
    }

    /// The background of every window and of the panel.
    static let body = dynamic(light: hex(0xFFFFFF), dark: hex(0x303135))
    static let ink = dynamic(light: hex(0x222222), dark: hex(0xF8F8F6))
    static let secondaryInk = dynamic(light: hex(0x676767), dark: hex(0xC5C6CB))
    /// A switch that is off.
    static let switchTrack = dynamic(light: hex(0x222222, 0.13), dark: hex(0xF8F8F6, 0.22))
    static let switchSize = CGSize(width: 26, height: 15)
    static let line = dynamic(light: hex(0x222222, 0.13), dark: hex(0xF8F8F6, 0.13))
    /// Behind a control: a field, a menu, a plain button.
    static let soft = dynamic(light: hex(0x222222, 0.045), dark: hex(0xF8F8F6, 0.055))
    static let hover = dynamic(light: hex(0x222222, 0.08), dark: hex(0xF8F8F6, 0.10))
    /// The panel's highlighted row, under white text.
    static let selection = dynamic(light: hex(0x315CE8), dark: hex(0x3662ED))
    /// A selected line of a list: Kanif's blue, light enough for its text and its switch to stay as they are.
    static let rowSelection = dynamic(light: hex(0x345FE9, 0.13), dark: hex(0x6E8CFF, 0.24))
    /// Blue text and pictograms on the background: what can be changed.
    static let accent = dynamic(light: hex(0x3057D9), dark: hex(0xA5BAFF))
    /// The main button, switches and progress.
    static let blue = hex(0x345FE9)
    static let error = dynamic(light: hex(0xC24021), dark: hex(0xFF8468))
    /// The chosen tab, on its soft track.
    static let chosenTab = dynamic(light: hex(0xFFFFFF), dark: hex(0x50535A))
    static let record = hex(0xF44742)

    static var bodyColor: Color { Color(nsColor: body) }
    static var inkColor: Color { Color(nsColor: ink) }
    static var secondaryColor: Color { Color(nsColor: secondaryInk) }
    static var lineColor: Color { Color(nsColor: line) }
    static var softColor: Color { Color(nsColor: soft) }
    static var hoverColor: Color { Color(nsColor: hover) }
    static var selectionColor: Color { Color(nsColor: selection) }
    static var rowSelectionColor: Color { Color(nsColor: rowSelection) }
    static var accentColor: Color { Color(nsColor: accent) }
    static var blueColor: Color { Color(nsColor: blue) }
    static var errorColor: Color { Color(nsColor: error) }

    /// Three springs only: the bigger what moves, the slower (from Fluid Functionalism).
    static let fast = Animation.spring(duration: 0.08, bounce: 0)
    static let moderate = Animation.spring(duration: 0.16, bounce: 0)
    static let slow = Animation.spring(slowSpring)
    /// `slow` as numbers, for what AppKit draws itself frame by frame (the selection's highlight).
    static let slowSpring = Spring(duration: 0.24, bounce: 0.12)
    /// The panel taking its new size (tools ⇄ settings): soft, a little past the end, then settled.
    static let panelSpring = (duration: 0.42, bounce: 0.25)
    /// The panel closing: the opening backwards (the content and the frame back into the arrow),
    /// quicker, ease-in. Shorter than `clearOfScreen`: never in the picture.
    static let panelClosing: TimeInterval = 0.15

    // What a tool waits for before it looks at the screen, the same for every tool.

    /// The panel closed by a tool, or a Kanif window put away, before the screen is frozen or a
    /// selection drawn over it: the panel's quick close and a margin.
    static let clearOfScreen = Duration.milliseconds(Int(panelClosing * 1000) + 30)
    /// Kanif's selection gone from the screen before macOS takes a picture (`screencapture`).
    static let selectorGone = Duration.milliseconds(120)
    /// An app brought to the front (the one chosen, or the one in front before) before its window is
    /// taken, recorded or scrolled.
    static let appInFront = Duration.milliseconds(300)
    /// The menu of a value: the panel's spring, quicker since it is smaller, its lines' fade, and its
    /// closing a third quicker than its opening.
    static let menuSpring = (duration: 0.3, bounce: 0.25, fade: 0.1, closing: 0.7)

    /// A symbol's filled form when SF Symbols has one (gearshape → gearshape.fill): the sign that
    /// what it opens is showing.
    static func filled(_ symbol: String) -> String {
        NSImage(systemSymbolName: symbol + ".fill", accessibilityDescription: nil) != nil ? symbol + ".fill" : symbol
    }

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    private static func hex(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: alpha)
    }

    /// Gives a window Kanif's background up to its title; the content draws the line under it.
    static func style(_ window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = body
        window.titleVisibility = .visible
        window.toolbarStyle = .unifiedCompact
    }
}

/// Applies KanifUI.style to the SwiftUI window that hosts it.
struct KanifWindowStyle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window { KanifUI.style(window) } }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

extension View {
    /// Kanif's text colour and its blue, for everything inside that doesn't set its own.
    func kanifInk() -> some View {
        foregroundStyle(KanifUI.inkColor).tint(KanifUI.blueColor)
    }
}

// MARK: - Zones of a window

/// The zone under the title: the line under the title, then a field or the menus that set the
/// work, and a line below when asked. While the settings show it holds nothing: they take the
/// whole window under the title. It follows the window's PageSwap (see BandStage).
struct HeadStrip<Content: View>: View {
    /// Given by the window's PageSwap: whether the zone is empty, and its fade.
    var stage = BandStage()
    var lineBelow = true
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1)
            if !stage.empty {
                VStack(spacing: 0) {
                    content
                        .padding(.horizontal, KanifUI.Space.margin)
                        .padding(.vertical, KanifUI.Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if lineBelow { KanifUI.lineColor.frame(height: 1) }
                }
                .opacity(stage.visible ? 1 : 0)
                .transition(.identity) // it has faded out already: the zone only closes up
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .clipped()
    }
}

/// The zone under the title as the window's PageSwap drives it, so that it changes with the pages
/// and at the same moments: its field fades out with the page, the zone closes up (or opens) as
/// the window takes the next page's height, in the same move and with the same curve, and what
/// it shows fades in with the next page.
struct BandStage: Equatable {
    /// Nothing in the zone (the settings show): only the line under the title.
    var empty = false
    var visible = true
}

// MARK: - Controls

/// A button: blue for what the window is for, a soft gray for the others. Pressing it darkens it.
/// Unavailable, it loses its fill and keeps a line around a gray name, as easy to read as any
/// secondary text: never a paler version of itself.
struct KanifButtonStyle: ButtonStyle {
    var prominent = true
    var minWidth: CGFloat? = nil
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label
            .font(.system(size: KanifUI.Size.secondary, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(!enabled ? KanifUI.secondaryColor : prominent ? Color.white : KanifUI.inkColor)
            .padding(.horizontal, KanifUI.Space.m)
            .frame(minWidth: minWidth, minHeight: 26)
            .background(shape.fill(!enabled ? .clear : prominent ? KanifUI.blueColor : KanifUI.softColor))
            .overlay { if !enabled { shape.strokeBorder(KanifUI.lineColor, lineWidth: 1) } }
            .overlay(shape.fill(Color.black.opacity(configuration.isPressed ? 0.12 : 0)))
            .contentShape(shape)
            .animation(.easeOut(duration: configuration.isPressed ? 0.05 : 0.18), value: configuration.isPressed)
    }
}

/// A small pictogram button: grayed until the pointer is on it. `selected`: what it opened is
/// showing (the gear, on the settings): its filled form, Kanif's blue in light and dark alike,
/// on a soft tile; a click closes it again.
struct SymbolButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = KanifUI.Glyph.regular
    var selected = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: selected ? KanifUI.filled(symbol) : symbol)
                .font(.system(size: size, weight: .light))
                .foregroundStyle(selected ? KanifUI.blueColor : hovering ? KanifUI.inkColor : KanifUI.secondaryColor)
                .frame(width: 24, height: 24)
                .background { if selected { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(KanifUI.softColor) } }
                .contentShape(Rectangle())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: hovering)
    }
}

/// The tabs of a window: a soft track, the chosen one on its own tile. As macOS's own: a click
/// doesn't take the keyboard (no focus ring); with keyboard navigation on (System Settings ›
/// Keyboard), Tab reaches the track and the arrow keys move between the tabs.
struct SegmentTabs<Tab: Hashable>: View {
    /// How the tabs look; they behave the same (a click, ← → with keyboard navigation on).
    enum Style {
        /// On a soft track, the chosen one on its own tile: a window's tabs.
        case segments
        /// Words side by side, the chosen one blue: what Color's bands in the Studio show.
        case words
    }

    let tabs: [Tab]
    let selection: Tab
    let title: (Tab) -> String
    var style: Style = .segments
    var help: ((Tab) -> String)? = nil
    let select: (Tab) -> Void

    var body: some View {
        switch style {
        case .segments: segments.keys(move)
        case .words: words.keys(move)
        }
    }

    private var words: some View {
        HStack(spacing: KanifUI.Space.xl) {
            ForEach(tabs, id: \.self) { tab in
                let chosen = tab == selection
                Button { select(tab) } label: {
                    // As wide as its semibold self, so that the words don't move when one is chosen.
                    Text(title(tab))
                        .font(.system(size: KanifUI.Size.secondary, weight: .semibold)).hidden()
                        .overlay {
                            Text(title(tab))
                                .font(.system(size: KanifUI.Size.secondary, weight: chosen ? .semibold : .medium))
                                .foregroundStyle(chosen ? KanifUI.accentColor : KanifUI.secondaryColor)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help(help?(tab) ?? "")
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .fixedSize() // a tab's name is never cut
    }

    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { tab in
                let chosen = tab == selection
                Button { select(tab) } label: {
                    Text(title(tab))
                        .font(.system(size: KanifUI.Size.secondary, weight: .medium))
                        .lineLimit(1)
                        .foregroundStyle(chosen ? KanifUI.inkColor : KanifUI.secondaryColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background {
                            if chosen {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(nsColor: KanifUI.chosenTab))
                                    .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(KanifUI.Space.xxs)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(KanifUI.softColor))
    }

    private func move(_ step: Int) -> KeyPress.Result {
        guard let index = tabs.firstIndex(of: selection), tabs.indices.contains(index + step) else { return .ignored }
        select(tabs[index + step])
        return .handled
    }
}

private extension View {
    /// Reached with Tab when keyboard navigation is on (a click doesn't take the keyboard), ← → move.
    func keys(_ move: @escaping (Int) -> KeyPress.Result) -> some View {
        focusable(interactions: .activate)
            .onKeyPress(.leftArrow) { move(-1) }
            .onKeyPress(.rightArrow) { move(1) }
    }
}

/// A value that opens its choices: blue text and two chevrons, at the right of its setting.
struct ValuePicker<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @Environment(\.isEnabled) private var enabled

    init(_ label: String, selection: Binding<Value>, options: [Value], title: @escaping (Value) -> String) {
        self.label = label
        _selection = selection
        self.options = options
        self.title = title
    }

    var body: some View {
        if enabled {
            MenuValue(label: label, text: title(selection)) { MenuLine.choices(options, $selection, title: title) }
        } else {
            UnavailableValue(text: title(selection)).accessibilityLabel(label)
        }
    }
}

/// The value of a setting that doesn't apply right now: its text alone, gray and readable. macOS
/// would draw its menu or its switch in a pale ghost of itself.
struct UnavailableValue: View {
    let text: String

    var body: some View {
        Text(text).font(.system(size: KanifUI.Size.body)).foregroundStyle(KanifUI.secondaryColor).lineLimit(1)
    }
}

/// How a value that opens a menu looks, the same everywhere: blue text and two chevrons, what goes with
/// it in gray before it; under the pointer, or its menu open, white on a blue tile, as a row of the
/// panel or of the menu. `MenuValue` is the one to use; alone, for a value whose target is larger than
/// it (a row of the panel).
struct ValueLabel: View {
    let text: String
    /// Before the value: its name, when nothing else says it, or a pictogram.
    var lead: String? = nil
    var symbol: String? = nil
    var size = KanifUI.Size.body
    /// A value with nothing to choose from: plain gray text.
    var opens = true
    var lit = false
    /// The row it is in is blue.
    var onBlue = false

    /// How far the tile goes around the text: 26 pt high, a button's height, around a setting's value.
    static func tile(_ size: CGFloat) -> CGSize {
        CGSize(width: 7, height: size == KanifUI.Size.body ? 4 : size == KanifUI.Size.small ? 3 : 5)
    }

    var body: some View {
        let white = lit || onBlue
        HStack(spacing: KanifUI.Space.xs) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: KanifUI.Glyph.small, weight: .light))
                    .foregroundStyle(white ? Color.white : KanifUI.secondaryColor)
            }
            if let lead { Text(lead).foregroundStyle(white ? Color.white : KanifUI.secondaryColor).fixedSize() }
            Text(text).lineLimit(1).truncationMode(.middle)
            if opens {
                Image(systemName: "chevron.up.chevron.down").font(.system(size: KanifUI.Glyph.tiny, weight: .regular))
                    .padding(.leading, size == KanifUI.Size.body ? KanifUI.Space.xs : 0)
            }
        }
        .font(.system(size: size, weight: size == KanifUI.Size.body ? .regular : .medium).monospacedDigit())
        .foregroundStyle(white ? Color.white : opens ? KanifUI.accentColor : KanifUI.secondaryColor)
        .background {
            // Around the text, which keeps its place: the tile goes into the margins.
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(lit ? KanifUI.selectionColor : .clear)
                .padding(.horizontal, -Self.tile(size).width).padding(.vertical, -Self.tile(size).height)
        }
        .contentShape(Rectangle())
    }
}

/// A value that opens Kanif's menu (KanifMenu): every one in Kanif but those of the panel's rows.
struct MenuValue: View {
    /// What it sets, for VoiceOver.
    let label: String
    let text: String
    var lead: String? = nil
    var symbol: String? = nil
    var size = KanifUI.Size.body
    var edge = KanifMenu.Edge.trailing
    var help = ""
    let lines: () -> [MenuLine]
    @State private var over = false
    @State private var open = false

    var body: some View {
        ValueLabel(text: text, lead: lead, symbol: symbol, size: size, lit: over || open)
            .opensMenu(label, value: text, edge: edge, help: help, around: ValueLabel.tile(size), inset: ValueLabel.tile(size).width,
                       hover: { over = $0 }, opened: { open = $0 }, lines: lines)
    }
}

extension View {
    /// What a field says while it is empty, for a TextField without a prompt. macOS draws its own
    /// prompts too pale to read (1.8:1 on white), whatever colour they are given.
    func placeholder(_ text: String, shown: Bool) -> some View {
        overlay(alignment: .leading) {
            if shown {
                Text(text).foregroundStyle(KanifUI.secondaryColor).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    /// An on/off setting, or the state of an on/off tool: Kanif's one switch. `onBlue`: in a line
    /// lit blue (`litRow`), it turns light.
    func kanifSwitch(onBlue: Bool = false) -> some View {
        toggleStyle(KanifSwitchStyle(tint: onBlue ? Color.white.opacity(0.35) : KanifUI.blueColor))
    }

    /// A line of a list that lights up under the pointer or the arrow keys, the panel's tools and
    /// the menus' choices alike: 34 pt, its content `Space.m` from its edge, white on the blue
    /// highlight. The one look of both.
    func litRow(_ lit: Bool, height: CGFloat = KanifUI.Space.row) -> some View {
        foregroundStyle(lit ? Color.white : KanifUI.inkColor)
            .padding(.horizontal, KanifUI.Space.m)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(lit ? KanifUI.selectionColor : .clear))
    }
}

/// macOS's mini switch, drawn by Kanif: macOS grays its own in a window that doesn't have the
/// keyboard, as a value's menu (KanifMenu), and on then looks like off.
private struct KanifSwitchStyle: ToggleStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule().fill(configuration.isOn ? tint : Color(nsColor: KanifUI.switchTrack))
                .frame(width: KanifUI.switchSize.width, height: KanifUI.switchSize.height)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(1.2).shadow(color: .black.opacity(0.22), radius: 0.8, y: 0.4)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(KanifUI.moderate, value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

// MARK: - Settings

/// A setting: its name (and what it does) on the left, its control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let control: Control
    /// A setting that doesn't apply right now: its name turns gray, and stays readable.
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: KanifUI.Space.m) {
                Text(title).font(.system(size: KanifUI.Size.body)).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(enabled ? KanifUI.inkColor : KanifUI.secondaryColor)
                Spacer(minLength: KanifUI.Space.s)
                control
            }
            .frame(minHeight: KanifUI.Space.row)
            if let detail {
                Text(detail)
                    .font(.system(size: KanifUI.Size.secondary))
                    .lineSpacing(KanifUI.Space.line)
                    .foregroundStyle(KanifUI.secondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.trailing, KanifUI.Space.xl)
                    .padding(.bottom, KanifUI.Space.s)
            }
        }
        .padding(.horizontal, KanifUI.Space.margin)
    }
}

/// An on/off setting.
struct SwitchRow: View {
    let title: String
    var detail: String? = nil
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var enabled

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        SettingRow(title, detail: detail) {
            if enabled {
                Toggle(title, isOn: $isOn).kanifSwitch()
            } else {
                UnavailableValue(text: isOn ? "On" : "Off").accessibilityLabel(title)
            }
        }
    }
}

/// A hairline between groups, inside the margins.
struct RowDivider: View {
    var spacing: CGFloat = KanifUI.Space.s
    /// From the edges: the margins in a page; the menu's own inset in a menu.
    var inset: CGFloat = KanifUI.Space.margin

    var body: some View {
        KanifUI.lineColor.frame(height: 1).padding(.horizontal, inset).padding(.vertical, spacing)
    }
}

/// The title of a group of settings rows.
struct SettingSection: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: KanifUI.Size.caption, weight: .medium))
            .foregroundStyle(KanifUI.secondaryColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.top, KanifUI.Space.xs)
            .padding(.bottom, KanifUI.Space.xxs)
    }
}

/// Pages of the same height, one at a time: the window doesn't move between them.
struct SameHeightPages<Page: Hashable, Content: View>: View {
    let pages: [Page]
    let showing: Page
    @ViewBuilder let content: (Page) -> Content

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(pages, id: \.self) { page in
                let current = page == showing
                VStack(spacing: 0) { content(page) }
                    .opacity(current ? 1 : 0)
                    .allowsHitTesting(current)
                    .disabled(!current)
                    .accessibilityHidden(!current)
            }
        }
    }
}

// MARK: - Pages

/// Pages that take turns in the same place of a window (a window's content and its settings, the
/// panel's categories), in three steps, each started by the real end of the one before: the page
/// on screen fades out where it stands; then the window goes to the height of the next page in a
/// single native animation (see WindowFit), the head's band closing up or opening with it; then,
/// the window there, the next page fades in. No timer guesses when a step ends. Every page stays
/// built, the hidden ones invisible and out of reach: nothing is built mid-change, and the height
/// to go to is known in advance, whatever it is. A change made while the window is away
/// (`animated` false) is at once; with Reduce Motion the height changes at once.
struct PageSwap<ID: Hashable, Page: View>: View {
    let showing: ID
    let pages: [ID]
    let animated: Bool
    /// The head's band, which changes with the pages (see BandStage), and the pages that leave it empty.
    let band: Binding<BandStage>?
    let bandEmpty: (ID) -> Bool
    let page: (ID) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowFit) private var windowFit
    /// The page on screen, which follows `showing` once the old page has faded out.
    @State private var onScreen: ID
    @State private var visible = true
    /// Each page's size: the panel's pages differ in width too (the tools, the settings).
    @State private var sizes: [ID: CGSize] = [:]
    /// Counts the changes asked for: the steps of a change overtaken by a newer one don't run.
    @State private var change = 0

    init(showing: ID, pages: [ID], animated: Bool = true,
         band: Binding<BandStage>? = nil, bandEmpty: @escaping (ID) -> Bool = { _ in false },
         @ViewBuilder page: @escaping (ID) -> Page) {
        self.showing = showing
        self.pages = pages
        self.animated = animated
        self.band = band
        self.bandEmpty = bandEmpty
        self.page = page
        _onScreen = State(initialValue: showing)
    }

    /// The page on screen, or the one asked for if that page has gone (a category emptied).
    private var displayed: ID? {
        if pages.contains(onScreen) { return onScreen }
        return pages.contains(showing) ? showing : pages.first
    }

    var body: some View {
        let displayed = displayed
        PageStack(shown: displayed.flatMap { pages.firstIndex(of: $0) } ?? 0) {
            ForEach(pages, id: \.self) { id in
                let current = id == displayed
                VStack(spacing: 0) { page(id) }
                    .opacity(current && visible ? 1 : 0)
                    .allowsHitTesting(current)
                    .disabled(!current)
                    .accessibilityHidden(!current)
                    .environment(\.pageOnScreen, current)
                    .onGeometryChange(for: CGSize.self, of: { $0.size }) { sizes[id] = $0 }
            }
        }
        .clipped()
        .onChange(of: showing) { _, new in swap(to: new) }
        .onAppear {
            if let band, let displayed { band.wrappedValue = BandStage(empty: bandEmpty(displayed)) }
        }
    }

    private func swap(to new: ID) {
        change += 1
        let current = change
        guard animated else {
            onScreen = new
            visible = true
            band?.wrappedValue = BandStage(empty: bandEmpty(new))
            return
        }
        let old = displayed ?? new
        guard new != old else {
            // Asked for again mid-change: the page comes back.
            fadeIn()
            return
        }
        // The band changes only when it empties or fills (between two tabs, it stays).
        let bandChanges = band.map { $0.wrappedValue.empty != bandEmpty(new) } ?? false
        // 1. The page on screen fades out, with the band's tabs or field if they are leaving; the
        // window keeps its size. (Already out, mid-change: the next step comes at once.)
        withAnimation(.easeOut(duration: PageSwapTiming.fadeOut)) {
            visible = false
            if bandChanges { band?.wrappedValue.visible = false }
        } completion: {
            if change == current { resize(from: old, to: new, bandChanges: bandChanges) }
        }
    }

    /// 2. The next page takes its place unseen, and the window goes to its height in one move. The
    /// band closes up (or opens) in that same move, with the same curve. 3. Once the window is
    /// there, the next page fades in.
    private func resize(from old: ID, to new: ID, bandChanges: Bool) {
        let current = change
        let before = sizes[old] ?? .zero, after = sizes[new] ?? .zero
        let sizeChanges = abs(after.height - before.height) >= 1 || abs(after.width - before.width) >= 1 || bandChanges
        guard let windowFit, sizeChanges, !reduceMotion else {
            if bandChanges { band?.wrappedValue.empty = bandEmpty(new) }
            onScreen = new
            fadeIn()
            return
        }
        windowFit.animateNextChange(over: PageSwapTiming.resize) {
            if change == current { fadeIn() }
        }
        withAnimation(.easeInOut(duration: PageSwapTiming.resize)) {
            if bandChanges { band?.wrappedValue.empty = bandEmpty(new) }
            onScreen = new
        } completion: {
            // The window's own move ends the change; if the height came out the same in the end,
            // there was none, and the change ends here.
            if change == current { windowFit.settle() }
        }
    }

    private func fadeIn() {
        withAnimation(.easeOut(duration: PageSwapTiming.fadeIn)) {
            visible = true
            band?.wrappedValue.visible = true
        }
    }
}

enum PageSwapTiming {
    static let fadeOut = 0.12
    static let resize = 0.25
    static let fadeIn = 0.18
}

/// The gear's swap between a window's content and its settings: a PageSwap of two pages. The
/// head's band (`band`, see HeadStrip) empties while the settings show.
struct SettingsSwap<Settings: View, Content: View>: View {
    let showing: Bool
    let animated: Bool
    let band: Binding<BandStage>?
    let settings: () -> Settings
    let content: () -> Content

    init(showing: Bool, animated: Bool = true, band: Binding<BandStage>? = nil,
         @ViewBuilder settings: @escaping () -> Settings, @ViewBuilder content: @escaping () -> Content) {
        self.showing = showing
        self.animated = animated
        self.band = band
        self.settings = settings
        self.content = content
    }

    var body: some View {
        PageSwap(showing: showing, pages: [true, false], animated: animated,
                 band: band, bandEmpty: { $0 }) { isSettings in
            if isSettings { settings() } else { content() }
        }
    }
}

/// As tall as its content up to `maxHeight`; past that, the content (a ScrollView) gets
/// `maxHeight` and scrolls. A ScrollView asked for its natural height answers with its content's,
/// so this is known in the same layout pass as everything around it: nothing to measure on
/// screen first, nothing to correct afterwards.
struct HeightCap: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let natural = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? natural.width, height: min(natural.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
    }
}

/// Pages one over the other, all at the top and at their own height; the stack takes the height
/// of the one shown. Measured in a single pass, so a window knows the new height at once.
private struct PageStack: Layout {
    let shown: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.indices.contains(shown) else { return .zero }
        let size = subviews[shown].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.width, height: size.height))
        }
    }
}

extension EnvironmentValues {
    /// False on the pages a PageSwap keeps hidden: work only such a page needs can wait for it.
    var pageOnScreen: Bool {
        get { self[PageOnScreenKey.self] }
        set { self[PageOnScreenKey.self] = newValue }
    }

    /// The window (or the menu bar panel) around the view, when it follows its content's size.
    var windowFit: WindowFit? {
        get { self[WindowFitKey.self] }
        set { self[WindowFitKey.self] = newValue }
    }
}

private struct PageOnScreenKey: EnvironmentKey { static let defaultValue = true }
private struct WindowFitKey: EnvironmentKey { static let defaultValue: WindowFit? = nil }

/// Keeps a window, or the menu bar panel, as big as its SwiftUI content. SwiftUI measures the
/// content and AppKit resizes: at once, or, when a PageSwap asks, in one move whose real end starts
/// the PageSwap's next step. A window: a single native animation, the top edge staying put, never
/// step by step (the window and its content would move apart for a frame, which shows as small
/// jumps). The panel (`MenuPanel`): its width and height in one spring, frame by frame, its
/// content faded out meanwhile, its background drawn with the frame.
///
/// The window has one owner, this. The panel takes its size as it opens (`panelWillOpen`), laid
/// out first, so it opens at its size, the first time included.
@MainActor
final class WindowFit: ObservableObject {
    private enum Host {
        case window(NSWindow)
        case panel(MenuPanel)
    }

    private var host: Host?
    /// The content's size, as SwiftUI last laid it out.
    private var size: CGSize?
    /// The content height an animation is taking the window to.
    private var heading: CGFloat?
    /// The content size the panel's spring is taking it to.
    private var panelHeading: CGSize?
    /// A PageSwap's request: the next change of height is animated over `duration`, then `done`.
    private var request: (duration: TimeInterval, done: () -> Void)?
    /// What runs once the window is at its height.
    private var whenThere: [() -> Void] = []
    /// Counts the moves: the end of one overtaken by a newer one is ignored.
    private var moves = 0
    private var scheduled = false
    /// True while the window moves to a new height: the content then lets the window be any
    /// height, pinned to its top. Fixed the rest of the time, so the window can't be resized by hand.
    @Published private(set) var flexible = false
    /// A window made in AppKit, sized from here once on screen: its content is always pinned to
    /// the top, so it never shifts while the window catches up with a change.
    @Published private(set) var ownsSize = false

    func attach(_ panel: MenuPanel) { host = .panel(panel) }

    /// Just before the panel opens: SwiftUI lays it out now (it reports its size on the spot, see
    /// contentChanged), and the panel opens at that size.
    func panelWillOpen() -> CGSize? {
        guard case .panel(let panel) = host else { return nil }
        panel.contentView?.layoutSubtreeIfNeeded()
        return size
    }

    /// The panel has closed, perhaps mid-spring: a move under way ends now.
    func panelClosed() {
        if heading != nil {
            moves += 1
            arrived()
        }
    }

    /// Follows the window once it is on screen, sized and placed as usual. A SwiftUI scene window
    /// keeps following its content by itself, except while `flexible`; the hosting view of a
    /// window made in AppKit (`ownWindow`) stops pinning it, and the size comes from here.
    func attach(_ window: NSWindow, ownWindow: Bool) {
        if case .window(let current) = host, current === window { return }
        guard window.isVisible else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self, weak window] in
                if let self, let window { self.attach(window, ownWindow: ownWindow) }
            }
            return
        }
        host = .window(window)
        guard ownWindow else {
            schedule()
            return
        }
        (window.contentView as? HostingSizing)?.sizingOptions = []
        window.contentMinSize = NSSize(width: 1, height: 1)
        window.contentMaxSize = NSSize(width: 100_000, height: 100_000)
        ownsSize = true
        schedule()
    }

    /// The content's own size, as SwiftUI lays it out.
    func contentChanged(to size: CGSize) {
        self.size = size
        schedule()
    }

    /// The next change of height is animated over `duration`; `done` runs once the window is there.
    func animateNextChange(over duration: TimeInterval, then done: @escaping () -> Void) {
        request = (duration, done)
        flexible = true
    }

    /// The PageSwap's own move has ended. A request that no change of height came to answer (the
    /// height came out the same) is done now; one under way is done at the end of its move.
    func settle() {
        guard let request else { return }
        self.request = nil
        whenThere.append(request.done)
        if heading == nil { arrived() }
    }

    /// Out of SwiftUI's layout pass: on the next turn of the run loop.
    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [self] in
            scheduled = false
            apply()
        }
    }

    private func apply() {
        guard let host, let size, size.height > 0 else { return }
        switch host {
        case .panel(let panel):
            // Closed: nothing to do, the size is taken as it opens.
            guard panel.isOpen else { return }
            // On whole points, as the panel lays itself out (see MenuPanel.frame).
            resize(panel, to: CGSize(width: (size.width / 2).rounded() * 2, height: size.height.rounded(.up)))
        case .window(let window):
            // The title bar and toolbar stay as they are; the rest takes the content's height.
            move(window, to: aligned(size.height, in: window), chrome: window.frame.height - window.contentLayoutRect.height)
        }
    }

    /// Takes the window to `height` of content under `chrome`, its top edge staying put: animated
    /// if a PageSwap asked for it, at once otherwise (which also stops a move under way).
    private func move(_ window: NSWindow, to height: CGFloat, chrome: CGFloat) {
        let now = heading ?? window.frame.height - chrome
        guard abs(height - now) >= 0.5 else { return }
        var frame = window.frame
        frame.origin.y = frame.maxY - (height + chrome)
        frame.size.height = height + chrome
        moves += 1
        let move = moves
        let wasMoving = heading != nil
        if let request {
            self.request = nil
            whenThere.append(request.done)
            heading = height
            NSAnimationContext.runAnimationGroup { context in
                context.duration = request.duration
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                context.allowsImplicitAnimation = true
                window.animator().setFrame(frame, display: true)
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    if let self, self.moves == move { self.arrived() }
                }
            }
        } else {
            if wasMoving {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0
                    window.animator().setFrame(frame, display: true)
                }
            } else {
                window.setFrame(frame, display: true)
            }
            arrived()
        }
    }

    /// The panel to a new size, width and height together: in one spring if a PageSwap asked for
    /// it, at once otherwise (which also stops a spring under way).
    private func resize(_ panel: MenuPanel, to target: CGSize) {
        let now = panelHeading ?? panel.contentSize
        guard abs(target.width - now.width) >= 0.5 || abs(target.height - now.height) >= 0.5 else { return }
        moves += 1
        let move = moves
        if let request {
            self.request = nil
            whenThere.append(request.done)
            heading = target.height
            panelHeading = target
            panel.spring(to: target) { [weak self] in
                if let self, self.moves == move { self.arrived() }
            }
        } else {
            panel.resize(to: target)
            arrived()
        }
    }

    private func arrived() {
        heading = nil
        panelHeading = nil
        if request == nil { flexible = false }
        let done = whenThere
        whenThere = []
        done.forEach { $0() }
    }

    /// On the screen's pixels, as SwiftUI lays out: no half pixel left for SwiftUI to correct later.
    private func aligned(_ height: CGFloat, in window: NSWindow) -> CGFloat {
        let scale = max(window.backingScaleFactor, 1)
        return (height * scale).rounded(.up) / scale
    }
}

/// Any NSHostingView, whatever its content's type: to take away its say over the window's size.
@MainActor
private protocol HostingSizing: AnyObject {
    var sizingOptions: NSHostingSizingOptions { get set }
}

extension NSHostingView: HostingSizing {}

extension View {
    /// The window this view fills takes the view's height and follows it (see WindowFit).
    /// `ownWindow`: a window made in AppKit around an NSHostingView, rather than a SwiftUI scene.
    func fitsWindow(ownWindow: Bool = false) -> some View { modifier(FitsWindow(ownWindow: ownWindow)) }
}

private struct FitsWindow: ViewModifier {
    let ownWindow: Bool
    @StateObject private var fit = WindowFit()

    /// The content lets the window be any height, pinned to its top.
    private var loose: Bool { fit.flexible || fit.ownsSize }

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { fit.contentChanged(to: $0) }
            // Pinned to the top while the window animates to a new height, white below meanwhile.
            .frame(minHeight: loose ? 0 : nil, maxHeight: loose ? .infinity : nil, alignment: .top)
            .background(KanifUI.bodyColor, ignoresSafeAreaEdges: [])
            .background(WindowReader { fit.attach($0, ownWindow: ownWindow) })
            .environment(\.windowFit, fit)
    }
}

/// Hands over the window a view is in, as soon as it is in one.
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow) -> Void

    func makeNSView(context: Context) -> ReaderView { ReaderView(found: found) }
    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        let found: (NSWindow) -> Void

        init(found: @escaping (NSWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { found(window) }
        }
    }
}
// MARK: - Job row

enum JobTone { case normal, done, failed }

/// The rows of a list of files at work, a hairline between them.
struct JobList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { RowDivider(spacing: 0) }
                row(item).padding(.horizontal, KanifUI.Space.margin)
            }
        }
    }
}

/// One file at work: thumbnail, name, one status line with its progress, and its action on the
/// right, always in sight. Shared by every file tool.
struct JobRowView<Thumbnail: View, Action: View>: View {
    let title: String
    let status: String
    var tone: JobTone = .normal
    /// 0…1, or nil for no line. Use `indeterminate` while the length is unknown.
    var progress: Double? = nil
    var indeterminate = false
    /// Waiting, failed or canceled: the picture steps back.
    var dimmed = false
    var thumbnailSize = CGSize(width: 55, height: 36)
    var titleWeight: Font.Weight = .medium
    @ViewBuilder let thumbnail: Thumbnail
    @ViewBuilder let action: Action

    var body: some View {
        HStack(spacing: KanifUI.Space.m) {
            thumbnail
                .frame(width: thumbnailSize.width, height: thumbnailSize.height)
                .background(KanifUI.softColor)
                .opacity(dimmed ? 0.55 : 1)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            VStack(alignment: .leading, spacing: KanifUI.Space.xs) {
                Text(title)
                    .font(.system(size: KanifUI.Size.body, weight: titleWeight))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(title)
                statusLine
            }
            Spacer(minLength: 0)
            action
        }
        .frame(minHeight: 56)
    }

    @ViewBuilder private var statusLine: some View {
        HStack(spacing: KanifUI.Space.s) {
            switch tone {
            case .done:
                Image(systemName: "checkmark").font(.system(size: KanifUI.Glyph.tiny, weight: .semibold)).foregroundStyle(KanifUI.accentColor)
                Text(status).foregroundStyle(KanifUI.secondaryColor)
            case .failed:
                // What went wrong is read whole: two lines if it takes them.
                Text(status).foregroundStyle(KanifUI.errorColor).lineLimit(2).truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true).help(status)
            case .normal:
                if let progress, !indeterminate {
                    // Rolling digits (Magic UI's number ticker, in SwiftUI).
                    Text("\(Int((progress * 100).rounded()))%")
                        .foregroundStyle(KanifUI.secondaryColor)
                        .frame(minWidth: 36, alignment: .leading)
                        .contentTransition(.numericText(value: progress))
                        .animation(KanifUI.moderate, value: progress)
                    ProgressLine(value: progress)
                } else if indeterminate {
                    Text(status).foregroundStyle(KanifUI.secondaryColor).layoutPriority(1)
                    IndeterminateLine()
                } else {
                    Text(status).foregroundStyle(KanifUI.secondaryColor)
                }
            }
        }
        .font(.system(size: KanifUI.Size.secondary).monospacedDigit())
        .lineLimit(1)
        .truncationMode(.middle)
    }
}

struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(KanifUI.lineColor)
                Capsule().fill(KanifUI.blueColor).frame(width: max(4, geometry.size.width * min(max(value, 0), 1)))
                    .animation(.linear(duration: 0.16), value: value)
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int(value * 100)) %")
    }
}

/// A short segment sweeping the line while the length of the work is unknown.
struct IndeterminateLine: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: reduceMotion)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(KanifUI.lineColor)
                    Capsule().fill(KanifUI.blueColor).frame(width: width * 0.3)
                        .offset(x: reduceMotion ? 0 : (width * 1.3) * phase - width * 0.3)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 4)
    }
}

// MARK: - Footer, empty state

/// The bottom of a page or a window, the same everywhere (the settings, the QR codes, the file tools,
/// signing in): a hairline inside the margins, then what to know on the left, in secondary text,
/// and what to do on the right, buttons. It ends the page: nothing comes under it.
struct Footer<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(spacing: 0) {
            KanifUI.lineColor.frame(height: 1).padding(.horizontal, KanifUI.Space.margin)
            HStack(spacing: KanifUI.Space.s) {
                leading
                    .font(.system(size: KanifUI.Size.secondary, weight: .medium))
                    .foregroundStyle(KanifUI.secondaryColor)
                Spacer(minLength: KanifUI.Space.s)
                trailing
            }
            .frame(minHeight: 26) // a button's height (KanifButtonStyle)
            .padding(.horizontal, KanifUI.Space.margin)
            .padding(.vertical, KanifUI.Space.m)
        }
        // A hairline's room above it, as between groups (RowDivider).
        .padding(.top, KanifUI.Space.s)
    }
}

extension Footer where Leading == EmptyView {
    init(@ViewBuilder trailing: () -> Trailing) {
        self.init(leading: { EmptyView() }, trailing: trailing)
    }
}

/// The footer of a file tool: where the results go (a click opens it), and the one cleanup action.
struct FolderLine: View {
    let text: String
    /// nil: nowhere in particular (next to each original).
    let folder: URL?
    var clearTitle: String? = nil
    var clear: () -> Void = {}

    var body: some View {
        Footer {
            Button { if let folder { NSWorkspace.shared.open(folder) } } label: {
                HStack(spacing: KanifUI.Space.s) {
                    Image(systemName: "folder").font(.system(size: KanifUI.Glyph.small, weight: .light))
                    Text(text).lineLimit(1).truncationMode(.middle).monospacedDigit()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(folder != nil)
            .help(folder.map { "Show \($0.path) in the Finder" } ?? "")
        } trailing: {
            if let clearTitle {
                Button(clearTitle, action: clear).buttonStyle(KanifButtonStyle(prominent: false))
            }
        }
    }
}

/// Where files are dropped when there is nothing yet: a pictogram, what to do, and a way to do it
/// without dragging. Turns blue while something is dragged over the window.
struct DropZone<Extra: View>: View {
    let symbol: String
    let title: String
    var message: String? = nil
    var targeted = false
    /// The soft frame around it (a window made only for a list of links does without).
    var framed = true
    var height: CGFloat = 222
    var tint: Color? = nil
    @ViewBuilder let extra: Extra

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: KanifUI.Space.s) {
            Image(systemName: symbol)
                .font(.system(size: framed ? KanifUI.Glyph.large : KanifUI.Glyph.medium, weight: .light))
                .foregroundStyle(targeted ? KanifUI.accentColor : tint ?? KanifUI.secondaryColor)
                .padding(.bottom, KanifUI.Space.s)
            Text(title)
                .font(.system(size: KanifUI.Size.body, weight: framed ? .semibold : .medium))
                .foregroundStyle(framed ? KanifUI.inkColor : KanifUI.secondaryColor)
            if let message {
                Text(message)
                    .font(.system(size: KanifUI.Size.secondary))
                    .lineSpacing(KanifUI.Space.line)
                    .foregroundStyle(KanifUI.secondaryColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 280)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(shape.fill(targeted ? .clear : framed ? KanifUI.softColor : .clear))
        .overlay(DropFrame().opacity(targeted ? 1 : 0))
        .animation(KanifUI.moderate, value: targeted)
    }
}

/// What says « drop it here » while something is dragged over Kanif: a dashed blue frame on a
/// blue tint, 10 pt corners. The empty drop zone's, and over a list or a picture already there
/// (`dropHighlight`): one look wherever a window takes drops.
struct DropFrame: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        shape.strokeBorder(KanifUI.blueColor, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .background(shape.fill(KanifUI.blueColor.opacity(0.10)))
    }
}

extension View {
    /// The drop frame over this, `inset` from its edges, while something is dragged over it.
    func dropHighlight(_ targeted: Bool, inset: CGFloat = KanifUI.Space.s) -> some View {
        overlay {
            DropFrame()
                .padding(inset)
                .opacity(targeted ? 1 : 0)
                .allowsHitTesting(false)
                .animation(KanifUI.moderate, value: targeted)
        }
    }
}

/// A body that grows with its content up to a height, then scrolls. Its height comes out of the
/// same layout pass as its content (see HeightCap): right as the window opens, and in step with
/// the content when it changes.
struct CappedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.pageOnScreen) private var onScreen

    var body: some View {
        HeightCap(maxHeight: maxHeight) {
            ScrollView(.vertical) { content }
                .scrollIndicators(.visible) // a scroll bar as soon as there is more than fits
                .scrollIndicatorsFlash(onAppear: true)
                .scrollIndicatorsFlash(trigger: onScreen)
        }
    }
}

// MARK: - Reordering

/// A list the pointer reorders, its rows all of one height, as in macOS's own lists, and whose rows
/// are selected as in the Finder: a click takes one, ⌘-click adds or removes one, ⇧-click extends
/// from the last one clicked (a selected row, in Kanif's light blue, keeps its text and its
/// controls as they are). A row taken by its handle (`reorderHandle`: its name, never its controls)
/// lifts a little and follows the pointer, with the other selected rows gathered under it; the
/// others make room, with Kanif's spring; near the top or the bottom edge the list scrolls by
/// itself; released, the rows land in their place, still selected, and `move` gets them, in their
/// order, with where they go among the others. Past `maxHeight` it scrolls, as CappedScroll. No
/// arrows on the screen: VoiceOver moves a row with its actions (Move to Top, Move Up, Move Down,
/// Move to Bottom). Settings › Tools (Custom) uses it; the Studio's palette uses ReorderStrip.
struct ReorderList<Row: View>: View {
    let ids: [String]
    @Binding var selection: Set<String>
    let maxHeight: CGFloat
    var rowHeight: CGFloat
    /// Room under the last row.
    var bottomPadding: CGFloat
    /// Where a row's tile (selected, lifted) stops on each side: the rows' own margins.
    var inset: CGFloat
    /// Rows released elsewhere, in their order, and where they go among the others.
    let move: ([String], Int) -> Void
    let row: (String) -> Row
    @StateObject private var state = ReorderState()

    init(ids: [String], selection: Binding<Set<String>>, maxHeight: CGFloat, rowHeight: CGFloat = KanifUI.Space.row,
         bottomPadding: CGFloat = 0, inset: CGFloat = KanifUI.Space.margin - KanifUI.Space.m,
         move: @escaping ([String], Int) -> Void, @ViewBuilder row: @escaping (String) -> Row) {
        self.ids = ids
        _selection = selection
        self.maxHeight = maxHeight
        self.rowHeight = rowHeight
        self.bottomPadding = bottomPadding
        self.inset = inset
        self.move = move
        self.row = row
    }

    var body: some View {
        let _ = state.configure(ids: ids, pitch: rowHeight, selection: $selection, move: move, activate: { _ in })
        CappedScroll(maxHeight: maxHeight) {
            VStack(spacing: 0) {
                ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                    // Lifted rows make one block: the last one casts its shadow, the ones above cover its top.
                    let place = state.lifted.firstIndex(of: id)
                    let lifted = place != nil
                    let shadow = place == state.lifted.count - 1
                    let selected = selection.contains(id)
                    row(id)
                        .background {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(KanifUI.bodyColor)
                                    .shadow(color: .black.opacity(shadow ? 0.16 : 0), radius: shadow ? 8 : 0, y: shadow ? 3 : 0)
                                    .opacity(lifted ? 1 : 0)
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(KanifUI.rowSelectionColor)
                                    .opacity(selected ? 1 : 0)
                                    .animation(KanifUI.fast, value: selected)
                            }
                            .padding(.horizontal, inset)
                        }
                        .scaleEffect(lifted ? 1.015 : 1)
                        .offset(y: state.offset(of: id, at: index))
                        .zIndex(place.map { 2 - Double($0) / 100 } ?? (state.isMoving(id) ? 1 : 0))
                        .environment(\.reorderPosition, ReorderPosition(index: index, count: ids.count))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.bottom, bottomPadding)
            .background(ScrollViewFinder { state.scrollView = $0 })
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(ReorderState.space)).minY }) { state.contentMoved(to: $0) }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { state.viewportHeight = $0 }
        .coordinateSpace(.named(ReorderState.space))
        .environment(\.reorderState, state)
    }
}

/// ReorderList across: items side by side, sharing the width, without scrolling (the Studio's
/// palette). The same clicks, selection and drag, or one item at a time (`single`); the item held
/// lifts with its own shadow (an item draws its own selected look). `activate` gets the item pressed.
struct ReorderStrip<Item: View>: View {
    let ids: [String]
    @Binding var selection: Set<String>
    /// One item at a time (the Color Studio's palette): a press chooses it alone, ⌘ and ⇧ do
    /// nothing more, a drag takes the held item alone.
    var single = false
    let move: ([String], Int) -> Void
    let activate: (String) -> Void
    let item: (String) -> Item
    @StateObject private var state = ReorderState()
    @State private var width: CGFloat = 0

    init(ids: [String], selection: Binding<Set<String>>, single: Bool = false, move: @escaping ([String], Int) -> Void,
         activate: @escaping (String) -> Void = { _ in }, @ViewBuilder item: @escaping (String) -> Item) {
        self.ids = ids
        _selection = selection
        self.single = single
        self.move = move
        self.activate = activate
        self.item = item
    }

    var body: some View {
        let pitch = ids.isEmpty ? 1 : max(width / CGFloat(ids.count), 1)
        let _ = state.configure(ids: ids, pitch: pitch, single: single, selection: $selection, move: move, activate: activate)
        HStack(spacing: 0) {
            ForEach(Array(ids.enumerated()), id: \.element) { index, id in
                let lifted = state.lifted.contains(id)
                item(id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .shadow(color: .black.opacity(lifted ? 0.22 : 0), radius: lifted ? 8 : 0, y: lifted ? 3 : 0)
                    .scaleEffect(lifted ? 1.03 : 1)
                    .offset(x: state.offset(of: id, at: index))
                    .zIndex(lifted ? 2 : state.isMoving(id) ? 1 : 0)
                    .environment(\.reorderPosition, ReorderPosition(index: index, count: ids.count))
                    .environment(\.reorderLifted, lifted)
                    .accessibilityAddTraits(selection.contains(id) ? .isSelected : [])
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .coordinateSpace(.named(ReorderState.space))
        .environment(\.reorderState, state)
        .environment(\.reorderAxis, .horizontal)
    }
}

extension View {
    /// What a ReorderList's row is clicked and taken by: its name, never its controls. nil: the row
    /// neither moves nor is selected. `.zone`: this view alone takes the item, and draws the grip
    /// in its middle when shown (a palette block's band).
    func reorderHandle(_ id: String?, grip: GripPlace = .whole) -> some View { modifier(ReorderHandle(id: id, grip: grip)) }
}

/// Where an item is taken: the view the handle is put on as it is, or a zone that shows the grip
/// (`shown`: under the pointer; the zone takes the item either way).
enum GripPlace {
    case whole
    case zone(shown: Bool)
}

/// The sign that a thing can be taken and moved: three bars across the way it moves, in the
/// item's own ink (the grips chosen for Kanif's lists on 2026-12-19).
struct ReorderGrip: View {
    @Environment(\.reorderAxis) private var axis

    var body: some View {
        let across = axis == .horizontal
        let bars = ForEach(0..<3, id: \.self) { _ in
            Capsule().fill(.foreground).frame(width: across ? 1.5 : 13, height: across ? 13 : 1.5)
        }
        Group {
            if across { HStack(spacing: 3) { bars } } else { VStack(spacing: 3) { bars } }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct ReorderHandle: ViewModifier {
    let id: String?
    var grip: GripPlace = .whole
    @Environment(\.reorderState) private var state
    @Environment(\.reorderPosition) private var position
    @Environment(\.reorderAxis) private var axis
    @GestureState private var holding = false

    func body(content: Content) -> some View {
        if let id, let state {
            placed(content)
                .contentShape(Rectangle())
                // From the press: a click selects (with ⌘ or ⇧ as in the Finder), past 3 pt it drags.
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(ReorderState.space))
                        .updating($holding) { _, holding, _ in holding = true }
                        .onChanged {
                            if axis == .horizontal {
                                state.changed(id, at: $0.location.x, from: $0.startLocation.x)
                            } else {
                                state.changed(id, at: $0.location.y, from: $0.startLocation.y)
                            }
                        }
                        .onEnded { _ in state.ended() }
                )
                // A press that stops without a release (the window closing) ends as a release would.
                .onChange(of: holding) { _, now in if !now { state.ended() } }
                // For VoiceOver, the row is its name, with the moves it can make.
                .accessibilityElement(children: .combine)
                .accessibilityActions {
                    let across = axis == .horizontal
                    if position.index > 0 {
                        Button(across ? "Move to Start" : "Move to Top") { state.send(id, to: 0) }
                        Button(across ? "Move Left" : "Move Up") { state.send(id, to: position.index - 1) }
                    }
                    if position.index < position.count - 1 {
                        Button(across ? "Move Right" : "Move Down") { state.send(id, to: position.index + 1) }
                        Button(across ? "Move to End" : "Move to Bottom") { state.send(id, to: position.count - 1) }
                    }
                }
        } else {
            content
        }
    }

    @ViewBuilder private func placed(_ content: Content) -> some View {
        switch grip {
        case .whole: content
        case .zone(let shown): content.overlay { ReorderGrip().opacity(shown ? 1 : 0) }
        }
    }
}

/// A ReorderList's clicks and drag: the selection's anchor, the rows held, where they would go, and
/// the scrolling near the edges.
@MainActor
final class ReorderState: ObservableObject {
    nonisolated static let space = "ReorderList"
    /// How far a wide item is taken before the others make room (a list's row: half of it).
    nonisolated static let reach: CGFloat = 28

    /// The rows the pointer holds, in the list's order: they move as one block.
    @Published private(set) var moving: [String] = []
    /// The look of the rows held, in the list's order: lifted as they are taken, landed after the release.
    @Published private(set) var lifted: [String] = []
    /// Where the block would go among the other rows if released now.
    @Published private(set) var target = 0
    /// The block's top, in the list's own coordinates (scrolling included).
    @Published private(set) var blockTop: CGFloat = 0
    /// The rows released, and the rest of their way to their place.
    @Published private(set) var landing: (ids: Set<String>, offset: CGFloat)?

    var viewportHeight: CGFloat = 0
    weak var scrollView: NSScrollView?
    private var ids: [String] = []
    private var pitch = KanifUI.Space.row
    private var single = false
    private var selection: Binding<Set<String>>?
    private var move: ([String], Int) -> Void = { _, _ in }
    private var activate: (String) -> Void = { _ in }

    /// The row a ⇧-click extends from: the last one clicked without ⇧.
    private var anchor: String?
    /// What the last ⇧-click added, which the next one replaces (⇧-clicking nearer shrinks it).
    private var extended: Set<String> = []
    /// The press under way: its row, ⌘ or ⇧, and whether the row was selected already.
    private var press: (id: String, command: Bool, shift: Bool, wasSelected: Bool, at: CGFloat)?
    /// The rows that aren't held, in order, and their place among themselves.
    private var others: [String] = []
    private var otherIndex: [String: Int] = [:]
    /// How far below the block's top the pointer holds it.
    private var grab: CGFloat = 0
    /// The block's place among the others when it was taken.
    private var startPlace = 0
    /// The pointer, in the list's frame (what shows of it).
    private var pointer: CGFloat = 0
    /// The content's top in the list's frame: minus how far it is scrolled.
    private var contentTop: CGFloat = 0
    private var scrollTimer: Timer?
    private var speed: CGFloat = 0

    func configure(ids: [String], pitch: CGFloat, single: Bool = false, selection: Binding<Set<String>>,
                   move: @escaping ([String], Int) -> Void, activate: @escaping (String) -> Void) {
        if moving.isEmpty { self.ids = ids } // while rows are held, the order is the one they were taken from
        self.pitch = pitch
        self.single = single
        self.selection = selection
        self.move = move
        self.activate = activate
    }

    func isMoving(_ id: String) -> Bool { moving.contains(id) || landing?.ids.contains(id) == true }

    private var selected: Set<String> {
        get { selection?.wrappedValue ?? [] }
        set { selection?.wrappedValue = newValue }
    }

    // MARK: Press, click, drag

    /// `flags`: the keys held at the press (the current event's when nil).
    func changed(_ id: String, at location: CGFloat, from start: CGFloat, flags: NSEvent.ModifierFlags? = nil) {
        if press == nil { pressed(id, at: start, flags: flags ?? NSApp.currentEvent?.modifierFlags ?? []) }
        pointer = location
        if moving.isEmpty {
            guard abs(location - start) >= 3, let press else { return }
            lift(press.id)
        }
        follow()
        scrollNearEdges()
    }

    /// As in the Finder, the press selects at once: a row alone, ⌘ adds it, ⇧ extends to it. A row
    /// already selected waits for the release: it may be the start of a drag of the whole selection.
    private func pressed(_ id: String, at start: CGFloat, flags: NSEvent.ModifierFlags) {
        let command = !single && flags.contains(.command), shift = !single && flags.contains(.shift)
        let wasSelected = selected.contains(id)
        press = (id, command, shift, wasSelected, start)
        landing = nil
        if shift {
            let from = anchor.flatMap { ids.firstIndex(of: $0) } ?? ids.firstIndex(of: id) ?? 0
            let to = ids.firstIndex(of: id) ?? from
            let range = Set(ids[min(from, to)...max(from, to)])
            selected = selected.subtracting(extended).union(range)
            extended = range
            if anchor == nil { anchor = id }
        } else if !wasSelected {
            selected = command ? selected.union([id]) : [id]
            anchor = id
            extended = []
        }
        activate(id)
    }

    func ended() {
        defer { press = nil }
        guard !moving.isEmpty else {
            // A click on a row that was selected: alone now, or out of the selection with ⌘.
            if let press, press.wasSelected, !press.shift {
                if press.command { selected.remove(press.id) } else { selected = [press.id] }
                anchor = press.id
                extended = []
            }
            return
        }
        stopScrolling()
        let block = moving, place = target
        let order = Array(others[..<place]) + block + Array(others[place...])
        // The rows stay where the pointer left them while the list takes its new order, then land.
        var quiet = Transaction()
        quiet.disablesAnimations = true
        withTransaction(quiet) {
            landing = (Set(block), blockTop - CGFloat(place) * pitch)
            moving = []
            if order != ids { move(block, place) }
        }
        DispatchQueue.main.async {
            withAnimation(KanifUI.slow) {
                self.landing = nil
                self.lifted = []
            }
        }
    }

    /// The drag starts: the row held, and the other selected rows with it, in the list's order.
    private func lift(_ id: String) {
        guard let index = ids.firstIndex(of: id), let press else { return }
        let block = single ? [id] : ids.filter { selected.contains($0) || $0 == id }
        others = ids.filter { !block.contains($0) }
        startPlace = ids.prefix(while: { !block.contains($0) }).count
        otherIndex = Dictionary(uniqueKeysWithValues: others.enumerated().map { ($1, $0) })
        let held = block.firstIndex(of: id) ?? 0
        grab = press.at - contentTop - CGFloat(index - held) * pitch
        blockTop = min(max(pointer - contentTop - grab, 0), CGFloat(others.count) * pitch)
        // The selected rows gather under the one held; the others close up and make room.
        withAnimation(KanifUI.slow) {
            moving = block
            target = startPlace
            lifted = block
        }
    }

    /// The block under the pointer, within the list; the others make room when its place changes.
    private func follow() {
        guard !moving.isEmpty else { return }
        blockTop = min(max(pointer - contentTop - grab, 0), CGFloat(others.count) * pitch)
        // The next place after half an item, or after `reach` for a wide one: two palette blocks,
        // 200 pt each, needed 100 pt and felt stuck. A list's rows keep half a row.
        let moved = blockTop / pitch - CGFloat(startPlace)
        let reach = min(0.5, Self.reach / pitch)
        let steps = Int((abs(moved) + 1 - reach).rounded(.down))
        let place = min(max(startPlace + (moved < 0 ? -steps : steps), 0), others.count)
        if place != target { withAnimation(KanifUI.slow) { target = place } }
    }

    /// The content scrolled (by the wheel, or near an edge during a drag).
    func contentMoved(to top: CGFloat) {
        contentTop = top
        follow()
    }

    /// A row moved by VoiceOver: it slides to its place, the others with it.
    func send(_ id: String, to index: Int) {
        withAnimation(KanifUI.slow) { move([id], index) }
    }

    /// How far a row is drawn from its place: the block under the pointer, the others where they
    /// will be if it is released now, the rows released on their way.
    func offset(of id: String, at index: Int) -> CGFloat {
        if let landing, landing.ids.contains(id) { return landing.offset }
        guard !moving.isEmpty else { return 0 }
        if let place = moving.firstIndex(of: id) { return blockTop + CGFloat(place - index) * pitch }
        guard let other = otherIndex[id] else { return 0 }
        let place = other < target ? other : other + moving.count
        return CGFloat(place - index) * pitch
    }

    // MARK: Scrolling near the edges

    /// Near the top or the bottom edge, or past it, the list scrolls: faster the closer to the edge.
    private func scrollNearEdges() {
        guard !moving.isEmpty, scrollView != nil else { return }
        let edge: CGFloat = 28
        if pointer < edge {
            speed = -min(12, (edge - pointer) / 4)
        } else if pointer > viewportHeight - edge {
            speed = min(12, (pointer - viewportHeight + edge) / 4)
        } else {
            speed = 0
        }
        if speed == 0 {
            stopScrolling()
        } else if scrollTimer == nil {
            let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.scrollStep() }
            }
            RunLoop.main.add(timer, forMode: .common)
            scrollTimer = timer
        }
    }

    private func scrollStep() {
        guard !moving.isEmpty, speed != 0, let scrollView, let document = scrollView.documentView else {
            stopScrolling()
            return
        }
        let clip = scrollView.contentView
        let room = max(0, document.frame.height - clip.bounds.height)
        var origin = clip.bounds.origin
        let y = min(max(origin.y + (document.isFlipped ? speed : -speed), 0), room)
        guard y != origin.y else { return }
        origin.y = y
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    private func stopScrolling() {
        scrollTimer?.invalidate()
        scrollTimer = nil
        speed = 0
    }
}

/// A row's place in its ReorderList, for the moves VoiceOver offers.
struct ReorderPosition: Equatable {
    var index = 0
    var count = 0
}

private struct ReorderStateKey: EnvironmentKey { static let defaultValue: ReorderState? = nil }

/// Which way a reorderable list goes: down (ReorderList) or across (ReorderStrip).
enum ReorderAxis { case vertical, horizontal }

private struct ReorderAxisKey: EnvironmentKey { static let defaultValue = ReorderAxis.vertical }
private struct ReorderLiftedKey: EnvironmentKey { static let defaultValue = false }
private struct ReorderPositionKey: EnvironmentKey { static let defaultValue = ReorderPosition() }

extension EnvironmentValues {
    var reorderState: ReorderState? {
        get { self[ReorderStateKey.self] }
        set { self[ReorderStateKey.self] = newValue }
    }

    var reorderPosition: ReorderPosition {
        get { self[ReorderPositionKey.self] }
        set { self[ReorderPositionKey.self] = newValue }
    }

    var reorderAxis: ReorderAxis {
        get { self[ReorderAxisKey.self] }
        set { self[ReorderAxisKey.self] = newValue }
    }

    /// The item is held by the pointer (a ReorderStrip's item rounds all its corners then).
    var reorderLifted: Bool {
        get { self[ReorderLiftedKey.self] }
        set { self[ReorderLiftedKey.self] = newValue }
    }
}

/// Hands over the NSScrollView around it: on macOS, a SwiftUI ScrollView is one.
private struct ScrollViewFinder: NSViewRepresentable {
    let found: (NSScrollView?) -> Void

    func makeNSView(context: Context) -> Finder {
        let view = Finder()
        view.found = found
        return view
    }

    func updateNSView(_ view: Finder, context: Context) { view.found = found }

    final class Finder: NSView {
        var found: (NSScrollView?) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found(enclosingScrollView)
        }
    }
}

// MARK: - Developer aid

/// The launch arguments of the developer aids (snapshots, icons, demos, `--tool`, `--open`…), read
/// only when the executable runs outside an app bundle (`.build/release/Kanif`). An installed Kanif
/// and its tool apps ignore them, and drop `-key value` overrides of their preferences too: no other
/// program can drive them, or borrow their permissions, by launching them with arguments.
enum DeveloperAids {
    static let enabled = Bundle.main.bundleURL.pathExtension != "app"
    static let arguments: [String] = enabled ? CommandLine.arguments : []

    /// Whether `flag` was given.
    static func has(_ flag: String) -> Bool { arguments.contains(flag) }

    /// The word after `flag` (`offset` 2: the one after that); nil when it isn't there, or when
    /// another flag comes first. The one way every developer aid reads its value.
    static func value(after flag: String, offset: Int = 1) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + offset < arguments.count else { return nil }
        let word = arguments[index + offset]
        return word.hasPrefix("--") ? nil : word
    }

    /// Called first thing at launch.
    static func lockDownIfInstalled() {
        guard !enabled else { return }
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
    }

    /// `--demo-gear`: the gear presses itself every 2 s, so the settings come and go and the
    /// change of page can be filmed (or watched) without touching anything. `press` is what the
    /// gear does in that window.
    @MainActor static func pressGearRepeatedly(_ press: @escaping @MainActor () -> Void) {
        guard has("--demo-gear") else { return }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in MainActor.assumeIsolated { press() } }
    }
}

/// `--snapshot-window <file.png> [--dark] [--snapshot-delay <seconds>]`: the window draws itself
/// (title bar included) into a PNG, placed off screen: checking a window needs no screen capture, so
/// no permission. The delay lets work happen first (a download with `--download`).
@MainActor
enum WindowSnapshot {
    static var request: (path: String, dark: Bool)? {
        guard let path = DeveloperAids.value(after: "--snapshot-window") else { return nil }
        return (path, DeveloperAids.has("--dark"))
    }

    /// A window of Kanif: drawn into the PNG asked for, or shown.
    static func takeOrShow(_ window: NSWindow) {
        guard let request else {
            KanifWindows.shared.show(window)
            return
        }
        offScreen(window)
        take({ window }, to: request.path, dark: request.dark)
    }

    /// Orders a window in for its picture without it ever showing on the user's screen. macOS
    /// brings a titled window back onto the screen as it orders it in, wherever it was put: it is
    /// made transparent first, then sent away, and stays transparent. The picture draws the views
    /// themselves, which the transparency doesn't touch.
    static func offScreen(_ window: NSWindow) {
        window.alphaValue = 0
        window.ignoresMouseEvents = true // macOS may keep a corner of it on the screen
        window.orderFrontRegardless()
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
    }

    /// Moves the window off screen, waits for it to settle, saves it, then quits.
    static func take(_ window: @escaping () -> NSWindow?, to path: String, dark: Bool) {
        if dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
        // Transparent at once (a window SwiftUI opened by itself at launch included), then away.
        window()?.alphaValue = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated {
                window()?.alphaValue = 0
                window()?.setFrameOrigin(NSPoint(x: -6000, y: -6000))
            }
        }
        let delay = DeveloperAids.value(after: "--snapshot-delay").flatMap(Double.init) ?? 1.6
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated {
                if let frame = window()?.contentView?.superview,
                   let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                    frame.cacheDisplay(in: frame.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    print("snapshot \(path) \(Int(frame.bounds.width))x\(Int(frame.bounds.height))")
                }
                fflush(stdout)
                exit(0)
            }
        }
    }
}

// MARK: - Dock

/// Kanif's Dock icon (the cube, while one of its windows is open) carries the Media tools' work: a
/// progress bar and the number of files left, or « ! » when something failed. Each tool's row in
/// the panel says its own (see ToolWork).
@MainActor
enum DockProgress {
    private static var bar: NSProgressIndicator?

    static func update(fraction: Double?, remaining: Int, failed: Bool) {
        let tile = NSApp.dockTile
        if failed && remaining == 0 {
            tile.badgeLabel = "!"
        } else {
            tile.badgeLabel = remaining > 0 ? "\(remaining)" : nil
        }
        if let fraction, remaining > 0 {
            if bar == nil {
                let view = NSImageView(image: NSApp.applicationIconImage)
                let indicator = NSProgressIndicator(frame: NSRect(x: 12, y: 8, width: 104, height: 12))
                indicator.style = .bar
                indicator.isIndeterminate = false
                indicator.minValue = 0
                indicator.maxValue = 1
                view.addSubview(indicator)
                tile.contentView = view
                bar = indicator
            }
            bar?.doubleValue = fraction
        } else if bar != nil {
            tile.contentView = nil
            bar = nil
        }
        tile.display()
    }
}


extension KanifUI {
    /// The line an arrow key lights next in a list, the panel's or a menu's: down from the last goes
    /// back to the first and up from the first to the last, as in macOS's menus; with nothing lit,
    /// the first (down) or the last (up).
    static func step<Item>(_ items: [Item], from index: Int?, down: Bool) -> Item? {
        guard !items.isEmpty else { return nil }
        guard let index else { return down ? items.first : items.last }
        return items[(index + (down ? 1 : items.count - 1)) % items.count]
    }
}

/// A button that copies, and says « Copied » for a moment once it has (KanifWindowOwner.flashCopied):
/// as wide as the wider of its two words, so it never moves. The one Copy button of Kanif.
struct CopyButton: View {
    let title: String
    let copied: Bool
    var prominent = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).hidden()
                Text("Copied").hidden()
                Text(copied ? "Copied" : title)
            }
        }
        .buttonStyle(KanifButtonStyle(prominent: prominent))
    }
}
