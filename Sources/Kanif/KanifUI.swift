import AppKit
import SwiftUI

// Kanif's window base (see DESIGN.md): every tool window is 380 pt wide and as tall as
// its content; a light gray head where you set things (title and gear, then one strip of tabs,
// settings or a field), a white body where you get results. Modules below are combined by each
// tool; a new tool is a new combination.

enum KanifUI {
    static let width: CGFloat = 380
    static let margin: CGFloat = 16

    static let head = dynamic(light: NSColor(white: 0.973, alpha: 1), dark: NSColor(red: 0.165, green: 0.165, blue: 0.176, alpha: 1))
    static let body = dynamic(light: .white, dark: NSColor(red: 0.118, green: 0.118, blue: 0.129, alpha: 1))
    static let line = dynamic(light: NSColor(red: 0.902, green: 0.902, blue: 0.918, alpha: 1), dark: NSColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1))
    static let anthracite = dynamic(light: NSColor(red: 0.208, green: 0.231, blue: 0.282, alpha: 1), dark: NSColor(red: 0.79, green: 0.8, blue: 0.83, alpha: 1))
    static let hover = Color.primary.opacity(0.05)

    static var headColor: Color { Color(nsColor: head) }
    static var bodyColor: Color { Color(nsColor: body) }
    static var lineColor: Color { Color(nsColor: line) }
    static var anthraciteColor: Color { Color(nsColor: anthracite) }

    /// Three springs only: the bigger what moves, the slower (from Fluid Functionalism).
    static let fast = Animation.spring(duration: 0.08, bounce: 0)
    static let moderate = Animation.spring(duration: 0.16, bounce: 0)
    static let slow = Animation.spring(duration: 0.24, bounce: 0.12)

    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }

    /// Gives a window Kanif's head: native title and traffic lights over the light gray, no line
    /// under the title bar (the strip below continues the gray).
    static func style(_ window: NSWindow) {
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = head
        window.titleVisibility = .visible
        window.toolbarStyle = .unified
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

/// The strip under the title: tabs, settings or a field. Gray, ends with the window's only line.
struct HeadStrip<Content: View>: View {
    var top: CGFloat = 2
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(.horizontal, KanifUI.margin)
            .padding(.top, top)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KanifUI.headColor)
            .overlay(alignment: .bottom) { KanifUI.lineColor.frame(height: 1) }
    }
}

/// A setting shown as plain text with a chevron; a click opens the choices.
struct SettingMenu<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String
    @State private var hovering = false

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    if option == selection { Label(title(option), systemImage: "checkmark") } else { Text(title(option)) }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(label).foregroundStyle(.secondary).font(.system(size: 12))
                Text(title(selection)).font(.system(size: 13))
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovering ? KanifUI.hover : .clear))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: hovering)
    }
}

/// The primary button: Kanif's anthracite, pressing in by 1 pt instead of scaling.
struct KanifButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(KanifUI.bodyColor)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(KanifUI.anthraciteColor).padding(configuration.isPressed ? 1 : 0))
            .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.18), value: configuration.isPressed)
    }
}

/// A setting: its name (and what it does) on the left, its control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
        }
        .padding(.horizontal, KanifUI.margin)
        .padding(.vertical, 11)
    }
}

/// A hairline between rows, inside the margins.
struct RowDivider: View {
    var body: some View {
        KanifUI.lineColor.frame(height: 1).padding(.horizontal, KanifUI.margin)
    }
}

/// The title of a group of settings rows, when a settings page has several.
struct SettingSection: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, KanifUI.margin)
            .padding(.top, 16)
            .padding(.bottom, 2)
    }
}

