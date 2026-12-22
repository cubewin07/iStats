import SwiftUI
import iStatsCore

// MARK: - Popover State

/// What a popover can truthfully say about its category right now.
public enum PopoverState: Equatable {
    /// A live reading and what it means.
    case live(MetricVerdict)
    /// Sampling is paused; any values shown are the last ones read.
    case paused
    /// The category is switched off in Settings.
    case disabled
    /// The hardware or OS did not provide a reading, with the sampler's reason.
    case unavailable(reason: String)
    /// Sampling is on but the first reading has not arrived.
    case waiting

    /// Picks the state a popover shows. Off and paused come before any reading, because values left
    /// over from before must not look live.
    public static func resolve(
        isEnabled: Bool,
        isPaused: Bool,
        verdict: MetricVerdict?,
        unavailableReason: String?
    ) -> PopoverState {
        if !isEnabled { return .disabled }
        if isPaused { return .paused }
        if let verdict = verdict { return .live(verdict) }
        if let reason = unavailableReason { return .unavailable(reason: reason) }
        return .waiting
    }

    var badgeText: String {
        switch self {
        case .live(let verdict): return verdict.badgeText
        case .paused: return "Paused"
        case .disabled: return "Off"
        case .unavailable: return "Unavailable"
        case .waiting: return "Starting"
        }
    }

    var badgeIconName: String {
        switch self {
        case .live(let verdict): return verdict.level.iconName
        case .paused: return "pause.circle.fill"
        case .disabled: return "slash.circle"
        case .unavailable: return "questionmark.circle.fill"
        case .waiting: return "clock.fill"
        }
    }

    var badgeColor: Color {
        if case .live(let verdict) = self { return verdict.level.textColor }
        return .secondary
    }

    var sentence: String {
        switch self {
        case .live(let verdict): return verdict.dadSentence
        case .paused: return "Live updates are stopped"
        case .disabled: return "Monitoring is turned off"
        case .unavailable: return "No reading on this Mac right now"
        case .waiting: return "Taking the first reading…"
        }
    }
}

// MARK: - Status Badge

/// Status capsule. The icon shape changes with the level, so status never depends on color alone.
public struct PopoverStatusBadge: View {
    public let text: String
    public let iconName: String
    public let color: Color

    public init(text: String, iconName: String, color: Color) {
        self.text = text
        self.iconName = iconName
        self.color = color
    }

    public init(verdict: MetricVerdict) {
        self.init(text: verdict.badgeText, iconName: verdict.level.iconName, color: verdict.level.textColor)
    }

    public init(state: PopoverState) {
        self.init(text: state.badgeText, iconName: state.badgeIconName, color: state.badgeColor)
    }

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: iconName)
                .font(.system(size: 9, weight: .bold))
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Status")
        .accessibilityValue(text)
    }
}

// MARK: - Standard Popover Header

/// A unified header across all category popovers: what this is, what it means, how serious it is.
public struct PopoverHeaderView: View {
    public let category: MetricCategory
    public let title: String
    public let state: PopoverState

    public init(category: MetricCategory, title: String? = nil, state: PopoverState) {
        self.category = category
        self.title = title ?? category.popoverTitle
        self.state = state
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 7)
                    .fill(category.accentColor.opacity(0.15))
                Image(systemName: category.popoverIconName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(category.accentColor)
            }
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(PopoverFont.title)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityAddTraits(.isHeader)
                Text(state.sentence)
                    .font(PopoverFont.row)
                    .foregroundColor(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            PopoverStatusBadge(state: state)
        }
    }
}

// MARK: - Collapsible Disclosure Section

/// A standardized progressive disclosure container for diagnostic details.
///
/// The section owns its expansion state, and the whole header row is the click target.
public struct CollapsibleSection<Content: View>: View {
    public let title: String
    public let count: Int?
    private let content: () -> Content

    @State private var isExpanded: Bool
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        title: String,
        count: Int? = nil,
        startsExpanded: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.count = count
        self.content = content
        self._isExpanded = State(initialValue: startsExpanded)
    }

    private var heading: String {
        guard let count = count, count > 0 else { return title }
        return "\(title) (\(count))"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Text(heading)
                        .font(PopoverFont.section)
                        .foregroundColor(.primary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(isHovering ? 0.08 : 0.04))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .accessibilityLabel(heading)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hides the details" : "Shows the details")

            if isExpanded {
                content()
                    .transition(.opacity)
            }
        }
    }

    private func toggle() {
        if reduceMotion {
            isExpanded.toggle()
        } else {
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        }
    }
}
