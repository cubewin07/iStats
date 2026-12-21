import SwiftUI
import AppKit
import iStatsCore

// Shared building blocks of the one-page popover (ADR 0013): monochrome, hairlines, no cards.

/// Natural height of the hosted page, reported to `MetricPanel` so the window can fit it.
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

/// The single accent used for charts and meters. Status colors are the only other hues.
public enum PageStyle {
    public static let accent = Color.accentColor
    public static let secondaryAccent = Color.accentColor.opacity(0.45)
    public static let horizontalPadding: CGFloat = Instrument.Space.xl

    public static func tint(for status: StatusLevel) -> Color {
        status >= .warning ? CategoryPalette.statusColor(for: status) : accent
    }

    public static func valueColor(for status: StatusLevel) -> Color {
        status >= .warning ? CategoryPalette.statusColor(for: status) : .primary
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

/// A titled block separated from the previous one by a hairline.
struct PageBlock<Content: View>: View {
    let title: String?
    var trailing: String?
    var term: MetricTerm?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, trailing: String? = nil, term: MetricTerm? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailing
        self.term = term
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.s) {
            Hairline()
            if let title {
                HStack(spacing: Instrument.Space.xs) {
                    Text(title)
                        .font(Instrument.Typography.captionStrong)
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    if let term {
                        InfoButton(term: term)
                    }
                    Spacer(minLength: Instrument.Space.m)
                    if let trailing {
                        Text(trailing)
                            .font(Instrument.Typography.micro)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, Instrument.Space.xxs)
            }
            content
        }
    }
}

/// Label on the left, value on the right.
struct ValueRow: View {
    let label: String
    let value: String
    var status: StatusLevel = .fine
    var copyable = false

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(Instrument.Typography.body)
                .foregroundStyle(.secondary)
            Spacer(minLength: Instrument.Space.m)
            valueText
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var valueText: some View {
        let text = Text(value)
            .font(Instrument.Typography.value)
            .foregroundStyle(PageStyle.valueColor(for: status))
            .lineLimit(1)
            .truncationMode(.middle)
        if copyable {
            text.copyable(text: value)
        } else {
            text
        }
    }
}

/// A thin proportional bar with a label and value.
struct MeterRow: View {
    let label: String
    let fraction: Double
    let value: String
    var status: StatusLevel = .fine
    var labelWidth: CGFloat = 76

    var body: some View {
        HStack(spacing: Instrument.Space.m) {
            Text(label)
                .font(Instrument.Typography.body)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: labelWidth, alignment: .leading)
            MeterTrack(fraction: fraction, color: PageStyle.tint(for: status))
            Text(value)
                .font(Instrument.Typography.value)
                .foregroundStyle(PageStyle.valueColor(for: status))
                .frame(minWidth: 52, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value)")
    }
}

struct MeterTrack: View {
    let fraction: Double
    var color: Color = PageStyle.accent

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule()
                    .fill(color)
                    .frame(width: max(0, proxy.size.width * min(1, max(0, fraction))))
            }
        }
        .frame(height: 4)
    }
}

/// One stacked bar plus a two-column legend.
struct CompositionBar: View {
    struct Part: Identifiable {
        let label: String
        let value: Double
        let text: String
        let color: Color
        var id: String { label }
    }

    let parts: [Part]

    var body: some View {
        let total = max(parts.reduce(0) { $0 + max(0, $1.value) }, 1)
        VStack(alignment: .leading, spacing: Instrument.Space.m) {
            GeometryReader { proxy in
                HStack(spacing: 1) {
                    ForEach(parts) { part in
                        Rectangle()
                            .fill(part.color)
                            .frame(width: max(0, proxy.size.width * CGFloat(max(0, part.value) / total) - 1))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 8)
            .background(Color.primary.opacity(0.08))
            .clipShape(Capsule())
            .accessibilityHidden(true)

            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: Instrument.Space.xl), GridItem(.flexible())],
                alignment: .leading,
                spacing: Instrument.Space.xs
            ) {
                ForEach(parts) { part in
                    HStack(spacing: Instrument.Space.s) {
                        Circle().fill(part.color).frame(width: 6, height: 6)
                        Text(part.label)
                            .font(Instrument.Typography.body)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: Instrument.Space.xs)
                        Text(part.text)
                            .font(Instrument.Typography.value)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Collapsed block for hardware specs and secondary numbers.
struct DetailDisclosure<Content: View>: View {
    let title: String
    @Binding var isExpanded: Bool
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Instrument.Space.s) {
            Hairline()
            Button {
                isExpanded.toggle()
            } label: {
                HStack {
                    Text(title)
                        .font(Instrument.Typography.captionStrong)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(Instrument.Typography.icon(Instrument.Icon.small, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, Instrument.Space.xxs)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")

            if isExpanded {
                content
            }
        }
    }
}

/// App icon, name and value for "who is using the most".
struct AppRow: View {
    let pid: Int32
    let bundleID: String?
    let name: String
    let value: String

    var body: some View {
        HStack(spacing: Instrument.Space.m) {
            Group {
                if let icon = ProcessIconCache.shared.icon(for: pid, bundleID: bundleID) {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.dashed")
                        .resizable()
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            Text(name)
                .font(Instrument.Typography.body)
                .lineLimit(1)
            Spacer(minLength: Instrument.Space.m)
            Text(value)
                .font(Instrument.Typography.value)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Small round header button.
struct HeaderButton: View {
    let systemImage: String
    let label: String
    var isOn = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(Instrument.Typography.icon(Instrument.Icon.medium, weight: .medium))
                .foregroundStyle(isOn ? PageStyle.accent : Color.secondary)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.primary.opacity(isHovered ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Centred explanation for unavailable or not-yet-read data.
struct PageNotice: View {
    let systemImage: String
    let text: String

    var body: some View {
        VStack(spacing: Instrument.Space.m) {
            Image(systemName: systemImage)
                .font(Instrument.Typography.icon(Instrument.Icon.large))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(Instrument.Typography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Instrument.Space.xxl)
        .accessibilityElement(children: .combine)
    }
}
