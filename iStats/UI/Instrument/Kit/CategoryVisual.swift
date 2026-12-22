import SwiftUI
import iStatsCore

/// The picture that belongs to one category. The Overview tile and the top of the category's
/// Now page draw the same one, so each category is recognizable by its shape and not only its color.
/// CPU and Network have none: their signature is the line graph.
public enum CategoryVisual: Sendable, Equatable {
    /// Memory: one cell per slice of RAM. Values are shares of the total, in the order app, wired, compressed, cached.
    case cells(app: Double, wired: Double, compressed: Double, cached: Double)
    /// GPU: recent utilization in percent, oldest first.
    case columns([Double])
    /// Temperature: recent peaks in °C, oldest first. Nil where nothing was recorded.
    case heat([Double?])
    case fans([Fan])
    /// Disk: recent bytes per second, oldest first. Reads go up, writes go down.
    case activity(reads: [Double], writes: [Double])
    /// Disk space in use, 0 to 1.
    case capacity(Double)
    /// Power use: recent watts, oldest first. Overview tile only.
    case draw([Double])
    /// Charge in percent, shown beside the big number.
    case battery(charge: Double, isCharging: Bool, symbol: String?)

    public struct Fan: Sendable, Equatable {
        public let name: String
        public let rpm: Int
        public let minRPM: Int?
        public let maxRPM: Int?

        public init(_ reading: FanReading, index: Int) {
            name = reading.name.isEmpty ? "Fan \(index + 1)" : reading.name
            rpm = reading.rpm
            minRPM = reading.minRPM
            maxRPM = reading.maxRPM
        }

        /// Share of the fan's own speed range, or nil when the range is unknown.
        var fraction: Double? {
            guard let minRPM, let maxRPM, maxRPM > minRPM else { return nil }
            return FanMath.fraction(rpm: rpm, min: minRPM, max: maxRPM)
        }
    }

    /// Size of a picture that sits beside the big number. Nil for pictures that get their own row,
    /// because they show something the number does not.
    var sizeBesideValue: CGSize? {
        if case .battery = self { return CGSize(width: 65, height: 30) }
        return nil
    }

    public static func memory(_ sample: MemorySample) -> CategoryVisual {
        let total = Double(max(1, sample.total))
        let app = sample.appMemory ?? (sample.used > sample.wired + sample.compressed ? sample.used - sample.wired - sample.compressed : 0)
        return .cells(
            app: Double(app) / total,
            wired: Double(sample.wired) / total,
            compressed: Double(sample.compressed) / total,
            cached: Double(sample.cached) / total
        )
    }

    /// Average peak per slot over the last `duration` seconds. Slots follow the clock rather than the
    /// sample count, because temperatures are read less often while no panel is open.
    public static func heat(points: [ChartPoint], duration: TimeInterval, slots: Int, now: Date) -> CategoryVisual {
        var sums = [Double](repeating: 0, count: slots)
        var counts = [Int](repeating: 0, count: slots)
        for point in points where point.value.isFinite {
            let age = now.timeIntervalSince1970 - point.timestamp
            guard age >= 0, age < duration else { continue }
            let slot = slots - 1 - Int(age / duration * Double(slots))
            sums[slot] += point.value
            counts[slot] += 1
        }
        return .heat(zip(sums, counts).map { $1 > 0 ? $0 / Double($1) : nil })
    }

    /// Fixed log scale for disk speed: 10 KB/s is the floor and 5 GB/s the top, so an idle disk looks idle.
    static func activityHeight(_ bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > 10_000 else { return 0 }
        return min(1, log10(bytesPerSecond / 10_000) / log10(5_000_000_000 / 10_000))
    }

    /// The newest `count` values, padded with nil on the left while history is still short.
    static func latest(_ values: [Double], _ count: Int) -> [Double?] {
        let tail = values.suffix(count).map { $0.isFinite ? Optional($0) : nil }
        return Array(repeating: nil, count: count - tail.count) + tail
    }
}

public struct CategoryVisualView: View {
    public let visual: CategoryVisual
    /// Tiles use the compact form without captions.
    public var isCompact: Bool
    public var isPaused: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    public init(visual: CategoryVisual, isCompact: Bool = false, isPaused: Bool = false) {
        self.visual = visual
        self.isCompact = isCompact
        self.isPaused = isPaused
    }

    public var body: some View {
        switch visual {
        case let .cells(app, wired, compressed, cached):
            cells([app, wired, compressed, cached])
        case let .columns(values):
            columns(values)
        case let .heat(values):
            heat(values)
        case let .fans(fans):
            if isCompact { compactFans(fans) } else { dials(fans) }
        case let .activity(reads, writes):
            activity(reads: reads, writes: writes)
        case let .capacity(used):
            capacity(used)
        case let .draw(watts):
            draw(watts)
        case let .battery(charge, isCharging, symbol):
            battery(charge: charge, isCharging: isCharging, symbol: symbol)
        }
    }

