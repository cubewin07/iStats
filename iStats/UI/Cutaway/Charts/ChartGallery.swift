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

    static var all: [ChartGalleryCase] { minuteAreas + others + histories }

    /// On the card and the light of its panel.
    func view(_ readings: Readings = .all, scrub: ChartScrub = ChartScrub()) -> some View {
        ZStack(alignment: .topLeading) {
            Cutaway.colors(for: destination).base
            // History brings its own cards, and lies on the light of its panel.
            if size.width == Cutaway.Size.panelWidth, let board {
                LayeredPicture(art: PanelLightArt(destination: destination), size: PanelLightArt.size, ground: .clear) { EmptyView() }
                    .offset(y: -board.origin.y)
            } else {
                CardGround(destination: destination, radius: 24).padding(-24)
            }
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

extension ChartGalleryCase {
    /// The numbers of `stack` in `part0.js`: percent of one core, for three apps and everything else.
    static var stack: [StackedCurve.Moment] {
        let now = [182.0, 46, 38, 142], count = 40
        let layers = now.enumerated().map { index, value -> [Double] in
            var values = ChartReadings.series(820 + index * 9, count, value * [0.92, 1, 0.9, 1][index], value * [0.5, 0.35, 0.45, 0.22][index], value)
            if index == 0 { values = ChartReadings.smoothed(values.enumerated().map { $0.offset < 13 ? $0.element * 0.42 : $0.element }, 2.2) }
            values[count - 1] = value
            return values
        }
        let times = ChartReadings.points(layers[0]).map(\.timestamp)
        return times.indices.map { index in .init(timestamp: times[index], values: layers.map { $0[index] }) }
    }

    static var others: [ChartGalleryCase] {
        func percent(_ value: Double) -> String { "\(Int(value.rounded()))%" }
        let stack = stack
        let pressure = ChartReadings.points(
            ChartReadings.series(231, 48, 34, 10, 30).enumerated().map { $0.element + 44 * exp(-pow(Double($0.offset - 27), 2) / 3.2) }, seconds: 3600)
        let hour = ChartReadings.end - 3600
        var heat = ChartReadings.smoothed(ChartReadings.series(971, 30, 49, 3, 58).enumerated().map { index, value in
            index < 17 ? 47 + (value - 49) * 0.4 : 47 + min(1, Double(index - 16) / 8) * 10 + (value - 54) * 0.15
        }, 1.8)
        heat[29] = 58
        let minutes = (0..<30).map { Date(timeIntervalSince1970: ChartReadings.end - Double(29 - $0) * 60) }
        let lanes = [
            Lanes.Lane(id: "0", name: "Xcode", values: (0..<30).map { $0 < 16 ? 0 : 182 }),
            Lanes.Lane(id: "1", name: "WindowServer", values: (0..<30).map { _ in 45 }),
            Lanes.Lane(id: "2", name: "Safari", values: (0..<30).map { (5...8).contains($0) ? 90 : 0 }),
        ]
        return [
            ChartGalleryCase(
                name: "StackedMinute", destination: .category(.cpu), size: CGSize(width: 380, height: 122), board: ("A-CPU", CGPoint(x: 20, y: 466))
            ) { readings, scrub in
                let count = readings(ChartReadings.points(stack.map(\.total))).count
                return AnyView(StackedMinute(
                    destination: .category(.cpu),
                    layers: [
                        .init(name: "Xcode", ink: .tone(0)), .init(name: "WindowServer", ink: .tone(1)), .init(name: "Safari", ink: .tone(2)),
                        .init(name: "Everything else", ink: .everythingElse),
                    ],
                    moments: Array(stack.suffix(count)), longestGap: 6, maximum: 46 * 12, name: "CPU use of the apps", format: percent, scrub: scrub)
                    .padding(6))
            },
            ChartGalleryCase(
                name: "PressureLine", destination: .category(.memory), size: CGSize(width: 380, height: 75), board: ("A-Memory", CGPoint(x: 20, y: 402))
            ) { readings, scrub in
                AnyView(PressureLine(
                    destination: .category(.memory), points: readings(pressure), tight: [(hour + 0.545 * 3600)...(hour + 0.605 * 3600)], longestGap: 180,
                    maximum: 86, caption: "Normal now. Tight for 4 minutes at 14:05.", scrub: scrub).padding(6))
            },
            ChartGalleryCase(
                name: "Lanes", destination: .category(.thermal), size: CGSize(width: 380, height: 172), board: ("A-Temperature", CGPoint(x: 20, y: 529.5))
            ) { readings, scrub in
                let count = readings(pressure).count
                return AnyView(Lanes(
                    destination: .category(.thermal), part: "CPU", minutes: minutes,
                    celsius: count == 0 ? minutes.map { _ in nil } : count == 1 ? minutes.map { $0 == minutes.last ? 58 : nil } : heat,
                    lanes: count < 2 ? [] : lanes, riseMinute: count < 2 ? nil : 16, formatHeat: { "\(Int($0.rounded()))°" }, formatActivity: percent,
                    scrub: scrub).frame(width: 368).padding(6))
            },
            ChartGalleryCase(
                name: "PairedBars", destination: .category(.disk), size: CGSize(width: 380, height: 164), board: ("A-Disk", CGPoint(x: 20, y: 466.5)),
                canScrub: false
            ) { readings, _ in
                let rows: [(String, Double, Double)] = [("Xcode", 52, 9), ("Spotlight", 16, 2), ("Photos", 8, 1.1), ("macOS", 8, 9.9)]
                return AnyView(PairedBars(
                    destination: .category(.disk), names: .init(first: "Reading", second: "Writing"),
                    rows: readings(rows.map { ChartPoint(timestamp: $0.1, value: $0.2) }).map { point in
                        let row = rows.first { $0.1 == point.timestamp && $0.2 == point.value } ?? rows[0]
                        return PairedBars.Row(id: row.0, name: row.0, first: row.1, second: row.2)
                    },
                    format: { $0 >= 10 || $0 == $0.rounded() ? "\(Int($0.rounded()))" : String(format: "%.1f", $0) }, spoken: { "\($0) megabytes a second" })
                    .frame(width: 368).padding(6))
            },
            ChartGalleryCase(
                name: "ScaleBar", destination: .category(.gpu), size: CGSize(width: 380, height: 20), board: ("A-GPU", CGPoint(x: 20, y: 669)),
                canScrub: false
            ) { readings, _ in
                let used = [2.1, 24.9]
                return AnyView(ScaleBar(
                    destination: .category(.gpu),
                    parts: readings(ChartReadings.points(used)).map { .init(name: $0.value == 2.1 ? "Used" : "Free", value: $0.value, ink: $0.value == 2.1 ? .accent : nil) }
                        + (readings == .one ? [.init(name: "Used", value: 24.9, ink: .accent)] : []),
                    format: { "\($0) GB" }).padding(6))
            },
        ]
    }
}

extension ChartGalleryCase {
    /// The History boards, on 15 minutes (`hist` in `lib.js` and its calls in `part1.js` to `part4.js`).
    static var histories: [ChartGalleryCase] {
        typealias Line = (name: String, ink: ChartInk, seed: Int, base: Double, amplitude: Double, end: Double, maximum: Double, factor: Double, unit: HistoryUnit)
        func item(_ category: MetricCategory, _ board: String, y: CGFloat, height: CGFloat = 408, _ layout: HistoryReading.Layout, _ first: Line, _ second: Line? = nil) -> ChartGalleryCase {
            let destination = PanelDestination.category(category)
            func channel(_ line: Line, isSecond: Bool) -> (Readings) -> HistoryReading.Channel {
                let values = isSecond
                    ? ChartReadings.series(line.seed + 60, 60, line.base, line.amplitude, line.end)
                    : ChartReadings.series(line.seed + 14, 60, line.base * 0.94, line.amplitude * 1.24, line.end)
                let points = ChartReadings.points(values.map { min(line.maximum * 0.97, $0) * line.factor }, seconds: 900)
                return { .init(name: line.name, ink: line.ink, points: $0(points), breaks: [], maximum: line.maximum * line.factor, unit: line.unit) }
            }
            let channels = [channel(first, isSecond: false)] + (second.map { [channel($0, isSecond: true)] } ?? [])
            return ChartGalleryCase(
                name: "History-\(category.rawValue)", destination: destination, size: CGSize(width: 420, height: height),
                board: (board + "-History", CGPoint(x: 0, y: y))
            ) { readings, scrub in
                let reading = HistoryReading(
                    layout: layout, channels: channels.map { $0(readings) }, range: .fifteenMinutes, end: ChartReadings.end, longestGap: 90)
                return AnyView(VStack(spacing: 10) {
                    HistoryRangePicker(destination: destination, selected: .fifteenMinutes, select: { _ in })
                    HistoryCard(destination: destination, reading: reading, scrub: scrub)
                }
                .padding(EdgeInsets(top: 10, leading: 14, bottom: 0, trailing: 14)))
            }
        }
        /// Without a board: readings that jump, as real ones do, with a pause and a late start.
        func live(_ name: String, pointer: TimeInterval? = nil, isPaused: Bool = false) -> ChartGalleryCase {
            let destination = PanelDestination.category(.cpu)
            return ChartGalleryCase(name: "History-" + name, destination: destination, size: CGSize(width: 420, height: 408), board: nil) { readings, scrub in
                func channel(_ name: String, _ ink: ChartInk, _ seed: Int, _ base: Double) -> HistoryReading.Channel {
                    let next = ChartReadings.random(seed)
                    let points = readings((0...800).map { second in
                        ChartPoint(
                            timestamp: ChartReadings.end - 800 + Double(second),
                            value: min(100, base * (0.5 + next()) + (next() > 0.97 ? base * 2.5 : 0)))
                    }.filter { !(300..<420).contains($0.timestamp - ChartReadings.end + 800) })
                    return .init(name: name, ink: ink, points: points, breaks: HistorySeries.breaks(in: points, interval: 1), maximum: 100, unit: .percent)
                }
                let reading = HistoryReading(
                    layout: .together, channels: [channel("Apps", .accent, 5, 24), channel("macOS", .second, 6, 9)], range: .fifteenMinutes,
                    end: ChartReadings.end, longestGap: 90)
                if let pointer { scrub.change { $0.point(at: ChartReadings.end - pointer, on: "history", points: reading.points(0), longestGap: 90) } }
                return AnyView(VStack(spacing: 10) {
                    HistoryRangePicker(destination: destination, selected: .fifteenMinutes, select: { _ in })
                    HistoryCard(destination: destination, reading: reading, scrub: scrub)
                }
                .padding(EdgeInsets(top: 10, leading: 14, bottom: 0, trailing: 14))
                .environment(\.isChartPaused, isPaused))
            }
        }
        let gigabyte = 1_073_741_824.0, megabyte = 1e6
        return [
            live("live-pointer", pointer: 240), live("live-paused", isPaused: true),
            item(.cpu, "A-CPU", y: 160, .together, ("Apps", .accent, 11, 36, 26, 24, 100, 1, .percent), ("macOS", .second, 11, 11, 8, 10, 100, 1, .percent)),
            item(.memory, "A-Memory", y: 160, .together, ("In use", .accent, 23, 22, 5, 23.4, 36, gigabyte, .memory)),
            item(.gpu, "A-GPU", y: 160, .together, ("GPU", .accent, 31, 20, 26, 22, 100, 1, .percent)),
            item(
                .thermal, "A-Temperature", y: 160, .together, ("CPU", .accent, 41, 54, 14, 58, 105, 1, .temperature(.celsius)),
                ("GPU", .second, 41, 47, 10, 51, 105, 1, .temperature(.celsius))),
            item(
                .fan, "A-Fans", y: 160, height: 436, .split, ("Fans", .accent, 51, 2400, 520, 2490, 6000, 1, .speed),
                ("CPU heat", .second, 51, 54, 12, 58, 105, 1, .temperature(.celsius))),
            item(
                .network, "A-Network", y: 168, .mirrored, ("Down", .accent, 61, 8, 9, 12.4, 30, megabyte, .traffic(arrow: "↓", .bytesPerSecond, .si)),
                ("Up", .upload, 61, 1.6, 2, 1.8, 10, megabyte, .traffic(arrow: "↑", .bytesPerSecond, .si))),
            item(
                .disk, "A-Disk", y: 210, .mirrored, ("Read", .accent, 71, 50, 70, 84, 260, megabyte, .drive(.si)),
                ("Write", .second, 71, 24, 36, 22, 260, megabyte, .drive(.si))),
            item(
                .power, "A-Battery", y: 160, height: 436, .split, ("Power", .accent, 81, 14.2, 9, 14.2, 45, 1, .watts),
                ("Charge", .second, 81, 82, 2, 78, 100, 1, .percent)),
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
