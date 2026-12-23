import SwiftUI
import AppKit
import iStatsCore

// MARK: - Layout & Type Tokens

/// Shared geometry for every popover, so panels never drift apart in width, padding or radius.
public enum PopoverMetrics {
    public static let width: CGFloat = 330
    public static let padding: CGFloat = 14
    public static let sectionSpacing: CGFloat = 10
    public static let cardPadding: CGFloat = 10
    public static let cardRadius: CGFloat = 10
    public static let tileRadius: CGFloat = 8
    /// Tallest a scrolling list may grow inside a popover.
    public static let listMaxHeight: CGFloat = 180
}

/// Shared type scale. Nothing in a popover is set smaller than 10pt.
public enum PopoverFont {
    public static let hero = Font.system(size: 28, weight: .bold, design: .rounded).monospacedDigit()
    public static let value = Font.system(size: 15, weight: .semibold, design: .rounded).monospacedDigit()
    public static let title = Font.system(size: 13, weight: .bold)
    public static let section = Font.system(size: 11, weight: .semibold)
    public static let row = Font.system(size: 11, weight: .regular)
    public static let rowValue = Font.system(size: 11, weight: .semibold).monospacedDigit()
    public static let caption = Font.system(size: 10, weight: .regular).monospacedDigit()
}

// MARK: - Color

extension Color {
    /// A color with separately chosen steps for light and dark appearances (0xRRGGBB).
    static func popoverAdaptive(light: UInt32, dark: UInt32) -> Color {
        @Sendable func component(_ hex: UInt32, _ shift: UInt32) -> CGFloat {
            CGFloat((hex >> shift) & 0xFF) / 255.0
        }
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: component(hex, 16),
                green: component(hex, 8),
                blue: component(hex, 0),
                alpha: 1.0
            )
        })
    }
}

/// Series colors for charts and segmented bars.
///
/// The order is chosen so neighbors stay distinguishable with color vision deficiency in both
/// appearances. Assign in order; do not reuse the status colors here.
public enum PopoverPalette {
    public static let series1 = Color.popoverAdaptive(light: 0x257DE0, dark: 0x338CED)
    public static let series2 = Color.popoverAdaptive(light: 0xF47230, dark: 0xE76624)
    public static let series3 = Color.popoverAdaptive(light: 0x00B894, dark: 0x00A888)
    public static let series4 = Color.popoverAdaptive(light: 0xF2A600, dark: 0xD28E05)
    /// Unfilled part of a meter, ring or segmented bar.
    public static let track = Color.primary.opacity(0.10)
}

extension StatusLevel {
    /// Status color for text. The plain system yellow, green and orange are too light to read on
    /// a light popover, so text uses steps that keep at least 4.5:1 contrast.
    public var textColor: Color {
        switch self {
        case .fine: return .popoverAdaptive(light: 0x176B2C, dark: 0x32D74B)
        case .elevated: return .popoverAdaptive(light: 0x735200, dark: 0xFFD60A)
        case .warning: return .popoverAdaptive(light: 0x924300, dark: 0xFF9F0A)
        case .critical: return .popoverAdaptive(light: 0xB3150F, dark: 0xFF7B74)
        }
    }
}

extension StatusLevel {
    /// Status color for meters, rings and other fills. Lighter than `textColor`, and still at
    /// least 3:1 against the card in both appearances.
    public var fillColor: Color {
        switch self {
        case .fine: return .popoverAdaptive(light: 0x2A9444, dark: 0x30C552)
        case .elevated: return .popoverAdaptive(light: 0xA87B00, dark: 0xE5BD0A)
        case .warning: return .popoverAdaptive(light: 0xCF6A00, dark: 0xF5920A)
        case .critical: return .popoverAdaptive(light: 0xD63027, dark: 0xFF5F57)
        }
    }
}

extension MetricCategory {
    var popoverTitle: String {
        switch self {
        case .cpu: return "CPU"
        case .memory: return "Memory"
        case .gpu: return "GPU"
        case .thermal: return "Temperature"
        case .fan: return "Fans"
        case .network: return "Network"
        case .disk: return "Disk"
        case .power: return "Battery & Power"
        }
    }

    var accentColor: Color {
        switch self {
        case .cpu: return .blue
        case .memory: return .green
        case .gpu: return .purple
        case .thermal: return .orange
        case .fan: return .cyan
        case .network: return .teal
        case .disk: return .indigo
        case .power: return .green
        }
    }