/// Pages that take turns in the same place of a window (a window's content and its settings, the
/// panel's categories), in three steps: the page on screen fades out where it stands, the window
/// then goes to the height of the next page in a single native animation (see WindowFit), and the
/// next page fades in. Every page stays built, the hidden ones invisible and out of reach: nothing
/// is built mid-change, and the height to go to is known in advance, whatever it is. A change made
/// while the window is away (`animated` false) is at once; with Reduce Motion the height changes
/// at once.
struct PageSwap<ID: Hashable, Page: View>: View {
    let showing: ID
    let pages: [ID]
    let animated: Bool
    let page: (ID) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowFit) private var windowFit
    /// The page on screen, which follows `showing` once the old page has faded out.
    @State private var onScreen: ID
    @State private var visible = true
    @State private var heights: [ID: CGFloat] = [:]
    @State private var sequence: Task<Void, Never>?

    init(showing: ID, pages: [ID], animated: Bool = true, @ViewBuilder page: @escaping (ID) -> Page) {
        self.showing = showing
        self.pages = pages
        self.animated = animated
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
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { heights[id] = $0 }
            }
        }
        .clipped()
        .onChange(of: showing) { _, new in swap(to: new) }
    }

    private func swap(to new: ID) {
        sequence?.cancel()
        guard animated else {
            onScreen = new
            visible = true
            return
        }
        sequence = Task { @MainActor in
            let old = displayed ?? new
            if new != old {
                // 1. The page on screen fades out; the window keeps its size.
                if visible {
                    withAnimation(.easeOut(duration: PageSwapTiming.fadeOut)) { visible = false }
                    // A resize takes a few frames to reach the screen: asked for just before the
                    // end of the fade (the page is all but gone), it starts as the fade ends.
                    guard await pause(PageSwapTiming.fadeOut - PageSwapTiming.resizeLead) else { return }
                }
                // 2. The next page takes its place unseen, and the window goes to its height in one move.
                let from = heights[old] ?? 0
                let to = heights[new] ?? 0
                let resizes = !reduceMotion && abs(to - from) >= 1 && windowFit != nil
                if resizes { windowFit?.animateNextChange(over: PageSwapTiming.resize) }
                onScreen = new
                if resizes, let windowFit {
                    let start = Date()
                    repeat {
                        guard await pause(1.0 / 60) else { return }
                    } while windowFit.isResizing && Date().timeIntervalSince(start) < PageSwapTiming.resize + 0.5
                    windowFit.cancelRequest()
                }
            }
            // 3. The new page fades in (or the page comes back, if asked for again mid-change).
            withAnimation(.easeOut(duration: PageSwapTiming.fadeIn)) { visible = true }
        }
    }

    private func pause(_ seconds: Double) async -> Bool {
        try? await Task.sleep(for: .seconds(seconds))
        return !Task.isCancelled
    }
}

enum PageSwapTiming {
    static let fadeOut = 0.12
    static let resize = 0.25
    static let fadeIn = 0.18
    static let resizeLead = 0.03
}

/// The gear's swap between a window's content and its settings: a PageSwap of two pages.
struct SettingsSwap<Settings: View, Content: View>: View {
    let showing: Bool
    let animated: Bool
    let settings: () -> Settings
    let content: () -> Content

    init(showing: Bool, animated: Bool = true,
         @ViewBuilder settings: @escaping () -> Settings, @ViewBuilder content: @escaping () -> Content) {
        self.showing = showing
        self.animated = animated
        self.settings = settings
        self.content = content
    }

    var body: some View {
        PageSwap(showing: showing, pages: [true, false], animated: animated) { isSettings in
            if isSettings { settings() } else { content() }
        }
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

    /// The window (or the panel's popover) around the view, when it follows its content's height.
    var windowFit: WindowFit? {
        get { self[WindowFitKey.self] }
        set { self[WindowFitKey.self] = newValue }
    }
}

private struct PageOnScreenKey: EnvironmentKey { static let defaultValue = true }
private struct WindowFitKey: EnvironmentKey { static let defaultValue: WindowFit? = nil }

/// Keeps a window, or the panel's popover, as tall as its SwiftUI content. SwiftUI measures the
/// content and AppKit resizes: at once, or, when a PageSwap asks, in a single native animation
/// (the top edge stays put) from whatever height to whatever height. Never step by step: the
/// window and its content then move apart for a frame, which shows as small jumps.
@MainActor
final class WindowFit: ObservableObject {
    private enum Host {
        case window(NSWindow)
        case popover(NSPopover)
    }

