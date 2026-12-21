import Foundation

/// The one-line answer at the top of Overview: is the Mac OK, and if not, why?
public struct HealthVerdict: Sendable, Equatable {
    public let title: String
    public let detail: String?
    public let status: StatusLevel
    public let category: MetricCategory?

    public static let allGood = HealthVerdict(title: "All good", detail: nil, status: .fine, category: nil)

    public init(title: String, detail: String?, status: StatusLevel, category: MetricCategory?) {
        self.title = title
        self.detail = detail
        self.status = status
        self.category = category
    }

    /// Picks the most severe tile at warning or above. `topProcess` names who is causing it.
    public static func make(
        tiles: [OverviewTileModel],
        topProcess: [MetricCategory: String] = [:],
        isPaused: Bool = false
    ) -> HealthVerdict {
        if isPaused {
            return HealthVerdict(title: "Paused", detail: "Readings are not updating", status: .elevated, category: nil)
        }
        var worst: OverviewTileModel?
        for tile in tiles where tile.status >= .warning {
            if let current = worst, current.status >= tile.status { continue }
            worst = tile
        }
        guard let worst else { return .allGood }
        return HealthVerdict(
            title: title(for: worst.category),
            detail: topProcess[worst.category],
            status: worst.status,
            category: worst.category.page
        )
    }

    private static func title(for category: MetricCategory) -> String {
        switch category {
        case .cpu: return "CPU is very busy"
        case .memory: return "Memory pressure is high"
        case .gpu: return "GPU is very busy"
        case .thermal: return "Running hot"
        case .fan: return "Fans are near maximum"
        case .network: return "Network problem"
        case .disk: return "Disk is nearly full"
        case .power: return "Battery needs attention"
        }
    }
}
