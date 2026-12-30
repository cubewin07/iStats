import SwiftUI
import AppKit
import iStatsCore

/// Cached icon loader for process rows (Task 8.9 / Task 8.5.7 / fixes B12).
/// Caches both resolved icons and misses (non-app processes) so repeated renders never re-query AppKit on the main thread.
@MainActor
public final class ProcessIconCache {
    private enum CacheEntry {
        case icon(NSImage)
        case miss
    }

    public static let shared = ProcessIconCache()
    private var cache: [String: CacheEntry] = [:]
    private let maxEntries: Int
    private let resolver: (Int32) -> NSImage?

    internal init(
        maxEntries: Int = 512,
        resolver: @escaping (Int32) -> NSImage? = { pid in
            NSRunningApplication(processIdentifier: pid)?.icon
        }
    ) {
        self.maxEntries = maxEntries
        self.resolver = resolver
    }

    /// Prefers the app bundle's own icon: a helper's pid has none.
    public func icon(for pid: Int32, bundleID: String?, appPath: String?) -> NSImage? {
        guard let appPath else { return icon(for: pid, bundleID: bundleID) }
        let key = "path:\(appPath)"
        if case .icon(let image)? = cache[key] { return image }
        if cache.count >= maxEntries { cache.removeAll(keepingCapacity: true) }
        let image = NSWorkspace.shared.icon(forFile: appPath)
        cache[key] = .icon(image)
        return image
    }

    public func icon(for pid: Int32, bundleID: String?) -> NSImage? {
        let key = Self.cacheKey(pid: pid, bundleID: bundleID)
        if let entry = cache[key] {
            switch entry {
            case .icon(let image):
                return image
            case .miss:
                return nil
            }
        }

        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }

        if let icon = resolver(pid) {
            cache[key] = .icon(icon)
            return icon
        } else {
            cache[key] = .miss
            return nil
        }
    }

    internal func hasCachedEntry(for pid: Int32, bundleID: String?) -> Bool {
        cache[Self.cacheKey(pid: pid, bundleID: bundleID)] != nil
    }

    internal var cachedEntryCount: Int {
        cache.count
    }

    private static func cacheKey(pid: Int32, bundleID: String?) -> String {
        if let bundleID, !bundleID.isEmpty {
            return "bundle:\(bundleID)"
        }
        return "pid:\(pid)"
    }
}

/// 16×16 pt process icon with fallback to SF Symbol gearshape.
public struct ProcessIconView: View {
    public let pid: Int32
    public let bundleID: String?
    public let appPath: String?

    public init(pid: Int32, bundleID: String? = nil, appPath: String? = nil) {
        self.pid = pid
        self.bundleID = bundleID
        self.appPath = appPath
    }

    public var body: some View {
        if let nsImage = ProcessIconCache.shared.icon(for: pid, bundleID: bundleID, appPath: appPath) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFit()
                .frame(width: 16, height: 16)
                .cornerRadius(3)
        } else {
            Image(systemName: "gearshape")
                .font(Instrument.Typography.icon(Instrument.Icon.regular, weight: .regular))
                .foregroundColor(.secondary)
                .frame(width: 16, height: 16)
        }
    }
}

/// The busiest apps for one resource. Helpers count towards the app they belong to.
public struct TopConsumersModule: View {
    public let criterion: ProcessSortCriterion
    /// Nil until the first process sample arrives.
    public let processes: [ProcessInfoItem]?
    public let sparklines: [Int32: [Double]]
    public let standard: Units.ByteUnitStandard
    /// Overrides for panels that show another resource's apps as context.
    public let title: String
    public let rowCount: Int
    /// The panel showing the list, when it is not the CPU panel.
    public let tintCategory: MetricCategory?

    @Environment(\.motionPolicy) private var motionPolicy

    public init(
        criterion: ProcessSortCriterion,
        processes: [ProcessInfoItem]?,
        sparklines: [Int32: [Double]] = [:],
        standard: Units.ByteUnitStandard = .iec,
        title: String? = nil,
        limit: Int? = nil,
        tintCategory: MetricCategory? = nil
    ) {
        self.tintCategory = tintCategory
        self.criterion = criterion
        self.processes = processes
        self.sparklines = sparklines
        self.standard = standard
        self.title = title ?? Self.title(for: criterion)
        self.rowCount = limit ?? Self.rowCount(for: criterion)
    }

    public var body: some View {
        let rows = Array((processes ?? []).filter { Self.isBusy($0, by: criterion) }.prefix(rowCount))

        return Section(title, glossaryKey: criterion == .energy ? .appEnergy : nil) {
            // One core at 100% reads 100%, as in Activity Monitor.
            if criterion == .cpu {
                Text("100% = one core")
                    .font(Instrument.Typography.micro)
                    .foregroundStyle(.tertiary)
            }
        } content: {
            VStack(spacing: Instrument.Space.s) {
                if rows.isEmpty {
                    Text(processes == nil ? "Measuring apps…" : Self.emptyText(for: criterion))
                        .font(Instrument.Typography.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: 20)
                }
                let largest = rows.map { Self.amount($0, by: criterion) }.max() ?? 0
                ForEach(rows) { item in
                    row(item, share: largest > 0 ? Self.amount(item, by: criterion) / largest : 0)
                }
            }
            // The list keeps its height, so the panel does not jump as apps come and go.
            .frame(height: Self.listHeight(rows: rowCount), alignment: .top)
            .animation(motionPolicy == .frozen ? nil : Motion.smooth, value: rows.map(\.pid))
        }
    }