    private var host: Host?
    private var size: CGSize?
    private var requested: TimeInterval?
    /// The height an animation is taking the window (or the popover's content) to, and its end.
    private var animatingTo: CGFloat?
    private var animationEnd: Date?
    /// Counts the changes, so a later one cancels what an earlier one left to do.
    private var animations = 0
    private var scheduled = false
    /// True while the window moves to a new height: the content then lets the window be any
    /// height, pinned to its top. Fixed the rest of the time, so the window can't be resized by hand.
    @Published private(set) var flexible = false
    /// A window made in AppKit, sized from here once on screen: its content is always pinned to
    /// the top, so it never shifts while the window catches up with a change.
    @Published private(set) var ownsSize = false

    /// From a request for an animated change until that change has finished.
    var isResizing: Bool {
        expire()
        return requested != nil || animatingTo != nil
    }

    func attach(_ popover: NSPopover) {
        host = .popover(popover)
        schedule()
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

    /// The next change of height is animated over `duration`.
    func animateNextChange(over duration: TimeInterval) {
        requested = duration
        flexible = true
    }

    func cancelRequest() {
        requested = nil
        expire()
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
        expire()
        switch host {
        case .popover(let popover):
            let target = NSSize(width: size.width, height: size.height)
            if let animatingTo, abs(animatingTo - target.height) < 0.5 { return }
            guard popover.contentSize != target else { return }
            if requested != nil, popover.isShown, let window = popover.contentViewController?.view.window {
                // Animated: the popover's window itself (its own resize would hold the main thread
                // for a moment first), then the popover learns its new size once there.
                let delta = target.height - popover.contentSize.height
                var frame = window.frame
                frame.origin.y -= delta
                frame.size.height += delta
                let duration = animate(to: target.height) { _ in window.animator().setFrame(frame, display: true) }
                let generation = animations
                DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self, weak popover] in
                    guard let self, let popover, self.animations == generation, popover.contentSize != target else { return }
                    popover.animates = false // already there: nothing to animate
                    popover.contentSize = target
                    popover.animates = true
                }
            } else {
                animate(to: target.height) { _ in popover.contentSize = target }
            }
        case .window(let window):
            // The title bar and toolbar stay as they are; the rest takes the content's height.
            let chrome = window.frame.height - window.contentLayoutRect.height
            let height = (size.height + chrome).rounded(.up)
            if let animatingTo, abs(animatingTo - height) < 0.5 { return }
            guard animatingTo != nil || abs(window.frame.height - height) >= 0.5 else { return }
            var frame = window.frame
            frame.origin.y = frame.maxY - height
            frame.size.height = height
            let inFlight = animatingTo != nil
            animate(to: height) { duration in
                // Through the animator when animated, or to stop an animation still running.
                if duration > 0 || inFlight {
                    window.animator().setFrame(frame, display: true)
                } else {
                    window.setFrame(frame, display: true)
                }
            }
        }
    }

    /// Runs `change` animated if a PageSwap asked for it; at once otherwise (which also stops
    /// an animation still running). Returns the duration.
    @discardableResult
    private func animate(to height: CGFloat, _ change: (TimeInterval) -> Void) -> TimeInterval {
        let duration = requested ?? 0
        requested = nil
        animations += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = duration > 0
            change(duration)
        }
        // The change runs from now on, whatever it took to start.
        animatingTo = duration > 0 ? height : nil
        animationEnd = duration > 0 ? Date().addingTimeInterval(duration) : nil
        if duration > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in self?.expire() }
        } else {
            expire()
        }
        return duration
    }

    private func expire() {
        if let animationEnd, Date() >= animationEnd {
            self.animationEnd = nil
            animatingTo = nil
        }
        if flexible, requested == nil, animatingTo == nil { flexible = false }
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

/// Text tabs spread across the width: the first on the left margin, the last on the right one.
/// The same in every window that has tabs.
struct TabStrip<Tab: Identifiable & Hashable>: View {
    let tabs: [Tab]
    /// nil: no tab active (the settings are showing).
    let selection: Tab?
    let title: (Tab) -> String
    let select: (Tab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element) { index, tab in
                if index > 0 { Spacer(minLength: 8) }
                TabTitleButton(title: title(tab), active: tab == selection) { select(tab) }
            }
        }
        .padding(.top, 2)
    }
}

