import SwiftUI
import AppKit
import iStatsCore

/// Natural height of the hosted view, reported to `MetricPanel` so the window can fit it.
public struct PanelContentHeightKey: PreferenceKey {
    public static let defaultValue: CGFloat = 0

    public static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

extension Notification.Name {
    static let openSettingsSection = SettingsSection.openNotificationName
}

/// Actions the popover takes outside itself.
@MainActor
public enum PanelChromeActions {
    /// Opens Settings on the section that matches `destination`.
    public static func openSettings(
        for destination: PanelDestination,
        closeTransientIfUnpinned: Bool = true,
        showPreferences: () -> Void = { PreferencesWindowController.shared.showPreferences() }
    ) {
        if closeTransientIfUnpinned && !PanelController.shared.isPinned(for: destination) {
            PanelController.shared.close()
        }
        showPreferences()
        NotificationCenter.default.post(
            name: .openSettingsSection,
            object: nil,
            userInfo: [PanelSettingsLink.sectionKey: PanelSettingsLink.section(for: destination)]
        )
    }

    public static func perform(_ quickAction: PanelQuickAction, destination: PanelDestination) {
        if !PanelController.shared.isPinned(for: destination) {
            PanelController.shared.close()
        }
        switch quickAction.target {
        case .activityMonitor:
            NSWorkspace.shared.open(URL(fileURLWithPath: PanelQuickAction.activityMonitorPath))
        case .systemSettings(let urlString):
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    public static func quitApp() {
        NSApp.terminate(nil)
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.1))
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

/// Small icon-only button.
struct HeaderButton: View {
    let systemImage: String
    let label: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(Instrument.Typography.icon(Instrument.Icon.medium, weight: .medium))
                .foregroundStyle(isHovered ? Color.primary : Color.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Colors of the timeline (ADR 0014): graphite, and one warm family that only ever means a problem.
enum TraceColor {
    static let calm = CategoryPalette.dynamicColor(lightHex: PaletteContrast.Hex.trace.light, darkHex: PaletteContrast.Hex.trace.dark)
    static let problem = CategoryPalette.dynamicColor(lightHex: PaletteContrast.Hex.traceProblem.light, darkHex: PaletteContrast.Hex.traceProblem.dark)
    static let critical = CategoryPalette.dynamicColor(lightHex: PaletteContrast.Hex.traceCritical.light, darkHex: PaletteContrast.Hex.traceCritical.dark)

    static func bar(_ status: StatusLevel) -> Color {
        switch status {
        case .fine, .elevated: return calm
        case .warning: return problem
        case .critical: return critical
        }
    }

    static func text(_ status: StatusLevel) -> Color {
        status >= .warning ? bar(status) : .primary
    }
}