    private func row(_ item: ProcessInfoItem, share: Double) -> some View {
        HStack(spacing: Instrument.Space.m) {
            ProcessIconView(pid: item.pid, bundleID: item.bundleID, appPath: item.appPath)

            Text(item.name)
                .font(Instrument.Typography.body)
                .foregroundColor(.primary)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: Instrument.Space.s)

            if criterion == .cpu, let history = sparklines[item.pid], history.count >= 2 {
                microSparkline(history: history, color: CategoryPalette.color(for: .cpu))
                    .frame(width: 40, height: 12)
            }

            Text(Self.valueText(item, by: criterion, standard: standard))
                .font(Instrument.Typography.value)
                .foregroundColor(.primary)
                .frame(minWidth: 48, alignment: .trailing)
                .fixedSize()
        }
        .frame(height: 20)
        // Bar as long as the app's share of the busiest one, so the list also reads as a chart.
        .background(alignment: .leading) {
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: Instrument.Radius.chip, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: max(24, proxy.size.width * CGFloat(min(1, max(0, share)))))
                    .animation(motionPolicy == .frozen ? nil : Motion.smooth, value: share)
            }
            .padding(.horizontal, -Instrument.Space.xs)
            .padding(.vertical, -Instrument.Space.xxs)
        }
        .contentShape(Rectangle())
        .contextMenu {
            if let path = item.appPath {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            Button("Open Activity Monitor") {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        }
        .accessibilityElement(children: .combine)
        .transition(.opacity)
    }

    private var tint: Color {
        switch criterion {
        case .cpu: return CategoryPalette.color(for: tintCategory ?? .cpu)
        case .memory: return CategoryPalette.color(for: .memory)
        case .gpu: return CategoryPalette.color(for: .gpu)
        case .disk: return CategoryPalette.color(for: .disk)
        case .energy: return CategoryPalette.color(for: .power)
        }
    }

    // MARK: - Content rules

    static func amount(_ item: ProcessInfoItem, by criterion: ProcessSortCriterion) -> Double {
        switch criterion {
        case .cpu: return item.cpuPercent
        case .memory: return Double(item.memoryBytes)
        case .gpu: return item.gpuPercent
        case .disk: return item.diskBytesPerSec
        case .energy: return item.energyWatts
        }
    }

    static func rowCount(for criterion: ProcessSortCriterion) -> Int {
        criterion == .cpu || criterion == .memory ? 5 : 3
    }

    static func listHeight(rows count: Int) -> CGFloat {
        let rows = CGFloat(count)
        return rows * 20 + (rows - 1) * Instrument.Space.s
    }

    static func title(for criterion: ProcessSortCriterion) -> String {
        switch criterion {
        case .cpu, .memory: return "Top Apps"
        case .gpu: return "Apps Using the GPU"
        case .disk: return "Apps Using the Disk"
        case .energy: return "Apps Using Energy"
        }
    }

    static func emptyText(for criterion: ProcessSortCriterion) -> String {
        switch criterion {
        case .cpu, .memory: return "Measuring apps…"
        case .gpu: return "No app is using the GPU right now."
        case .disk: return "No app is reading or writing right now."
        case .energy: return "Nothing is drawing much power right now."
        }
    }

    /// Hides rows that would read as zero.
    static func isBusy(_ item: ProcessInfoItem, by criterion: ProcessSortCriterion) -> Bool {
        switch criterion {
        case .cpu: return item.cpuPercent >= 0.05
        case .memory: return item.memoryBytes > 0
        case .gpu: return item.gpuPercent >= 0.5
        case .disk: return item.diskBytesPerSec >= 1024
        case .energy: return item.energyWatts >= 0.01
        }
    }

    static func valueText(_ item: ProcessInfoItem, by criterion: ProcessSortCriterion, standard: Units.ByteUnitStandard) -> String {
        switch criterion {
        case .cpu: return String(format: item.cpuPercent < 10 ? "%.1f%%" : "%.0f%%", item.cpuPercent)
        case .memory: return Units.formatBytesCompact(item.memoryBytes, standard: standard)
        case .gpu: return String(format: "%.0f%%", item.gpuPercent)
        case .disk: return Units.formatCompactRate(item.diskBytesPerSec, standard: standard)
        case .energy: return String(format: "%.2f W", item.energyWatts)
        }
    }

    @ViewBuilder
    private func microSparkline(history: [Double], color: Color) -> some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let maxVal = max(1.0, LiveChartMath.computeMaxBound(values: history))
            guard history.count >= 2, maxVal > 0 else { return }

            let step = w / CGFloat(history.count - 1)
            let points = history.enumerated().map { idx, val in
                LiveChartMath.Point2D(
                    x: Double(CGFloat(idx) * step),
                    y: Double(h * (1.0 - CGFloat(max(0.0, min(maxVal, val)) / maxVal)))
                )
            }
            let segments = LiveChartMath.smoothSegments(points: points)

            var path = Path()
            if let first = segments.first {
                path.move(to: CGPoint(x: first.start.x, y: first.start.y))
                for seg in segments {
                    path.addCurve(
                        to: CGPoint(x: seg.end.x, y: seg.end.y),
                        control1: CGPoint(x: seg.control1.x, y: seg.control1.y),
                        control2: CGPoint(x: seg.control2.x, y: seg.control2.y)
                    )
                }
            }
            context.stroke(path, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        }
    }
}