/// A text tab: dark semibold when active; keeps the semibold width so nothing shifts.
struct TabTitleButton: View {
    let title: String
    let active: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).hidden()
                .overlay {
                    Text(title)
                        .font(.system(size: 13, weight: active ? .semibold : .regular))
                        .foregroundStyle(active || hovering ? Color.primary : Color.secondary)
                }
                .padding(.vertical, 3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(KanifUI.fast, value: hovering)
        .animation(KanifUI.fast, value: active)
    }
}

// MARK: - Gliding hover list

/// Rows with one hover highlight that glides from row to row instead of blinking, fades in fresh
/// when the pointer arrives from outside and out when it leaves (Fluid Functionalism's hover).
struct GlideList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    var spacing: CGFloat = 2
    @ViewBuilder let row: (Item) -> Row
    @State private var hovered: Item.ID?
    @Namespace private var glide
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: spacing) {
            ForEach(items) { item in
                row(item)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .background {
                        if hovered == item.id {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(KanifUI.hover)
                                .matchedGeometryEffect(id: "hover", in: glide)
                                .transition(.opacity)
                        }
                    }
                    .onHover { inside in hover(item.id, inside) }
            }
        }
        .padding(.horizontal, 6)
    }

    private func hover(_ id: Item.ID, _ inside: Bool) {
        if inside {
            withAnimation(reduceMotion ? .easeOut(duration: 0.08) : KanifUI.moderate) { hovered = id }
        } else {
            // Leaving one row usually means entering the next: wait a beat so the highlight glides.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if hovered == id { withAnimation(.easeOut(duration: 0.08)) { hovered = nil } }
            }
        }
    }
}

// MARK: - Job row

enum JobTone { case normal, done, failed }

/// One file at work: thumbnail, name, one status line, a 3 pt progress line in the tool's
/// category color; the action shows on hover. Shared by every file tool.
struct JobRowView<Thumbnail: View>: View {
    let title: String
    let status: String
    var tone: JobTone = .normal
    /// 0…1, or nil for no line. Use `indeterminate` while the length is unknown.
    var progress: Double? = nil
    var indeterminate = false
    var accent: Color = KanifColor.turquoise.color
    var action: (symbol: String, help: String, run: () -> Void)? = nil
    @ViewBuilder let thumbnail: Thumbnail
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            thumbnail
                .frame(width: 56, height: 36)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                statusLine
                if indeterminate {
                    IndeterminateLine(accent: accent)
                } else if let progress {
                    ProgressLine(value: progress, accent: accent)
                }
            }
            Spacer(minLength: 6)
            if let action {
                Button(action: action.run) {
                    Image(systemName: action.symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.tertiary)
                }
                .buttonStyle(.borderless)
                .help(action.help)
                .opacity(hovering ? 1 : 0)
                .animation(KanifUI.fast, value: hovering)
            }
        }
        .frame(minHeight: 56)
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var statusLine: some View {
        HStack(spacing: 5) {
            switch tone {
            case .done:
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(nsColor: .systemGreen))
                Text(status).foregroundStyle(.primary)
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 10)).foregroundStyle(Color(nsColor: .systemRed))
                Text(status).foregroundStyle(Color(nsColor: .systemRed))
            case .normal:
                Text(status).foregroundStyle(.secondary)
                if let progress, !indeterminate {
                    // Rolling digits (Magic UI's number ticker, in SwiftUI).
                    Text("\(Int((progress * 100).rounded())) %")
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText(value: progress))
                        .animation(KanifUI.moderate, value: progress)
                }
            }
        }
        .font(.system(size: 12).monospacedDigit())
        .lineLimit(1)
    }
}

struct ProgressLine: View {
    let value: Double
    var accent: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(KanifUI.lineColor)
                Capsule().fill(accent).frame(width: max(3, geometry.size.width * min(max(value, 0), 1)))
                    .animation(.linear(duration: 0.16), value: value)
            }
        }
        .frame(height: 3)
    }
}

