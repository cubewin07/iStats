import SwiftUI
import AppKit
import iStatsCore

/// The lower part of the popover: who was busy at the playhead, or the open lane's full specs.
struct AppsSection: View {
    @ObservedObject var model: TimelineModel
    let coordinator: MetricsCoordinator
    @ObservedObject var preferences: PreferencesStore
    let open: MetricCategory?
    @Binding var showsDetails: Bool

    static let rowHeight: CGFloat = 24
    static let rowCount = 4

    /// macOS offers no public per-app network counters, so that lane only has specs.
    private var hasApps: Bool { open != .network }
    private var isShowingDetails: Bool { open != nil && (showsDetails || !hasApps) }

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.xs) {
            HStack(spacing: Instrument.Space.l) {
                if hasApps {
                    tab(title, isSelected: !isShowingDetails) { showsDetails = false }
                }
                if open != nil {
                    tab("Details", isSelected: isShowingDetails) { showsDetails = true }
                }
                Spacer(minLength: 0)
            }
            .frame(height: 18)

            Group {
                if isShowingDetails, let open {
                    ScrollView(.vertical, showsIndicators: false) {
                        LaneDetails(category: open, coordinator: coordinator, preferences: preferences, updated: model.snapshot.now)
                    }
                } else {
                    apps
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: Self.rowHeight * CGFloat(Self.rowCount), alignment: .topLeading)
        }
    }

    private var title: String {
        switch open {
        case .memory?: return "Using memory"
        case .gpu?: return "Using the GPU"
        case .disk?: return "Using the disk"
        case .power?: return "Using energy"
        default: return "Busiest apps"
        }
    }

    private func tab(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(isSelected ? Instrument.Typography.captionStrong : Instrument.Typography.caption)
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    @ViewBuilder
    private var apps: some View {
        let apps = model.apps(for: open)
        if apps.isEmpty {
            Text(emptyText)
                .font(Instrument.Typography.body)
                .foregroundStyle(.secondary)
                .frame(height: Self.rowHeight)
        } else {
            VStack(spacing: 0) {
                ForEach(apps.prefix(Self.rowCount)) { app in
                    AppRow(app: app, value: LaneReadout.appValue(app.value, category: open, preferences: preferences))
                }
            }
        }
    }

    private var emptyText: String {
        if model.playhead != nil {
            return preferences.recordsAppHistory ? "No apps were recorded then" : "App history is turned off in Settings"
        }
        return coordinator.latestProcesses == nil ? "Looking at running apps" : "No app stands out"
    }
}

/// Icon, name and share. Pointing at it offers what can be done about the app.
private struct AppRow: View {
    let app: AppUse
    let value: String

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Instrument.Space.m) {
            Group {
                if let icon = ProcessIconCache.shared.icon(for: app.pid, bundleID: app.bundleID, appPath: app.appPath) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "terminal")
                        .font(Instrument.Typography.icon(Instrument.Icon.regular))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            Text(app.name)
                .font(Instrument.Typography.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: Instrument.Space.m)
            if isHovered {
                if app.appPath != nil {
                    HeaderButton(systemImage: "folder", label: "Show \(app.name) in Finder", action: showInFinder)
                }
                HeaderButton(systemImage: "waveform.path.ecg", label: "Open Activity Monitor", action: openActivityMonitor)
            }
            Text(value)
                .font(Instrument.Typography.laneValue)
        }
        .frame(height: AppsSection.rowHeight)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(app.name), \(value)")
        .accessibilityAction(named: "Show in Finder", showInFinder)
        .accessibilityAction(named: "Open Activity Monitor", openActivityMonitor)
    }

    private func showInFinder() {
        guard let path = app.appPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: PanelQuickAction.activityMonitorPath))
    }
}