    var popoverIconName: String {
        switch self {
        case .cpu: return "cpu"
        case .memory: return "memorychip"
        case .thermal: return "thermometer.medium"
        case .fan: return "fan"
        case .gpu: return "display"
        case .network: return "network"
        case .disk: return "internaldrive"
        case .power: return "bolt.fill"
        }
    }
}

// MARK: - Card Surface

private struct PopoverCardModifier: ViewModifier {
    let padding: CGFloat
    let radius: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(0.5))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
            )
    }
}

extension View {
    /// The one card surface used by every popover section.
    func popoverCard(
        padding: CGFloat = PopoverMetrics.cardPadding,
        radius: CGFloat = PopoverMetrics.cardRadius
    ) -> some View {
        modifier(PopoverCardModifier(padding: padding, radius: radius))
    }
}

// MARK: - Section Header

/// Card heading with an optional trailing summary.
public struct PopoverSectionHeader: View {
    public let title: String
    public let trailing: String?

    public init(_ title: String, trailing: String? = nil) {
        self.title = title
        self.trailing = trailing
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(PopoverFont.section)
                .foregroundColor(.primary)
            Spacer(minLength: 4)
            if let trailing = trailing {
                Text(trailing)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Hero Readout

/// The single most important number in a popover, with an optional illustration beside it.
public struct HeroReadout<Accessory: View>: View {
    public let label: String
    public let value: String?
    public let detail: String?
    private let accessory: Accessory

    public init(
        label: String,
        value: String?,
        detail: String? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.label = label
        self.value = value
        self.detail = detail
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            accessory
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(PopoverFont.section)
                    .foregroundColor(.secondary)
                Text(value ?? "—")
                    .font(PopoverFont.hero)
                    .foregroundColor(value == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if let detail = detail {
                    Text(detail)
                        .font(PopoverFont.row)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue([value ?? "Not reported", detail].compactMap { $0 }.joined(separator: ", "))

            Spacer(minLength: 0)
        }
    }
}

extension HeroReadout where Accessory == EmptyView {
    public init(label: String, value: String?, detail: String? = nil) {
        self.init(label: label, value: value, detail: detail) { EmptyView() }
    }
}

/// Tinted symbol tile used as a hero accessory when there is no illustration.
public struct SymbolTile: View {
    public let systemName: String
    public let tint: Color
    public let size: CGFloat

    public init(systemName: String, tint: Color, size: CGFloat = 48) {
        self.systemName = systemName
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.2)
                .fill(tint.opacity(0.15))
            Image(systemName: systemName)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundColor(tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Stat Tiles

/// A small labelled value. `nil` reads as "not reported", never as zero.
public struct StatTile: View {
    public let label: String
    public let value: String?
    public let detail: String?
    public let swatch: Color?
    public let fraction: Double?

    public init(
        _ label: String,
        value: String?,
        detail: String? = nil,
        swatch: Color? = nil,
        fraction: Double? = nil
    ) {
        self.label = label
        self.value = value
        self.detail = detail
        self.swatch = swatch
        self.fraction = fraction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if let swatch = swatch {
                    Circle().fill(swatch).frame(width: 7, height: 7)
                }
                Text(label)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(value ?? "—")
                .font(PopoverFont.value)
                .foregroundColor(value == nil ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let fraction = fraction {
                LevelMeter(fraction: fraction, color: swatch ?? PopoverPalette.series1, height: 5)
                    .padding(.vertical, 1)
            }
            if let detail = detail {
                Text(detail)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .popoverCard(padding: 8, radius: PopoverMetrics.tileRadius)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([value ?? "Not reported", detail].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Lays stat tiles out side by side at equal width and height.
public struct StatTileRow<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) { content }
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Meters

/// A horizontal fill meter with optional threshold ticks. Decorative: always pair with text.
public struct LevelMeter: View {
    public let fraction: Double?
    public let color: Color
    public let height: CGFloat
    public let markers: [Double]

    public init(fraction: Double?, color: Color, height: CGFloat = 6, markers: [Double] = []) {
        self.fraction = fraction
        self.color = color
        self.height = height
        self.markers = markers
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(PopoverPalette.track)
                if let fraction = fraction, fraction > 0 {
                    Capsule()
                        .fill(color)
                        .frame(width: max(height, geo.size.width * CGFloat(min(fraction, 1.0))))
                }
                ForEach(markers, id: \.self) { marker in
                    Rectangle()
                        .fill(Color.primary.opacity(0.45))
                        .frame(width: 1, height: height)
                        .offset(x: geo.size.width * CGFloat(min(max(marker, 0.0), 1.0)))
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// A label, value and meter on one block. The meter is empty when the value is not reported.
public struct MeterRow: View {
    public let label: String
    public let value: String?
    public let detail: String?
    public let fraction: Double?
    public let color: Color
    public let markers: [Double]

    public init(
        _ label: String,
        value: String?,
        detail: String? = nil,
        fraction: Double?,
        color: Color,
        markers: [Double] = []
    ) {
        self.label = label
        self.value = value
        self.detail = detail
        self.fraction = fraction
        self.color = color
        self.markers = markers
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(label)
                    .font(PopoverFont.row)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(value ?? "Not reported")
                    .font(value == nil ? PopoverFont.row : PopoverFont.rowValue)
                    .foregroundColor(value == nil ? .secondary : .primary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            LevelMeter(fraction: fraction, color: color, markers: markers)
            if let detail = detail {
                Text(detail)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([value ?? "Not reported", detail].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A single-value radial gauge with centered content.
public struct RingGauge<Center: View>: View {
    public let fraction: Double?
    public let color: Color
    public let size: CGFloat
    public let lineWidth: CGFloat
    private let center: Center

    public init(
        fraction: Double?,
        color: Color,
        size: CGFloat = 104,
        lineWidth: CGFloat = 10,
        @ViewBuilder center: () -> Center
    ) {
        self.fraction = fraction
        self.color = color
        self.size = size
        self.lineWidth = lineWidth
        self.center = center()
    }

    public var body: some View {
        ZStack {
            Circle()
                .stroke(PopoverPalette.track, lineWidth: lineWidth)
            if let fraction = fraction, fraction > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(fraction, 1.0)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            center
        }
        .frame(width: size, height: size)
        .padding(lineWidth / 2)
    }
}

/// Value and caption stacked for the middle of a `RingGauge`.
public struct RingCaption: View {
    public let value: String?
    public let caption: String

    public init(value: String?, caption: String) {
        self.value = value
        self.caption = caption
    }

    public var body: some View {
        VStack(spacing: 0) {
            Text(value ?? "—")
                .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundColor(value == nil ? .secondary : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(caption)
                .font(PopoverFont.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: 78)
    }
}

/// One slice of a `SegmentedBar`.
public struct BarSegment: Identifiable {
    public let label: String
    public let value: Double
    public let text: String
    public let color: Color
    public var id: String { label }

    public init(label: String, value: Double, text: String, color: Color) {
        self.label = label
        self.value = value
        self.text = text
        self.color = color
    }
}

/// A part-to-whole bar. Segments are normalized to their own sum, so they always fill the bar
/// exactly and match the rows listed beneath it.
public struct SegmentedBar: View {
    public let segments: [BarSegment]
    public let height: CGFloat

    public init(segments: [BarSegment], height: CGFloat = 12) {
        self.segments = segments
        self.height = height
    }

    public var body: some View {
        let visible = segments.filter { $0.value > 0 }
        let sum = visible.reduce(0.0) { $0 + $1.value }
        GeometryReader { geo in
            let gaps = CGFloat(max(visible.count - 1, 0)) * 2
            let available = max(0, geo.size.width - gaps)
            HStack(spacing: 2) {
                ForEach(visible) { segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: available * CGFloat(segment.value / sum))
                }
            }
        }
        .frame(height: height)
        .background(PopoverPalette.track)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .accessibilityHidden(true)
    }
}

/// A part-to-whole ring for the same data as `SegmentedBar`.
public struct SegmentedRing<Center: View>: View {
    public let segments: [BarSegment]
    public let size: CGFloat
    public let lineWidth: CGFloat
    private let center: Center

    public init(
        segments: [BarSegment],
        size: CGFloat = 112,
        lineWidth: CGFloat = 14,
        @ViewBuilder center: () -> Center
    ) {
        self.segments = segments
        self.size = size
        self.lineWidth = lineWidth
        self.center = center()
    }

    private struct Arc: Identifiable {
        let id: String
        let start: Double
        let end: Double
        let color: Color
    }

    private var arcs: [Arc] {
        let visible = segments.filter { $0.value > 0 }
        let sum = visible.reduce(0.0) { $0 + $1.value }
        guard sum > 0 else { return [] }
        let gap = visible.count > 1 ? 0.006 : 0
        var position = 0.0
        return visible.map { segment in
            let share = segment.value / sum
            defer { position += share }
            return Arc(
                id: segment.id,
                start: position + gap / 2,
                end: max(position + gap / 2, position + share - gap / 2),
                color: segment.color
            )
        }
    }

    public var body: some View {
        ZStack {
            ForEach(arcs) { arc in
                Circle()
                    .trim(from: CGFloat(arc.start), to: CGFloat(arc.end))
                    .stroke(arc.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt))
                    .rotationEffect(.degrees(-90))
            }
            center
        }
        .frame(width: size, height: size)
        .padding(lineWidth / 2)
    }
}

// MARK: - Rows

/// Label on the left, value on the right, with an optional legend swatch.
public struct KeyValueRow: View {
    public let label: String
    public let value: String?
    public let secondary: String?
    public let swatch: Color?

    public init(_ label: String, value: String?, secondary: String? = nil, swatch: Color? = nil) {
        self.label = label
        self.value = value
        self.secondary = secondary
        self.swatch = swatch
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let swatch = swatch {
                RoundedRectangle(cornerRadius: 2).fill(swatch).frame(width: 8, height: 8)
            }
            Text(label)
                .font(PopoverFont.row)
                .foregroundColor(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value ?? "Not reported")
                .font(value == nil ? PopoverFont.row : PopoverFont.rowValue)
                .foregroundColor(value == nil ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            if let secondary = secondary {
                Text(secondary)
                    .font(PopoverFont.caption)
                    .foregroundColor(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue([value ?? "Not reported", secondary].compactMap { $0 }.joined(separator: ", "))
    }
}

/// A key/value row that copies its value on click and confirms in place.
public struct CopyableRow: View {
    public let label: String
    public let value: String?

    @State private var didCopy = false
    @State private var isHovering = false
    @State private var copyToken = 0

    public init(_ label: String, value: String?) {
        self.label = label
        self.value = value
    }

    public var body: some View {
        if let value = value, !value.isEmpty {
            Button(action: { copy(value) }) {
                HStack(spacing: 6) {
                    Text(label)
                        .font(PopoverFont.row)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(didCopy ? "Copied" : value)
                        .font(PopoverFont.rowValue)
                        .foregroundColor(didCopy ? StatusLevel.fine.textColor : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .layoutPriority(1)
                    Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10))
                        .foregroundColor(didCopy ? StatusLevel.fine.textColor : .secondary)
                        .frame(width: 12)
                        .opacity(didCopy || isHovering ? 1.0 : 0.55)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help("Copy \(label)")
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityHint("Copies the value")
        } else {
            KeyValueRow(label, value: nil)
        }
    }

    private func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        didCopy = true
        copyToken += 1
        let token = copyToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if copyToken == token { didCopy = false }
        }
    }
}

/// A short explanation with a status icon.
public struct PopoverNote: View {
    public let title: String
    public let message: String
    public let level: StatusLevel

    public init(title: String, message: String, level: StatusLevel = .fine) {
        self.title = title
        self.message = message
        self.level = level
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: level.iconName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(level.textColor)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(PopoverFont.section)
                    .foregroundColor(.primary)
                Text(message)
                    .font(PopoverFont.row)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .popoverCard()
        .accessibilityElement(children: .combine)
    }
}

/// Centered placeholder for a popover or section that has nothing to show, and why.
public struct PopoverEmptyState: View {
    public let systemName: String
    public let title: String
    public let message: String?

    public init(systemName: String, title: String, message: String? = nil) {
        self.systemName = systemName
        self.title = title
        self.message = message
    }

    public var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemName)
                .font(.system(size: 22, weight: .medium))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(PopoverFont.title)
                .foregroundColor(.primary)
            if let message = message {
                Text(message)
                    .font(PopoverFont.row)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .popoverCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Bounded List

/// Keeps long lists from growing a popover past the screen. Short lists lay out at their natural
/// height; only longer ones scroll.
public struct BoundedList<Content: View>: View {
    public let count: Int
    public let rowHeight: CGFloat
    private let content: Content

    public init(count: Int, rowHeight: CGFloat, @ViewBuilder content: () -> Content) {
        self.count = count
        self.rowHeight = rowHeight
        self.content = content()
    }

    public var body: some View {
        if CGFloat(count) * rowHeight > PopoverMetrics.listMaxHeight {
            ScrollView(.vertical, showsIndicators: true) {
                content.padding(.trailing, 10)
            }
            .frame(height: PopoverMetrics.listMaxHeight)
        } else {
            content
        }
    }
}

// MARK: - Formatting

enum PopoverFormat {
    static func percent(_ value: Double) -> String {
        String(format: "%.0f%%", value)
    }

    static func watts(_ value: Double) -> String {
        String(format: value >= 100 ? "%.0f W" : "%.1f W", value)
    }

    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : plural ?? singular + "s")"
    }

    /// Hours and minutes for battery estimates, such as "3h 20m" or "45m".
    static func hoursMinutes(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int(interval / 60))
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}
