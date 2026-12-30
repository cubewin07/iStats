#if DEBUG
import SwiftUI
import iStatsCore

/// Every chart with the numbers of its board (debug builds only), so that both can lie side by side.
///
/// `ISTATS_CHART_DIR=<folder> swift test --filter testWritesTheChartGallery` writes them as files, and with
/// `ISTATS_CHART_BOARDS=<folder with boards at 2x>` the board beside each.
@MainActor
struct ChartGalleryCase: Identifiable {
    let name: String
    let destination: PanelDestination
    /// Of the picture, a little larger than the chart.
    let size: CGSize
    /// The board, and where the upper left corner of the picture is on it. The dark one is found by its name.
    var board: (name: String, origin: CGPoint)?
    /// Whether the chart has something to point at.
    var canScrub = true
    /// The chart with the readings of the board, or with the first few of them.
    let chart: (Readings, ChartScrub) -> AnyView

    nonisolated var id: String { name }

    enum Readings: CaseIterable {
        case none, one, all

        func callAsFunction(_ points: [ChartPoint]) -> [ChartPoint] {
            switch self {
            case .none: return []
            case .one: return Array(points.suffix(1))
            case .all: return points
            }
        }
    }

    static var all: [ChartGalleryCase] { minuteAreas }

    /// On the card and the light of its panel.
    func view(_ readings: Readings = .all, scrub: ChartScrub = ChartScrub()) -> some View {
        ZStack(alignment: .topLeading) {
            Cutaway.colors(for: destination).base
            CardGround(destination: destination, radius: 24).padding(-24)
            chart(readings, scrub)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }
}

/// The made-up readings of the boards (`rng`, `gs` and `series` in `lib.js`), number for number.
enum ChartReadings {
    static func random(_ seed: Int) -> () -> Double {
        var state = Int32(truncatingIfNeeded: seed)
        func shifted(_ value: Int32, _ by: UInt32) -> Int32 { Int32(bitPattern: UInt32(bitPattern: value) >> by) }
        return {
            state = state &+ 0x6D2B_79F5
            var t = (state ^ shifted(state, 15)) &* (1 | state)
            t = (t &+ ((t ^ shifted(t, 7)) &* (61 | t))) ^ t
            return Double(UInt32(bitPattern: t ^ shifted(t, 14))) / 4_294_967_296
        }
    }

    static func smoothed(_ values: [Double], _ width: Double = 1.7) -> [Double] {
        let count = values.count
        let kernel = (0..<9).map { exp(-pow(Double($0 - 4), 2) / (2 * width * width)) }
        return values.indices.map { index in
            var sum = 0.0, weight = 0.0
            for offset in -4...4 where values.indices.contains(index + offset) {
                sum += values[index + offset] * kernel[offset + 4]
                weight += kernel[offset + 4]
            }
            let near = max(0, 1 - Double(count - 1 - index) / 9), ease = near * near * (3 - 2 * near)
            return sum / weight * (1 - ease) + values[count - 1] * ease
        }
    }

    static func series(_ seed: Int, _ count: Int, _ base: Double, _ amplitude: Double, _ end: Double? = nil) -> [Double] {
        let next = random(seed)
        var value = base, values: [Double] = []
        for _ in 0..<count {
            value += (next() - 0.5) * amplitude
            value += (base - value) * 0.18
            if next() > 0.93 { value += amplitude * (0.6 + next()) }
            values.append(max(base * 0.12, value))
        }
        if let end { values[count - 1] = end }
        return smoothed(values)
    }

    /// Spread over `seconds`, ending at one fixed time.
    static func points(_ values: [Double], seconds: TimeInterval = 60) -> [ChartPoint] {
        values.enumerated().map {
            ChartPoint(timestamp: end - seconds + Double($0.offset) * seconds / Double(values.count - 1), value: $0.element)
        }
    }

    static let end: TimeInterval = 1_760_000_000
}

extension ChartGalleryCase {
    static var minuteAreas: [ChartGalleryCase] {
        let gpu = [("Figma", 12.0, 331), ("WindowServer", 7, 341), ("Safari", 3, 351)].enumerated().map { index, row in
            let points = ChartReadings.points(ChartReadings.series(row.2, 26, row.1 * 0.9, row.1 * 1.3, row.1))
            return ChartGalleryCase(
                name: "MinuteArea-\(row.0)", destination: .category(.gpu), size: CGSize(width: 166, height: 44),
                board: ("A-GPU", CGPoint(x: 190, y: 444 + 60 * CGFloat(index)))
            ) { readings, scrub in
                AnyView(MinuteArea(
                    destination: .category(.gpu), size: CGSize(width: 150, height: 34), points: readings(points), longestGap: 6, maximum: 17,
                    name: row.0, format: { "\(Int($0.rounded()))%" }, scrub: scrub).padding(5))
            }
        }
        var answers = ChartReadings.smoothed(ChartReadings.series(621, 60, 14, 4, 14), 1.4).enumerated()
            .map { $0.element + 80 * exp(-pow(Double($0.offset - 44), 2) / 1.1) }
        answers[59] = 14
        let response = ChartReadings.points(answers, seconds: 300)
        return gpu + [
            ChartGalleryCase(name: "MinuteArea-wide", destination: .category(.network), size: CGSize(width: 380, height: 60)) { readings, scrub in
                AnyView(MinuteArea(
                    destination: .category(.network), size: CGSize(width: 368, height: 44), points: readings(response), longestGap: 16, style: .wide,
                    maximum: 102.5, seconds: 300, span: "5 minutes", marks: [response[44].timestamp], name: "Response time",
                    format: { "\(Int($0.rounded())) ms" }, scrub: scrub).padding(6))
            },
            ChartGalleryCase(name: "MinuteArea-app", destination: .category(.cpu), size: CGSize(width: 236, height: 32)) { readings, scrub in
                AnyView(MinuteArea(
                    destination: .category(.cpu), size: CGSize(width: 224, height: 20),
                    points: readings(ChartReadings.points(ChartReadings.series(700, 28, 155, 91, 182))), longestGap: 6, style: .appLine, name: "Xcode",
                    format: { "\(Int($0.rounded()))%" }, scrub: scrub).padding(6))
            },
        ]
    }
}

struct ChartGallery: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(ChartGalleryCase.all) { item in
                    Text(item.name).cutaway(Cutaway.Typography.small)
                    item.view()
                }
            }
            .padding()
        }
    }
}

#Preview("Charts, light") { ChartGallery().preferredColorScheme(.light).frame(width: 440, height: 800) }
#Preview("Charts, dark") { ChartGallery().preferredColorScheme(.dark).frame(width: 440, height: 800) }
#endif
