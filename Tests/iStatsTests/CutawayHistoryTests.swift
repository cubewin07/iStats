#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

@MainActor
final class CutawayHistoryTests: XCTestCase {
    private func feed(_ category: MetricCategory, _ driver: InstrumentGalleryTelemetryDriver, _ range: HistoryTimeRange) -> HistoryFeed {
        driver.preferences.setHistoryRange(range, for: category)
        return HistoryFeed(category: category, coordinator: driver.coordinator, preferences: driver.preferences)
    }

    // MARK: - Readings

    func testEveryPanelHasItsHistory() throws {
        let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 200)
        let channels: [MetricCategory: [String]] = [
            .cpu: ["Apps", "macOS"], .memory: ["In use"], .gpu: ["GPU"], .thermal: ["CPU", "GPU"], .fan: ["Fans", "CPU heat"], .network: ["Down", "Up"],
            .disk: ["Read", "Write"], .power: ["Power", "Charge"],
        ]
        for category in MetricCategory.allCases {
            for range in HistoryTimeRange.allCases {
                let reading = try XCTUnwrap(feed(category, driver, range).reading, "\(category)")
                XCTAssertEqual(reading.channels.map(\.name), channels[category], "\(category)")
                XCTAssertNotNil(reading.pins, "\(category) \(range)")
                for (index, channel) in reading.channels.enumerated() {
                    XCTAssertLessThanOrEqual(reading.points(index).map(\.value).max() ?? 0, channel.maximum, "\(category) \(channel.name) fits its scale")
                }
                XCTAssertEqual(reading.layout == .split, [.fan, .power].contains(category), "Two units never share one chart")
            }
        }
    }

    /// The numbers of the pins and under the pointer are those that were stored.
    func testTheNumbersAreTheStoredReadings() throws {
        let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 400)
        let stored = driver.coordinator.timedScalarHistory(for: .cpuUser, duration: 300, referenceDate: driver.lastSampleDate)
        let reading = try XCTUnwrap(feed(.cpu, driver, .fiveMinutes).reading), pins = try XCTUnwrap(reading.pins)
        XCTAssertEqual(pins.lowest.value, stored.map(\.value).min())
        XCTAssertEqual(pins.highest.value, stored.map(\.value).max())
        XCTAssertEqual(pins.now, stored.last)
        for point in stored.dropFirst() {
            XCTAssertEqual(reading.value(0, at: point.timestamp), point.value)
            XCTAssertEqual(reading.value(0, at: point.timestamp + 0.2), point.value)
        }
        for pin in HistoryPin.allCases where pin != .average { XCTAssertEqual(reading.value(0, at: pin.moment(pins)), pin.value(pins)) }
        // The peak is on the drawn line too, however few points are drawn.
        XCTAssertEqual(reading.curve(0).height(at: pins.highest.timestamp), pins.highest.value)
        XCTAssertLessThanOrEqual(reading.curve(0).runs.flatMap(\.points).count, 170)
    }

    func testTheFeedLooksOnlyAtItsOwnReadings() throws {
        let driver = InstrumentGalleryTelemetryDriver()
        let feed = feed(.cpu, driver, .oneMinute)
        XCTAssertEqual(feed.updateCount, 1)
        for _ in 0..<5 { driver.coordinator.handleReadings([.fan(Sample(value: FanSample(fans: [])))]) }
        PictureCostTests.pause(0.05)
        XCTAssertEqual(feed.updateCount, 1)
        driver.stepTick()
        PictureCostTests.pause(0.05)
        XCTAssertEqual(feed.updateCount, 2)
        feed.setSeen(false)
        for _ in 0..<3 { driver.stepTick() }
        PictureCostTests.pause(0.05)
        XCTAssertEqual(feed.updateCount, 2, "Covered")
        feed.setSeen(true)
        XCTAssertEqual(feed.updateCount, 3)
        feed.show(.oneHour)
        XCTAssertEqual(driver.preferences.historyRange(for: .cpu), .oneHour)
        XCTAssertEqual(feed.reading?.range, .oneHour)
    }

    func testTheUnits() {
        XCTAssertEqual(HistoryUnit.traffic(arrow: "↓", .bytesPerSecond, .si).text(12_400_000), "↓ 12.4 MB/s")
        XCTAssertEqual(HistoryUnit.traffic(arrow: "↓", .bytesPerSecond, .si).text(12_400_000, withUnit: false), "↓ 12.4")
        XCTAssertEqual(HistoryUnit.traffic(arrow: "↓", .bytesPerSecond, .si).fullText(12_400_000), "12.4 MB/s")
        XCTAssertEqual(HistoryUnit.temperature(.fahrenheit).text(50), "122°")
        XCTAssertEqual(HistoryUnit.memory.text(23.4 * 1_073_741_824), "23.4 GB")
        XCTAssertEqual(HistoryUnit.speed.fullText(2490), "2,490 RPM")
        XCTAssertEqual(HistoryUnit.watts.scaleText(45), "45 W")
        XCTAssertEqual(HistoryUnit.percent.text(.nan), "—")
        XCTAssertEqual(HistoryCard.startText(.oneDay), "−24 h")
    }

    // MARK: - Panel

    /// Moving the pointer redraws neither the picture nor the frame nor a chart.
    func testPointingChangesOnlyTheChartsOwnValues() throws {
        for category in [MetricCategory.cpu, .fan, .network] {
            let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 300)
            driver.preferences.setHistoryRange(.fiveMinutes, for: category)
            let size = CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight)
            let pictures = Counter(), cards = Counter()
            let panel = CutawayPanel(
                destination: .category(category), initialTab: .history, rememberLastTab: false, coordinator: driver.coordinator,
                preferences: driver.preferences
            ) { stage in
                let _ = pictures.count += 1
                ChipPanelPicture(stage: stage, coordinator: driver.coordinator)
            } cards: { _, moment in
                let _ = cards.count += 1
                CutawayHistory(category: category, moment: moment, coordinator: driver.coordinator, preferences: driver.preferences)
            }
            let window = DrawingGallery.window(panel, size: size, isDark: false, scale: 1)
            defer { window.contentView = nil; window.close() }
            PictureCostTests.pause(0.6)
            let pointer = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first)
            func counts() -> [Int] {
                DrawingGallery.views(PictureLiveView.self, in: window.contentView).map(\.changeCount)
                    + DrawingGallery.views(KeptImageView.self, in: window.contentView).map(\.changeCount) + [pictures.count, cards.count]
            }
            let before = counts(), still = try CutawayChartTests.data(DrawingGallery.image(of: window, scale: 1))
            for step in 1...20 {
                pointer.point(atX: CGFloat(step) * 15)
                PictureCostTests.pause(0.01)
            }
            XCTAssertEqual(counts(), before, "\(category)")
            // The numbers are those of the moment under the pointer.
            let feed = HistoryFeed(category: category, coordinator: driver.coordinator, preferences: driver.preferences)
            let reading = try XCTUnwrap(feed.reading), moment = try XCTUnwrap(pointer.target?.scrub.model.moment)
            XCTAssertEqual(
                DrawingGallery.views(ChartNumbersView.self, in: window.contentView).first?.text,
                HistoryCard.numbers(reading, at: moment).map(\.text).joined(separator: " "))
            XCTAssertNotEqual(try CutawayChartTests.data(DrawingGallery.image(of: window, scale: 1)), still, "The pointer shows")
        }
    }

    private final class Counter { var count = 0 }

    func testHistoryIsReadByVoiceOver() async throws {
        let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 300)
        let item = GalleryCase(name: "history", board: "") { _ in
            AnyView(ZStack {
                LayeredPicture(art: PanelLightArt(destination: .category(.cpu)), size: PanelLightArt.size, ground: .clear) { EmptyView() }
                CutawayHistory(category: .cpu, moment: .live, coordinator: driver.coordinator, preferences: driver.preferences)
            })
        }
        let part = GalleryPart(name: "history", destination: .category(.cpu), size: CGSize(width: 420, height: 440), cases: [item])
        let spoken = try await CutawayPartTests.spoken(item, of: part)
        for text in ["Last minute", "Last 24 hours", "Show Apps", "Apps over the last 15 minutes, from ", "now, Apps ", "Lowest, ", "Average, ", "Highest, ", "Now, "] {
            XCTAssertTrue(spoken.contains { $0.hasPrefix(text) }, "\(text) is missing in \(spoken)")
        }
    }

    // MARK: - On request

    /// What the pointer costs on History: 60 moves a second for 7 seconds, less what the open panel costs by itself.
    func testPrintsTheCostOfPointing() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_CHART_COST"] != nil else { throw XCTSkip("Set ISTATS_CHART_COST") }
        // Seconds depend on how fast the core happens to run, so cycles and instructions are printed too.
        func used() -> [Double] {
            var usage = rusage_info_v4()
            _ = withUnsafeMutablePointer(to: &usage) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
            }
            var time = rusage()
            getrusage(RUSAGE_SELF, &time)
            func seconds(_ value: timeval) -> Double { Double(value.tv_sec) + Double(value.tv_usec) / 1e6 }
            return [seconds(time.ru_utime) * 100, seconds(time.ru_stime) * 100, Double(usage.ri_cycles) / 1e6, Double(usage.ri_instructions) / 1e6]
        }
        for category in [MetricCategory.cpu, .fan] {
            let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 700)
            driver.preferences.setHistoryRange(.fifteenMinutes, for: category)
            let window = DrawingGallery.window(
                CutawayShellTests.panel(.category(category), driver, tab: .history),
                size: CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight), isDark: false, scale: 2)
            defer { window.contentView = nil; window.close() }
            PictureCostTests.pause(1)
            let pointer = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first)
            func share(isPointing: Bool) -> [Double] {
                let start = Date(), before = used()
                var step = 0
                while Date().timeIntervalSince(start) < 7 {
                    if isPointing { pointer.point(atX: 180 + 170 * sin(CGFloat(step) / 40)) }
                    step += 1
                    PictureCostTests.pause(1.0 / 60)
                }
                let duration = Date().timeIntervalSince(start)
                return zip(used(), before).map { ($0 - $1) / duration }
            }
            let pointing = share(isPointing: true), still = share(isPointing: false)
            for (name, values) in [("still", still), ("pointing", pointing)] {
                print(String(
                    format: "POINTING %@ %@: user %.2f%%, system %.2f%% of a core, %.0f M cycles/s, %.0f M instructions/s", category.rawValue, name,
                    values[0], values[1], values[2], values[3]))
            }
        }
    }

    /// Whole panels, with made-up readings.
    func testWritesHistoryPanels() throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_CHART_DIR"] else { throw XCTSkip("Set ISTATS_CHART_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for category in MetricCategory.allCases {
            for (range, isDark) in [(HistoryTimeRange.oneMinute, false), (.fifteenMinutes, true)] {
                let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 700)
                driver.preferences.setHistoryRange(range, for: category)
                try CutawayShellTests.write(
                    CutawayShellTests.panel(.category(category), driver, tab: .history),
                    size: CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight), isDark: isDark, scale: 1,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("Panel-\(category.rawValue)-\(range.rawValue).png"))
            }
        }
    }
}
#endif
