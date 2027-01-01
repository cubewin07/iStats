import SwiftUI
import iStatsCore

/// The History tab of every panel: the range, one chart for each unit, and four moments to go to.
struct CutawayHistory: View {
    let destination: PanelDestination
    let isPaused: Bool
    @StateObject private var feed: HistoryFeed

    init(category: MetricCategory, moment: PictureStage.Moment, coordinator: MetricsCoordinator, preferences: PreferencesStore) {
        destination = .category(category)
        isPaused = moment == .paused
        _feed = StateObject(wrappedValue: HistoryFeed(category: category, coordinator: coordinator, preferences: preferences))
    }

    var body: some View {
        VStack(spacing: Cutaway.Space.cardGap) {
            HistoryRangePicker(destination: destination, selected: feed.range, select: feed.show)
            HistoryCard(destination: destination, reading: feed.reading)
                // Another range begins at now again.
                .id(feed.range)
        }
        // The boards leave 2 pt more here than above other cards.
        .padding(.top, 2)
        .environment(\.isChartPaused, isPaused)
        .background(WindowSight { feed.setSeen($0) })
    }
}

struct HistoryRangePicker: View {
    let destination: PanelDestination
    let selected: HistoryTimeRange
    let select: (HistoryTimeRange) -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    static func title(_ range: HistoryTimeRange) -> String {
        switch range {
        case .oneMinute: return "1 min"
        case .fiveMinutes: return "5 min"
        case .fifteenMinutes: return "15 min"
        case .oneHour: return "1 hour"
        case .oneDay: return "24 hours"
        }
    }

