import SwiftUI
import iStatsCore

/// Sidebar for the Settings window: a native `List(selection:)` in three groups
/// (General / Menu Bar / Alerts, one page per category, About). Monitors carry their category color,
/// and the ones that are turned off are dimmed.
/// Native list selection gives arrow-key navigation and VoiceOver row semantics for free.
struct SettingsSidebar: View {
    @Binding var selection: SettingsSection?
    let hasBattery: Bool
    let activeCategories: Set<MetricCategory>
    let hiddenCategories: Set<MetricCategory>

    init(
        selection: Binding<SettingsSection?>,
        hasBattery: Bool,
        activeCategories: Set<MetricCategory> = Set(MetricCategory.allCases),
        hiddenCategories: Set<MetricCategory> = []
    ) {
        self._selection = selection
        self.hasBattery = hasBattery
        self.activeCategories = activeCategories
        self.hiddenCategories = hiddenCategories
    }

    private var groups: [[SettingsSection]] {
        SettingsSection.groups(hasBattery: hasBattery, activeCategories: activeCategories)
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                SwiftUI.Section {
                    ForEach(group) { section in
                        row(for: section)
                        .tag(section)
                        .accessibilityIdentifier("settings.sidebar.\(section.storageKey)")
                    }
                } header: {
                    if index == 1 {
                        Text("Monitors")
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityLabel("Settings sections")
    }

    private func row(for section: SettingsSection) -> some View {
        var tint = Color(nsColor: .systemGray)
        var isOff = false
        if case .category(let category) = section {
            tint = CategoryPalette.color(for: category)
            isOff = hiddenCategories.contains(category)
        }
        return HStack(spacing: 8) {
            Image(systemName: section.symbolName(hasBattery: hasBattery))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                // Opaque underneath, so the icon stays readable on the blue selected row.
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.opacity(0.16)))
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
                .accessibilityHidden(true)
            Text(section.title(hasBattery: hasBattery))
            Spacer(minLength: 0)
            if isOff {
                Text("Off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(isOff ? 0.6 : 1)
    }
}
