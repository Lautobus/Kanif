import AppKit
import SwiftUI

/// Kanif's settings live in the panel itself, on one page like the Color Picker's: the gear (or
/// ⌘,) swaps the tools (and their tabs) for them; the gear again brings the tools back. General
/// settings first, then how the panel shows the tools, and which.
struct PanelSettings: View {
    @ObservedObject var model: ToolboxModel
    static let toolsAnchor = "tools"

    var body: some View {
        VStack(spacing: 0) {
            GeneralSettings(model: model)
            RowDivider()
            SettingRow("Group tools by category",
                       detail: "Recent, then one tab per category. Off: all your tools on a single page, without tabs.") {
                Toggle("Group tools by category", isOn: Binding(get: { !model.onePage }, set: { model.onePage = !$0 }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            RowDivider()
            SettingRow("Tools in the panel",
                       detail: "\(model.visibleTools.count) of \(model.tools.count) shown. Hidden tools come back here.") {
                Button("Show All") { model.showAllTools() }
                    .controlSize(.small)
                    .disabled(model.hiddenIDs.isEmpty)
            }
            .id(Self.toolsAnchor)
            ToolSwitches(model: model)
        }
        .padding(.vertical, 6)
    }

    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev" }
}

private struct GeneralSettings: View {
    @ObservedObject var model: ToolboxModel

    var body: some View {
        VStack(spacing: 0) {
            SettingRow("Open at login") {
                Toggle("Open at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.switch).controlSize(.small)
            }
            RowDivider()
            SettingRow("Show clicks in recordings") {
                Toggle("Show clicks in recordings", isOn: $model.showClicks).toggleStyle(.switch).controlSize(.small)
            }
            RowDivider()
            SettingRow("Drop files on the menu bar icon",
                       detail: "Videos go to Convert Video, images to Convert Image, links to Download Video.") {
                Toggle("Drop files on the menu bar icon", isOn: $model.menuBarDrop).toggleStyle(.switch).controlSize(.small)
            }
            if let updates = model.updates {
                RowDivider()
                UpdateSettings(updates: updates)
            }
            RowDivider()
            SettingRow("Screen recording",
                       detail: model.canRecordScreen
                           ? "Allowed. Captures, recordings and the eyedropper use it."
                           : "Not allowed yet: captures, recordings and the eyedropper need it.") {
                Button("Open System Settings") { model.openScreenRecordingSettings() }
                    .controlSize(.small)
            }
        }
    }
}

/// One switch per category (all its tools at once), then one per tool. A category with no tool
/// left loses its tab in the panel.
private struct ToolSwitches: View {
    @ObservedObject var model: ToolboxModel

    var body: some View {
        VStack(spacing: 0) {
            ForEach(ToolCategory.allCases, id: \.self) { category in
                RowDivider()
                categoryRow(category)
                ForEach(model.tools.filter { $0.category == category }) { tool in
                    toolRow(tool)
                }
            }
        }
    }

    private func categoryRow(_ category: ToolCategory) -> some View {
        let all = model.tools.filter { $0.category == category }
        let shown = all.filter { !model.isHidden($0) }.count
        return HStack(spacing: 8) {
            Circle().fill(category.accent.color).frame(width: 8, height: 8)
            Text(category.title).font(.system(size: 13, weight: .semibold))
            Text(shown == all.count ? "All shown" : shown == 0 ? "Hidden" : "\(shown) of \(all.count)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            Spacer(minLength: 8)
            Toggle(category.title, isOn: Binding(
                get: { shown > 0 },
                set: { model.setHidden(category, !$0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
        }
        .padding(.horizontal, KanifUI.margin)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .animation(KanifUI.moderate, value: shown)
    }

    private func toolRow(_ tool: Tool) -> some View {
        let hidden = model.isHidden(tool)
        return HStack(spacing: 10) {
            ToolIcon(spec: tool.icon, color: tool.category.accent)
                .scaleEffect(0.5)
                .frame(width: 24, height: 24)
                .opacity(hidden ? 0.4 : 1)
            Text(tool.name)
                .font(.system(size: 13))
                .foregroundStyle(hidden ? .secondary : .primary)
            Spacer(minLength: 8)
            Toggle(tool.name, isOn: Binding(get: { !hidden }, set: { model.setHidden(tool, !$0) }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
        .padding(.leading, KanifUI.margin + 2)
        .padding(.trailing, KanifUI.margin)
        .frame(height: 34)
        .animation(KanifUI.moderate, value: hidden)
    }
}
