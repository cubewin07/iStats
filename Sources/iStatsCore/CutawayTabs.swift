/// The tabs of the Cutaway panels (`design.md` §5). The old panels keep `PopoverTab.supportedTabs` until 10.23.
public enum CutawayTabs {
    /// In the order they are shown. Empty for a panel that is a single page.
    public static func tabs(for destination: PanelDestination, hasBattery: Bool = true, hasFans: Bool = true) -> [PopoverTab] {
        guard let category = destination.category else { return [] }
        switch category {
        case .cpu, .memory, .gpu: return [.overview, .apps, .detail, .history]
        case .thermal, .network: return [.overview, .detail, .history]
        case .fan: return hasFans ? [.overview, .detail, .history] : []
        case .disk: return [.overview, .apps, .detail, .health, .history]
        case .power: return hasBattery ? [.overview, .charger, .apps, .health, .history] : [.overview, .apps, .history]
        }
    }

    public static func title(_ tab: PopoverTab, for category: MetricCategory) -> String {
        switch tab {
        case .overview: return "Now"
        case .apps: return "Apps"
        case .health: return "Health"
        case .charger: return "Charger"
        case .history: return "History"
        case .detail:
            switch category {
            case .thermal: return "Sensors"
            case .network: return "Connection"
            case .disk: return "Volumes"
            case .cpu, .memory, .gpu, .fan, .power: return "Details"
            }
        }
    }

    /// The saved tab if this panel still has it, and Now if not.
    public static func opening(
        _ saved: PopoverTab?, for destination: PanelDestination, hasBattery: Bool = true, hasFans: Bool = true
    ) -> PopoverTab {
        guard let saved, tabs(for: destination, hasBattery: hasBattery, hasFans: hasFans).contains(saved) else { return .overview }
        return saved
    }
}

/// The categories of the bottom bar with the short reading of each. The numbers are those of `OverviewTileModel`,
/// so they match every other place in the app.
public struct BottomBarReading: Equatable, Sendable {
    public let destination: PanelDestination
    public let name: String
    /// "34%", "—" without a reading, and empty during the first seconds.
    public let text: String
    public let alertCount: Int

    public init(destination: PanelDestination, name: String, text: String, alertCount: Int = 0) {
        self.destination = destination
        self.name = name
        self.text = text
        self.alertCount = alertCount
    }

    /// For VoiceOver, such as "Disk, 62%, 1 alert".
    public var spokenText: String {
        var parts = [name]
        if destination != .overview {
            if text == "—" { parts.append("no reading") } else if !text.isEmpty { parts.append(text) }
        }
        if alertCount > 0 { parts.append(alertCount == 1 ? "1 alert" : "\(alertCount) alerts") }
        return parts.joined(separator: ", ")
    }

    /// The order of the boards, with GPU beside Memory. The old interface keeps that of `MetricCategory.allCases`.
    public static let order: [MetricCategory] = [.cpu, .memory, .gpu, .thermal, .fan, .network, .disk, .power]

    /// Overview first, then the enabled categories. A Mac without a battery has no item for Power.
    public static func destinations(enabled: Set<MetricCategory>, hasBattery: Bool) -> [PanelDestination] {
        PanelDestination.strip(categories: order.filter { enabled.contains($0) && (hasBattery || $0 != .power) })
    }

    public static func text(
        for category: MetricCategory, reading: MetricReading?, availability: Availability?, hasBattery: Bool,
        units: OverviewUnitPreferences
    ) -> String {
        if reading == nil, availability == nil { return "" }
        let tile = OverviewTileModel.make(
            category: category, snapshot: reading, history: [], availability: availability, hasBattery: hasBattery, units: units)
        guard tile.hasData else { return "—" }
        switch (category, reading) {
        // Rounded like the number in the picture.
        case (.cpu, .cpu(let sample)): return percent(sample.value.totalUsage)
        case (.gpu, .gpu(let sample)): return sample.value.utilization.map(percent) ?? "—"
        // A share needs less room than gigabytes, and says more at a glance.
        case (.memory, .memory(let sample)):
            guard sample.value.total > 0 else { return "—" }
            return percent(Double(sample.value.used) / Double(sample.value.total) * 100)
        case (.disk, _):
            return tile.secondaryText.flatMap { $0.split(separator: " ").first.map(String.init) } ?? "—"
        case (.fan, .fan(let sample)) where sample.value.fans.isEmpty: return "None"
        case (.thermal, _): return tile.headline + "°"
        case (.network, .network(let sample)): return speed(sample.value, units)
        case (.fan, _), (.network, _): return tile.headline
        default: return tile.headline + "%"
        }
    }

    /// "↓ 12", "↓ 1.1" and "↓ 0.02": always in MB/s, or in Mbps, because there is no room for a unit that changes.
    private static func speed(_ network: NetworkSample, _ units: OverviewUnitPreferences) -> String {
        let bytes = network.totalBytesInPerSec
        guard bytes.isFinite, bytes >= 0 else { return "—" }
        let base = units.byteUnitStandard == .si || units.networkUnit == .bitsPerSecond ? 1000.0 : 1024.0
        let value = bytes * (units.networkUnit == .bitsPerSecond ? 8 : 1) / (base * base)
        return "↓ " + (value < 0.005 ? "0" : String(format: value < 0.095 ? "%.2f" : value < 9.95 ? "%.1f" : "%.0f", value))
    }

    private static func percent(_ value: Double) -> String {
        value.isFinite ? "\(Int(min(max(value, 0), 100).rounded()))%" : "—"
    }
}