    /// "over the last …".
    static func span(_ range: HistoryTimeRange) -> String {
        switch range {
        case .oneMinute: return "minute"
        case .fiveMinutes: return "5 minutes"
        case .fifteenMinutes: return "15 minutes"
        case .oneHour: return "hour"
        case .oneDay: return "24 hours"
        }
    }

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        HStack(spacing: 2) {
            ForEach(HistoryTimeRange.allCases) { range in
                let isSelected = range == selected
                Button { select(range) } label: {
                    Text(Self.title(range)).cutaway(Cutaway.Typography.smallStrong)
                        .foregroundStyle(isSelected || contrast == .increased ? colors.text : colors.controlText)
                        .lineLimit(1).offset(x: 0.5)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background {
                            if isSelected {
                                LitShape(
                                    outline: Capsule(style: .circular), fill: colors.selectedRange, top: colors.controlEdgeTop,
                                    ring: contrast == .increased ? colors.text : colors.controlEdgeRing)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Last \(Self.span(range))")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .frame(height: 34)
        .background {
            if colorScheme == .dark {
                CardGround(destination: destination, radius: Cutaway.Radius.tabs)
            } else {
                Capsule(style: .circular).fill(colors.track)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Range")
    }
}

/// The four moments below a History chart. One is always chosen; the pointer goes before it.
enum HistoryPin: CaseIterable {
    case lowest, average, highest, now

    var title: String {
        switch self {
        case .lowest: return "Lowest"
        case .average: return "Average"
        case .highest: return "Highest"
        case .now: return "Now"
        }
    }

    func moment(_ pins: HistoryPins) -> TimeInterval {
        switch self {
        case .lowest: return pins.lowest.timestamp
        case .average: return pins.nearAverage.timestamp
        case .highest: return pins.highest.timestamp
        case .now: return pins.now.timestamp
        }
    }

    func value(_ pins: HistoryPins) -> Double {
        switch self {
        case .lowest: return pins.lowest.value
        case .average: return pins.average
        case .highest: return pins.highest.value
        case .now: return pins.now.value
        }
    }
}

struct HistoryCard: View {
    let destination: PanelDestination
    let reading: HistoryReading?
    @State private var scrub: ChartScrub
    @State private var pin = HistoryPin.now
    @State private var hidden: Set<Int> = []
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var showsSigns
    private var isStrong: Bool { contrast == .increased }

    static let width: CGFloat = 368
    static let height: CGFloat = 213
    /// The two charts of `split`, and the line above each that says its scale.
    static let splitHeights: [CGFloat] = [118, 82]
    static let labels: [CGFloat] = [18, 14]

    init(destination: PanelDestination, reading: HistoryReading?, scrub: ChartScrub = ChartScrub()) {
        self.destination = destination
        self.reading = reading
        _scrub = State(initialValue: scrub)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let reading, let pins = reading.pins {
                HStack(alignment: .center, spacing: 8) {
                    ChartNumbers(
                        destination: destination, spacing: 8, parts: { Self.numbers(reading, at: $0 ?? pin.moment(pins)) }, scrub: scrub)
                        .offset(y: -4.5)
                    if reading.channels.count > 1 {
                        ForEach(reading.channels.indices, id: \.self) { chip($0, reading.channels[$0]).offset(y: 1) }
                    }
                }
                .frame(height: 28).padding(.top, 4)
                chart(reading, pin.moment(pins)).padding(.top, 8)
                ChartCaption(
                    destination: destination, start: Self.startText(reading.range), plot: plots(reading)[0], now: "now", followsPointer: false,
                    scrub: scrub)
                    .frame(height: 16).padding(.top, 4)
                HStack(spacing: 2) {
                    ForEach(HistoryPin.allCases, id: \.self) { pinButton($0, reading, pins) }
                }
                .padding(.top, 10).padding(.horizontal, -8)
            } else {
                Text("Nothing recorded yet. History fills while iStats runs.").cutaway(Cutaway.Typography.body)
                    .foregroundStyle(Cutaway.colors(for: destination).secondTextOnCard)
                    .frame(width: Self.width, height: Self.height)
            }
        }
        .frame(width: Self.width, alignment: .leading)
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 11, trailing: 12))
        .background(CardGround(destination: destination, radius: Cutaway.Radius.card))
    }

    static func startText(_ range: HistoryTimeRange) -> String {
        let minutes = Int(range.durationSeconds / 60)
        return minutes < 60 ? "−\(minutes) min" : "−\(minutes / 60) h"
    }

    // MARK: - Chart

    /// One for each channel, within its own chart.
    private func plots(_ reading: HistoryReading) -> [ChartPlot] {
        reading.channels.indices.map { index in
            let rect: CGRect
            switch reading.layout {
            case .together: rect = CGRect(x: 0, y: 0, width: Self.width, height: Self.height)
            case .mirrored: rect = CGRect(x: 0, y: index == 0 ? 0 : Self.height / 2, width: Self.width, height: Self.height / 2)
            // A full battery draws its line at the very top, and must stay clear of the words above.
            case .split: rect = CGRect(x: 0, y: 4, width: Self.width, height: Self.splitHeights[min(index, 1)] - 4)
            }
            return ChartPlot(
                start: reading.start, end: reading.end, maximum: reading.channels[index].maximum, rect: rect,
                isUpsideDown: reading.layout == .mirrored && index == 1)
        }
    }

    @ViewBuilder
    private func chart(_ reading: HistoryReading, _ resting: TimeInterval) -> some View {
        let plots = plots(reading), text = Cutaway.colors(for: destination).text
        if reading.layout == .split {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(reading.channels.indices, id: \.self) { index in
                    let channel = reading.channels[index]
                    VStack(alignment: .leading, spacing: 0) {
                        Text("\(channel.name), 0 to \(channel.unit.scaleText(channel.maximum))").cutaway(Cutaway.Typography.smallNumber)
                            .foregroundStyle(Cutaway.colors(for: destination).secondTextOnCard).frame(height: Self.labels[min(index, 1)], alignment: .bottom)
                            .accessibilityHidden(true)
                        HistoryLine(destination: destination, reading: reading, index: index, plot: plots[index], size: CGSize(width: Self.width, height: Self.splitHeights[min(index, 1)]), lineWidth: 2)
                            .opacity(hidden.contains(index) ? 0.12 : 1)
                            .overlay(alignment: .bottom) { Hairline(colors: Cutaway.colors(for: destination)) }
                    }
                }
            }
            .overlay(alignment: .bottomLeading) {
                // One line through both charts.
                let height = Self.splitHeights.reduce(0, +) + 8 + Self.labels[1]
                pointer(reading, plots[0], CGSize(width: Self.width, height: height), resting, strength: 0.45) { _ in [] }
            }
        } else {
            let size = CGSize(width: Self.width, height: Self.height), isMirrored = reading.layout == .mirrored
            let curve = reading.curve(0)
            ZStack(alignment: .topLeading) {
                if isMirrored { Rectangle().fill(isStrong ? text : text.opacity(0.3)).frame(height: 1).offset(y: Self.height / 2 - 0.5) }
                Path { path in
                    for share in isMirrored ? [0.25, 0.75] : [73.0 / 220, 146.0 / 220] {
                        path.move(to: CGPoint(x: 0, y: Self.height * share))
                        path.addLine(to: CGPoint(x: Self.width, y: Self.height * share))
                    }
                }
                .stroke(isStrong ? text : text.opacity(0.16), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: [1, 5]))
                ForEach(reading.channels.indices, id: \.self) { index in
                    HistoryLine(destination: destination, reading: reading, index: index, plot: plots[index], size: size, lineWidth: 1.75)
                        .opacity(hidden.contains(index) ? 0.12 : 1)
                }
                pointer(reading, plots[0], size, resting, strength: 0.4) { moment in
                    hidden.contains(0) ? [] : curve.height(at: moment).map { [.init(y: plots[0].y($0), ink: reading.channels[0].ink)] } ?? []
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }

    private func pointer(
        _ reading: HistoryReading, _ plot: ChartPlot, _ size: CGSize, _ resting: TimeInterval, strength: Double,
        dots: @escaping (TimeInterval) -> [ChartPointer.Dot]
    ) -> some View {
        ChartPointer(
            chart: "history", destination: destination, size: size, plot: plot, points: reading.points(0), longestGap: reading.longestGap,
            summary: reading.channels.indices.map { index in
                let channel = reading.channels[index]
                return ChartText.summary(
                    channel.name, HistoryRangePicker.span(reading.range), reading.points(index).map(\.value), format: channel.unit.fullText)
            }.joined(separator: ". "),
            spoken: { moment in
                let moment = moment ?? resting
                let when = reading.end - moment < 0.5 ? "now" : ChartText.ago(reading.end - moment)
                return ([when] + reading.channels.indices.map { index in
                    let channel = reading.channels[index]
                    return "\(channel.name) " + (reading.value(index, at: moment).map(channel.unit.fullText) ?? "not recorded")
                }).joined(separator: ", ")
            },
            lineStrength: strength, resting: resting, dots: dots, scrub: scrub)
    }

    /// The readings at a moment, and how long ago that is.
    static func numbers(_ reading: HistoryReading, at moment: TimeInterval) -> [ChartNumbers.Part] {
        let values = reading.channels.indices.map { reading.value($0, at: moment) }, ago = reading.end - moment
        var texts = values.enumerated().map { index, value in value.map { reading.channels[index].unit.text($0) } ?? "—" }
        // "↓ 12.4 ↑ 1.8 MB/s" names the unit once.
        if case .traffic = reading.channels[0].unit, values.count > 1, let down = values[0], let up = values[1],
            reading.channels[0].unit.parts(down).unit == reading.channels[1].unit.parts(up).unit {
            texts[0] = reading.channels[0].unit.text(down, withUnit: false)
        }
        return texts.enumerated().map { index, text in
            .init(text: text, style: index == 0 ? Cutaway.Typography.chartNumber : Cutaway.Typography.secondChartNumber, isQuiet: false)
        } + [.init(text: ago < 0.5 ? "now" : ChartText.ago(ago), style: Cutaway.Typography.smallNumber, isQuiet: true)]
    }

    // MARK: - Buttons

    private func chip(_ index: Int, _ channel: HistoryReading.Channel) -> some View {
        let colors = Cutaway.colors(for: destination)
        return Button { hidden.formSymmetricDifference([index]) } label: {
            HStack(spacing: 5) {
                if showsSigns, index == 1 {
                    // The dashes of its line.
                    HStack(spacing: 2) {
                        ForEach(0..<3, id: \.self) { _ in Capsule().fill(colors.text).frame(width: 4, height: 2.5) }
                    }
                } else { ChartInkDot(ink: channel.ink, destination: destination) }
                Text(channel.name).cutaway(Cutaway.Typography.smallNumberMedium).foregroundStyle(colors.text).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 8.5).frame(height: 24)
            .background(Capsule().fill(colors.track))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show \(channel.name)")
        .accessibilityAddTraits(hidden.contains(index) ? [] : .isSelected)
    }

    private func pinButton(_ item: HistoryPin, _ reading: HistoryReading, _ pins: HistoryPins) -> some View {
        let colors = Cutaway.colors(for: destination), unit = reading.channels[0].unit
        return Button { pin = item } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
                Text(unit.text(item.value(pins), withUnit: !Self.sharesUnit(reading, pins))).cutaway(Cutaway.Typography.rowValue)
                    .foregroundStyle(colors.text).minimumScaleFactor(0.75)
                    // A smaller number must not move its label.
                    .frame(height: 17)
            }
            .lineLimit(1)
            .padding(.horizontal, 8).padding(EdgeInsets(top: 7.5, leading: 0, bottom: 7.5, trailing: 0))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if item == pin { RoundedRectangle(cornerRadius: 11).fill(colors.track) } }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title), \(unit.fullText(item.value(pins)))")
        .accessibilityAddTraits(item == pin ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { pin = item }
    }

    /// The number line names the unit of the traffic once. The pins leave it out if it is theirs too.
    static func sharesUnit(_ reading: HistoryReading, _ pins: HistoryPins) -> Bool {
        guard case .traffic = reading.channels[0].unit, reading.channels.count > 1, let up = reading.points(1).last?.value else { return false }
        let unit = reading.channels[1].unit.parts(up).unit
        return HistoryPin.allCases.allSatisfy { reading.channels[0].unit.parts($0.value(pins)).unit == unit }
    }
}

struct ChartInkDot: View {
    let ink: ChartInk
    let destination: PanelDestination
    @Environment(\.isChartPaused) private var isPaused

    var body: some View { Circle().fill(ink.color(for: destination, isPaused: isPaused)).frame(width: 8, height: 8) }
}

/// One line of a History chart and its area.
private struct HistoryLine: View {
    let destination: PanelDestination
    let reading: HistoryReading
    let index: Int
    let plot: ChartPlot
    let size: CGSize
    let lineWidth: CGFloat
    @Environment(\.isChartPaused) private var isPaused
    @Environment(\.accessibilityDifferentiateWithoutColor) private var showsSigns

    struct Shown: Hashable {
        let destination: PanelDestination
        let reading: HistoryReading
        let index: Int
        let plot: ChartPlot
        let lineWidth: CGFloat
        let isPaused: Bool
        /// Two lines in one chart must not be told apart by their colour alone.
        let isDashed: Bool
    }

    var body: some View {
        ChartImage(
            reading: Shown(destination: destination, reading: reading, index: index, plot: plot, lineWidth: lineWidth, isPaused: isPaused,
                isDashed: showsSigns && index == 1), size: size
        ) { shown, painter in
            let color = shown.reading.channels[shown.index].ink.color(for: shown.destination, dark: painter.isDark, isPaused: shown.isPaused)
            painter.chart(
                shown.reading.curve(shown.index), shown.plot, color: color, width: shown.lineWidth, fill: 0.34, bottom: 0.03,
                stroke: shown.isDashed ? { painter.stroke($0, color, width: shown.lineWidth + 0.5, dash: [5, 5], cap: .round) } : nil)
        }
    }
}
