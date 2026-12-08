import SwiftUI

/// The panel under the menu bar icon, on the same base as the tool windows (see DESIGN.md): the
/// title and the gear on the gray head, the tabs (Recent, then one per category) in the strip
/// under it, the tools on the white body, a status line at the bottom. With every tool on one
/// page (`onePage`), no tabs: the strip is only its line. The gear swaps the tools for Kanif's
/// settings, like the gear of the Color Picker: they take the whole panel under the title (the
/// tabs leave with the tools), and the gear again brings the tools back. Tabs and settings
/// change the same way (PageSwap), the strip with them.
struct ToolsPanel: View {
    @ObservedObject var model: ToolboxModel
    /// The tabs' strip, empty while the settings show or without tabs (see BandStage).
    @State private var band: BandStage

    init(model: ToolboxModel) {
        self.model = model
        _band = State(initialValue: BandStage(empty: model.showingSettings || model.onePage))
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            HeadStrip(stage: band, emptyHeight: 4) {
                TabStrip(tabs: model.panelTabs, selection: model.tab, title: \.title) { model.select($0) }
            }
            VStack(spacing: 0) {
                if let banner = model.banner {
                    BannerView(banner: banner) { model.banner = nil }
                        .padding([.horizontal, .top], KanifUI.margin)
                }
                // One page per tab, plus the settings: going from one to another fades the page
                // out, takes the panel to the next page's height, and fades it in.
                PageSwap(showing: model.showingSettings ? PanelPageID.settings : .tab(model.tab),
                         pages: [.settings] + model.panelTabs.map { .tab($0) },
                         animated: model.swapAnimated, band: $band,
                         bandEmpty: { [model] page in page == .settings || model.onePage }) { page in
                    switch page {
                    case .settings:
                        // The settings get the height of a tool window.
                        PanelPage(model: model, maxHeight: 452, jumpsToTools: true) { PanelSettings(model: model) }
                        StatusLine(text: "Kanif \(PanelSettings.version) · Lautobus Apps", actionTitle: "Quit Kanif") {
                            AppDelegate.quit()
                        }
                    case .tab(let tab):
                        // About three rows of tools; the rest scrolls.
                        PanelPage(model: model, maxHeight: 330, jumpsToTools: false) {
                            tools(in: tab).padding(.horizontal, 10).padding(.vertical, 8)
                        }
                        StatusLine(text: "Screenshots: \(model.captureFolderName)", actionTitle: "Show in Finder") {
                            model.openCaptureFolder()
                        }
                    }
                }
            }
            .background(KanifUI.bodyColor)
        }
        .frame(width: KanifUI.width)
        // The gray of the head also fills the popover's arrow (hasFullSizeContent).
        .background(KanifUI.headColor.ignoresSafeArea())
    }

    /// The equivalent of a tool window's title bar: the title on the left, the gear on the right.
    private var titleBar: some View {
        HStack {
            Text("Kanif").font(.system(size: 13, weight: .semibold))
            Spacer()
            if let version = model.availableUpdate {
                UpdatePill(version: version) { model.updates?.checkNow() }
            }
            GearToggle(help: model.showingSettings ? "Back to the tools" : "Settings (⌘,)") {
                if model.showingSettings { model.closeSettings() } else { model.openSettings() }
            }
        }
        .padding(.leading, KanifUI.margin)
        .padding(.trailing, 10)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(KanifUI.headColor)
    }

    @ViewBuilder private func tools(in tab: PanelTab) -> some View {
        switch tab {
        case .recents:
            if model.recentTools.isEmpty {
                Text("The tools you use show up here, most recent first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .padding(.horizontal, 24)
            } else {
                grid(model.recentTools)
            }
        case .category(let category):
            grid(model.tools(in: category))
        case .all:
            if model.visibleTools.isEmpty {
                Text("Every tool is hidden. The gear brings them back.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .padding(.horizontal, 24)
            } else {
                grid(model.visibleTools)
            }
        }
    }

    private func grid(_ tools: [Tool]) -> some View {
        // Tiles hang from the top of their row: icons line up whatever the length of the name below.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2, alignment: .top), count: 3),
                  alignment: .center, spacing: 2) {
            ForEach(tools) { tool in
                ToolTile(tool: tool, model: model)
            }
        }
    }
}

/// What the panel's body shows: the tools of a tab, or the settings.
private enum PanelPageID: Hashable {
    case settings
    case tab(PanelTab)
}

/// A page of the panel (the tools of a tab, or the settings): as tall as it is up to a height, then it
/// scrolls, so the panel never grows taller than the screen allows.
private struct PanelPage<Page: View>: View {
    @ObservedObject var model: ToolboxModel
    let maxHeight: CGFloat
    let jumpsToTools: Bool
    @ViewBuilder let page: Page

    var body: some View {
        ScrollViewReader { proxy in
            // As tall as the page up to maxHeight, then it scrolls: known from the first layout,
            // so the panel's size is right before it ever shows.
            HeightCap(maxHeight: maxHeight) {
                ScrollView(.vertical) { page }
                    .scrollIndicators(.visible)
            }
            .onChange(of: model.settingsJump) {
                // "Choose Tools…": straight to the tool switches. The settings page is built and laid
                // out like every page of the PageSwap, so it scrolls at once, while still hidden.
                if jumpsToTools { proxy.scrollTo(PanelSettings.toolsAnchor, anchor: .top) }
            }
        }
    }
}

/// The panel as the popover shows it: the popover takes the panel's size (see WindowFit), and
/// the panel stays pinned under the arrow while it animates, white below it in the meantime.
struct PopoverPanel: View {
    @ObservedObject var model: ToolboxModel
    let fit: WindowFit

    var body: some View {
        ToolsPanel(model: model)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { fit.contentChanged(to: $0) }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .background(KanifUI.bodyColor.ignoresSafeArea())
            .environment(\.windowFit, fit)
    }
}

/// The gear at the top right, drawn like a toolbar button (a bezel on hover).
struct GearToggle: View {
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 14))
                .foregroundStyle(KanifUI.anthraciteColor)
                .frame(width: 30, height: 24)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? KanifUI.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

extension PanelTab: Identifiable {
    var id: Self { self }
    var title: String {
        switch self {
        case .recents: "Recent"
        case .category(let category): category.title
        case .all: "Tools"
        }
    }
}

struct ToolTile: View {
    let tool: Tool
    @ObservedObject var model: ToolboxModel
    @State private var hovering = false

    var body: some View {
        let on = tool.isOn?(model) ?? false
        Button {
            model.run(tool)
        } label: {
            VStack(spacing: 6) {
                ToolIcon(spec: tool.icon, color: tool.category.accent, isOn: on)

                Text(tool.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let subtitle = tool.subtitle?(model) {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? tool.category.accent.color : .secondary)
                }
            }
            // Same space above the icon as below the name; a row takes the height of its tallest tile.
            .frame(maxWidth: .infinity, alignment: .top)
            .padding(.top, 12)
            .padding(.bottom, 11)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovering ? Color.primary.opacity(0.07) : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(tool.help)
        .contextMenu {
            Button("Hide “\(tool.name)”") { model.setHidden(tool, true) }
            Button("Choose Tools…") { model.openSettings(atTools: true) }
        }
    }
}

struct BannerView: View {
    let banner: Banner
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(banner.text)
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if let title = banner.actionTitle, let action = banner.action {
                    Button(title, action: action)
                        .controlSize(.small)
                }
                Spacer()
                Button("Dismiss", action: dismiss)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.orange.opacity(0.14)))
    }
}