/// A short segment sweeping the line while the length of the work is unknown.
struct IndeterminateLine: View {
    var accent: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(paused: reduceMotion)) { context in
                let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                let width = geometry.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(KanifUI.lineColor)
                    Capsule().fill(accent.opacity(0.8)).frame(width: width * 0.3)
                        .offset(x: reduceMotion ? 0 : (width * 1.3) * phase - width * 0.3)
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 3)
    }
}

// MARK: - Status line, empty state

/// Only with a list: what is going on, a hint, and the one cleanup action.
struct StatusLine: View {
    let text: String
    var actionTitle: String? = nil
    var action: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 8)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle)
                        .foregroundStyle(.primary)
                        .fontWeight(.medium)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? KanifUI.hover : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -7)
                .onHover { hovering = $0 }
            }
        }
        .font(.system(size: 12).monospacedDigit())
        .padding(.horizontal, KanifUI.margin)
        .padding(.vertical, 9)
        .overlay(alignment: .top) { KanifUI.lineColor.frame(height: 1) }
    }
}

/// The instructions when there is nothing yet: one icon, one sentence, one link. Tints in the
/// category color while files are dragged over the window.
struct EmptyDropState: View {
    let symbol: String
    let title: String
    let message: String
    let linkTitle: String
    var targeted = false
    var accent: Color = KanifColor.turquoise.color
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(targeted ? accent : Color.secondary.opacity(0.7))
                .padding(.bottom, 6)
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)
                .fixedSize(horizontal: false, vertical: true)
            Button(linkTitle, action: action)
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .underline()
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(targeted ? accent.opacity(0.12) : .clear))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(targeted ? accent : .clear, style: StrokeStyle(lineWidth: 2, dash: [6, 4])))
        .padding(.horizontal, 10)
        .animation(KanifUI.moderate, value: targeted)
    }
}

/// A body that grows with its content up to a height, then scrolls.
struct CappedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.pageOnScreen) private var onScreen
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView(.vertical) {
            content.background(GeometryReader { geometry in
                Color.clear.preference(key: CappedHeight.self, value: geometry.size.height)
            })
        }
        .scrollIndicators(.visible) // a scroll bar as soon as there is more than fits
        .scrollIndicatorsFlash(onAppear: true)
        .scrollIndicatorsFlash(trigger: onScreen)
        .frame(height: min(max(height, 1), maxHeight))
        .onPreferenceChange(CappedHeight.self) { newValue in
            withAnimation(KanifUI.slow) { height = newValue }
        }
    }
}

private struct CappedHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Developer aid

/// The launch arguments of the developer aids (snapshots, icons, demos, `--tool`, `--open`…), read
/// only when the executable runs outside an app bundle (`.build/release/Kanif`). An installed Kanif
/// and its tool apps ignore them, and drop `-key value` overrides of their preferences too: no other
/// program can drive them, or borrow their permissions, by launching them with arguments.
enum DeveloperAids {
    static let enabled = Bundle.main.bundleURL.pathExtension != "app"
    static let arguments: [String] = enabled ? CommandLine.arguments : []

    /// Called first thing at launch.
    static func lockDownIfInstalled() {
        guard !enabled else { return }
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
    }
}

/// `--snapshot-window <file.png> [--dark]`: the window draws itself (title bar included) into a PNG,
/// placed off screen: checking a window needs no screen capture, so no permission.
@MainActor
enum WindowSnapshot {
    static var request: (path: String, dark: Bool)? {
        let arguments = DeveloperAids.arguments
        guard let index = arguments.firstIndex(of: "--snapshot-window"), index + 1 < arguments.count else { return nil }
        return (arguments[index + 1], arguments.contains("--dark"))
    }

    /// Moves the window off screen, waits for it to settle, saves it, then quits.
    static func take(_ window: @escaping () -> NSWindow?, to path: String, dark: Bool) {
        if dark { NSApp.appearance = NSAppearance(named: .darkAqua) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MainActor.assumeIsolated { window()?.setFrameOrigin(NSPoint(x: -6000, y: -6000)) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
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

/// The tool's Dock icon carries the work: a progress bar and the number of files left, or « ! »
/// when something failed.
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