    private var emptyColor: Color {
        Color.primary.opacity(contrast == .increased ? 0.22 : 0.09)
    }

    // MARK: - Memory

    private func cells(_ shares: [Double]) -> some View {
        let colors = [
            CategoryPalette.tint(for: .memory), CategoryPalette.Series.memoryWired,
            CategoryPalette.Series.memoryCompressed, CategoryPalette.Series.memoryCached,
        ]
        let rows = isCompact ? 2 : 3
        let perRow = isCompact ? 14 : 24
        return Canvas { context, size in
            let gap: CGFloat = isCompact ? 2 : 3
            let width = (size.width - gap * CGFloat(perRow - 1)) / CGFloat(perRow)
            let height = (size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            let count = rows * perRow
            // Column by column, so the types read as blocks from left to right.
            for index in 0..<count {
                let position = (Double(index) + 0.5) / Double(count)
                var edge = 0.0
                var color = emptyColor
                for (share, tint) in zip(shares, colors) {
                    edge += share
                    if position < edge { color = tint; break }
                }
                let rect = CGRect(
                    x: CGFloat(index / rows) * (width + gap), y: CGFloat(index % rows) * (height + gap),
                    width: width, height: height
                )
                context.fill(Path(roundedRect: rect, cornerRadius: isCompact ? 1.5 : 2.5), with: .color(color))
            }
        }
    }

    // MARK: - GPU

    private func columns(_ values: [Double]) -> some View {
        let slots = CategoryVisual.latest(values, isCompact ? 24 : 40)
        return Canvas { context, size in
            let gap: CGFloat = 2
            let width = (size.width - gap * CGFloat(slots.count - 1)) / CGFloat(slots.count)
            for (index, value) in slots.enumerated() {
                let height = max(2, size.height * CGFloat(min(100, max(0, value ?? 0)) / 100))
                let rect = CGRect(x: CGFloat(index) * (width + gap), y: size.height - height, width: width, height: height)
                let track = CGRect(x: rect.minX, y: 0, width: width, height: size.height)
                context.fill(Path(roundedRect: track, cornerRadius: min(2, width / 2)), with: .color(emptyColor))
                if value != nil {
                    context.fill(Path(roundedRect: rect, cornerRadius: min(2, width / 2)), with: .color(CategoryPalette.tint(for: .gpu)))
                }
            }
        }
    }

    // MARK: - Temperature

    private func heat(_ slots: [Double?]) -> some View {
        Canvas { context, size in
            let gap: CGFloat = 1.5
            let width = (size.width - gap * CGFloat(slots.count - 1)) / CGFloat(slots.count)
            for (index, value) in slots.enumerated() {
                // On the panel the strip also rises with the temperature, from 30 to 110 °C.
                let share = isCompact || value == nil ? 1 : min(1, max(0.12, ((value ?? 30) - 30) / 80))
                let height = size.height * CGFloat(share)
                let rect = CGRect(x: CGFloat(index) * (width + gap), y: size.height - height, width: width, height: height)
                let color = value.map { ThermalRamp.color(celsius: $0) } ?? emptyColor
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
            }
        }
    }

    // MARK: - Fans

    private func compactFans(_ fans: [CategoryVisual.Fan]) -> some View {
        VStack(spacing: Instrument.Space.xs) {
            ForEach(Array(fans.prefix(2).enumerated()), id: \.offset) { _, fan in
                GeometryReader { proxy in
                    let x = CGFloat(fan.fraction ?? 0) * (proxy.size.width - 8)
                    ZStack(alignment: .leading) {
                        Capsule().fill(emptyColor).frame(height: 3)
                        Capsule().fill(CategoryPalette.tint(for: .fan).opacity(0.55)).frame(width: x + 4, height: 3)
                        Circle().fill(CategoryPalette.tint(for: .fan)).frame(width: 8, height: 8).offset(x: x)
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 10)
            }
        }
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func dials(_ fans: [CategoryVisual.Fan]) -> some View {
        HStack(spacing: Instrument.Space.xl) {
            ForEach(Array(fans.prefix(3).enumerated()), id: \.offset) { _, fan in
                VStack(spacing: Instrument.Space.xs) {
                ZStack {
                    dialArc(1).stroke(emptyColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    if let fraction = fan.fraction {
                        dialArc(max(0.02, fraction))
                            .stroke(CategoryPalette.tint(for: .fan), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    }
                    TurbineView(rpm: fan.rpm, minRPM: fan.minRPM, maxRPM: fan.maxRPM, size: 60, isPaused: isPaused)
                }
                .frame(width: 88, height: 88)
                    // A single fan's speed is already the big number above.
                    if fans.count > 1 {
                        Text(Units.formatRPM(fan.rpm))
                            .font(Instrument.Typography.value)
                    }
                    Text([fans.count > 1 ? fan.name : nil, fan.fraction.map { "\(Int(($0 * 100).rounded()))% of range" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(Instrument.Typography.micro)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Three quarters of a circle, open at the bottom.
    private func dialArc(_ fraction: Double) -> some Shape {
        Circle().inset(by: 3).trim(from: 0, to: 0.75 * fraction).rotation(.degrees(135))
    }

    // MARK: - Disk

    private func activity(reads: [Double], writes: [Double]) -> some View {
        let up = CategoryVisual.latest(reads, 40)
        let down = CategoryVisual.latest(writes, 40)
        return Canvas { context, size in
            let gap: CGFloat = 3
            let width = (size.width - gap * CGFloat(up.count - 1)) / CGFloat(up.count)
            let half = size.height / 2 - 1
            for index in up.indices {
                let x = CGFloat(index) * (width + gap)
                for (value, isRead) in [(up[index], true), (down[index], false)] {
                    let height = max(2, half * CGFloat(CategoryVisual.activityHeight(value ?? 0)))
                    let isIdle = height <= 2
                    let rect = CGRect(x: x, y: isRead ? half - height : half + 2, width: width, height: height)
                    let tint = isRead ? CategoryPalette.Series.diskRead : CategoryPalette.Series.diskWrite
                    context.fill(Path(roundedRect: rect, cornerRadius: min(2, height / 2)), with: .color(isIdle ? emptyColor : tint))
                }
            }
        }
    }

    private func capacity(_ used: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(emptyColor)
                Capsule()
                    .fill(CategoryPalette.color(for: .disk))
                    .frame(width: max(8, proxy.size.width * CGFloat(min(1, max(0, used)))))
            }
            .frame(height: 8)
            .frame(maxHeight: .infinity, alignment: .center)
        }
    }

    // MARK: - Battery

    /// Dots at the height of each reading. The top is 20 W, or higher when the Mac draws more.
    private func draw(_ watts: [Double]) -> some View {
        let slots = CategoryVisual.latest(watts, 24)
        let top = max(20, slots.compactMap { $0 }.max() ?? 0)
        return Canvas { context, size in
            let step = size.width / CGFloat(slots.count)
            let dot = min(4, step - 1.5)
            for (index, value) in slots.enumerated() {
                let share = CGFloat(min(1, max(0, (value ?? 0) / top)))
                let x = (CGFloat(index) + 0.5) * step
                let y = size.height - dot / 2 - share * (size.height - dot)
                if value != nil {
                    var stem = Path()
                    stem.move(to: CGPoint(x: x, y: size.height))
                    stem.addLine(to: CGPoint(x: x, y: y))
                    context.stroke(stem, with: .color(CategoryPalette.tint(for: .power).opacity(0.3)), lineWidth: 1.5)
                }
                context.fill(
                    Path(ellipseIn: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)),
                    with: .color(value == nil ? emptyColor : CategoryPalette.tint(for: .power))
                )
            }
        }
    }

    private func battery(charge: Double, isCharging: Bool, symbol: String?) -> some View {
        let level = StatusThresholds.battery(chargePercent: charge, isCharging: isCharging)
        let tint = level.isQuiet ? CategoryPalette.color(for: .power) : CategoryPalette.statusColor(for: level)
        let radius: CGFloat = 8
        let inset: CGFloat = 3
        return HStack(spacing: 2) {
            GeometryReader { proxy in
                let inner = proxy.size.width - inset * 2
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.28), lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: radius - inset, style: .continuous)
                        .fill(tint)
                        .frame(width: max(radius - inset, inner * CGFloat(min(100, max(0, charge)) / 100)))
                        .padding(inset)
                    if let symbol {
                        Image(systemName: symbol)
                            .font(Instrument.Typography.icon(13, weight: .bold))
                            // Over the fill when it reaches the middle: bright in dark mode, deep in light mode.
                            .foregroundStyle(charge >= 60 ? (colorScheme == .dark ? Color.black.opacity(0.75) : .white) : Color.primary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.primary.opacity(0.28))
                .frame(width: 3, height: 11)
        }
    }

    /// Height of the large form at the top of a panel.
    public static func height(of visual: CategoryVisual) -> CGFloat {
        switch visual {
        case .cells, .heat: return 48
        case .fans(let fans): return fans.count > 1 ? 126 : 108
        case .columns, .activity, .draw: return 52
        case .battery: return 30
        case .capacity: return 52
        }
    }
}
