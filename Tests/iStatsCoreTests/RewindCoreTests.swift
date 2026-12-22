import XCTest
@testable import iStatsCore

final class RewindCoreTests: XCTestCase {
    /// On a minute and day-bar boundary, plus half a minute.
    private let now = Date(timeIntervalSince1970: 1_440 * 1_000_000 + 30)

    private func cpu(_ total: Double, at date: Date) -> MetricReading {
        .cpu(Sample(value: CPUSample(totalUsage: total, perCore: [total], user: total, system: 0, idle: 100 - total), timestamp: date))
    }

    private func moment(_ name: String, percent: Double, at date: Date) -> AppMoment {
        AppMoment(sample: ProcessSample(topCPU: [ProcessInfoItem(pid: 1, name: name, cpuPercent: percent)], topMemory: []), coreCount: 1, timestamp: date)
    }

    // MARK: Scales

    func testScalesAreFixed() {
        XCTAssertEqual(LaneScale.percent.fraction(2), 0.02, accuracy: 0.0001)
        XCTAssertEqual(LaneScale.celsius.fraction(30), 0)
        XCTAssertEqual(LaneScale.celsius.fraction(110), 1)
        XCTAssertEqual(LaneScale.rate.fraction(0), 0)
        XCTAssertEqual(LaneScale.rate.fraction(1_000_000), 0.5, accuracy: 0.0001)
        XCTAssertEqual(LaneScale.rate.fraction(.infinity), 0)
        XCTAssertEqual(LaneScale.watts.fraction(300), 1, accuracy: 0.0001)
    }

    func testBusyIsNeverCriticalButHeatIs() {
        XCTAssertEqual(LaneStatus.status(for: .cpu, value: 100), .warning)
        XCTAssertEqual(LaneStatus.status(for: .thermal, value: 100), .critical)
        XCTAssertEqual(LaneStatus.status(for: .thermal, value: 80), .fine)
        XCTAssertEqual(LaneStatus.status(for: .memory, value: 99), .fine)
    }

    // MARK: Bars

    func testBarIntervalsAreContiguousAndCoverNow() {
        for range in TimelineRange.allCases {
            let last = range.interval(ofBar: TimelineRange.barCount - 1, now: now)
            XCTAssertTrue(last.contains(now), range.title)
            XCTAssertEqual(range.interval(ofBar: 3, now: now).upperBound, range.interval(ofBar: 4, now: now).lowerBound)
        }
    }

    func testReadingsLandInTheirBarAndGapsStayEmpty() {
        var store = MetricsStore()
        store.append(cpu(40, at: now.addingTimeInterval(-605 + 30)))
        store.append(cpu(90, at: now.addingTimeInterval(-1)))
        store.append(cpu(94, at: now))
        for range in [TimelineRange.tenMinutes, .hour] {
            let lane = LaneModel.make(category: .cpu, store: store, range: range, now: now)
            XCTAssertEqual(lane.bars.count, TimelineRange.barCount)
            XCTAssertEqual(lane.bars.compactMap { $0 }.count, range == .tenMinutes ? 3 : 2, range.title)
            XCTAssertEqual(lane.bars.last??.peak, 94)
            XCTAssertEqual(lane.bars.last??.status, .warning)
        }
    }

    func testShortProblemStillMarksTheDayBar() {
        var store = MetricsStore()
        let start = TimelineRange.day.interval(ofBar: 30, now: now).lowerBound
        for minute in 0..<20 {
            store.append(cpu(minute == 7 ? 95 : 5, at: start.addingTimeInterval(Double(minute) * 60 + 1)))
        }
        let bar = LaneModel.make(category: .cpu, store: store, range: .day, now: now).bars[30]
        XCTAssertEqual(bar?.status, .warning)
        XCTAssertLessThan(bar?.value ?? 100, 15)
    }

    func testMemoryBarFollowsPressureNotFillLevel() {
        var store = MetricsStore()
        func memory(_ pressure: MemoryPressure, _ date: Date) -> MetricReading {
            .memory(Sample(value: MemorySample(total: 100, used: 95, free: 5, wired: 0, compressed: 0, cached: 0, swapUsed: 0, pressure: pressure), timestamp: date))
        }
        store.append(memory(.normal, now.addingTimeInterval(-60)))
        store.append(memory(.critical, now))
        let bars = LaneModel.make(category: .memory, store: store, range: .tenMinutes, now: now).bars.compactMap { $0 }
        XCTAssertEqual(bars.map(\.status), [.fine, .critical])
        XCTAssertNil(bars[0].secondary)
    }

    // MARK: Apps

    func testAppCPUIsAShareOfTheWholeMac() {
        let sample = ProcessSample(topCPU: [ProcessInfoItem(pid: 1, name: "Xcode", cpuPercent: 700)], topMemory: [])
        XCTAssertEqual(AppMoment(sample: sample, coreCount: 14, timestamp: now).cpu.first?.value, 50)
    }

    func testHistoryIsBoundedAndIgnoresOutOfOrderMoments() {
        var history = AppHistory()
        for index in 0..<(AppHistory.capacity + 50) {
            history.add(moment("A", percent: 1, at: now.addingTimeInterval(Double(index) * 30)))
        }
        XCTAssertEqual(history.count, AppHistory.capacity)
        history.add(moment("Old", percent: 99, at: now))
        XCTAssertNil(history.busiest(in: now..<now.addingTimeInterval(60), for: .cpu).flatMap { $0.cpu.first { $0.name == "Old" } })
    }

    func testBusiestMomentReachesOneSamplePastTheBar() {
        var history = AppHistory()
        history.add(moment("Before", percent: 90, at: now.addingTimeInterval(-1)))
        history.add(moment("During", percent: 40, at: now.addingTimeInterval(20)))
        history.add(moment("After", percent: 99, at: now.addingTimeInterval(41)))
        let found = history.busiest(in: now..<now.addingTimeInterval(10), for: .cpu)
        XCTAssertEqual(found?.cpu.first?.name, "During")
        XCTAssertNil(history.busiest(in: now.addingTimeInterval(500)..<now.addingTimeInterval(510), for: .cpu))
    }

    func testHelpersFoldIntoTheOutermostApp() {
        let app = "/Applications/Dia.app"
        XCTAssertEqual(ProcessRanking.outermostApp(inPath: app + "/Contents/Frameworks/X.framework/Helpers/Browser Helper.app/Contents/MacOS/Browser Helper"), app)
        XCTAssertNil(ProcessRanking.outermostApp(inPath: "/usr/local/bin/node"))
        XCTAssertNil(ProcessRanking.outermostApp(inPath: "/tmp/.app/x"))

        func snap(_ pid: Int32, _ path: String?) -> RawProcessSnapshot {
            RawProcessSnapshot(pid: pid, name: "Dia", totalCpuTimeNs: 0, physicalFootprintBytes: 10, timestamp: now, appPath: path)
        }
        let result = ProcessRanking.rankProcesses(currentSnapshots: [snap(5, app), snap(6, app), snap(7, nil)], previousRecords: [:])
        XCTAssertEqual(result.sample.topMemory.map(\.memoryBytes), [20, 10])
        XCTAssertEqual(result.sample.topMemory.first?.appPath, app)
    }

    // MARK: Events

    func testOnlyTransitionsBecomeEvents() {
        var log = EventLog()
        log.notePower(onAC: true, at: now)
        log.notePower(onAC: true, at: now)
        log.notePower(onAC: false, at: now.addingTimeInterval(1))
        log.noteNetwork(online: true, at: now)
        log.noteNetwork(online: false, at: now.addingTimeInterval(2))
        log.add(.appOpened("Xcode"), at: now.addingTimeInterval(3))
        let all = now..<now.addingTimeInterval(10)
        XCTAssertEqual(log.events(in: all).map(\.kind), [.chargerDisconnected, .networkLost, .appOpened("Xcode")])
        XCTAssertEqual(log.events(in: all, includingApps: false).count, 2)
    }

    // MARK: Wording

    private func lanes(_ value: Double) -> [LaneModel] {
        [LaneModel(category: .cpu, scale: .percent, bars: [LaneBar(value: value, peak: value, status: LaneStatus.status(for: .cpu, value: value)), nil])]
    }

    func testAppIsNamedOnlyWhenItExplainsTheLoad() {
        func detail(_ percent: Double) -> String {
            MomentSummary.past(title: "", lanes: lanes(90), bar: 0, apps: moment("Xcode", percent: percent, at: now), events: []).detail
        }
        XCTAssertEqual(detail(60), "CPU busy, mostly Xcode")
        XCTAssertEqual(detail(40), "CPU busy")
    }

    func testQuietEmptyAndEventMoments() {
        XCTAssertEqual(MomentSummary.past(title: "", lanes: lanes(5), bar: 0, apps: nil, events: []).detail, "Nothing unusual")
        XCTAssertEqual(MomentSummary.past(title: "", lanes: lanes(5), bar: 1, apps: nil, events: []).detail, "Nothing was recorded")
        let slept = TimelineEvent(timestamp: now, kind: .slept)
        XCTAssertEqual(MomentSummary.past(title: "", lanes: lanes(5), bar: 1, apps: nil, events: [slept]).detail, "Mac went to sleep")
    }

    func testLastNotableNamesTheLatestProblem() {
        var store = MetricsStore()
        var history = AppHistory()
        XCTAssertNil(MomentSummary.lastNotable(store: store, categories: [.cpu], history: history, now: now))
        let busy = now.addingTimeInterval(-23 * 60)
        store.append(cpu(92, at: busy))
        store.append(cpu(5, at: now.addingTimeInterval(-600)))
        store.append(cpu(99, at: now))
        history.add(moment("Xcode", percent: 80, at: busy))
        XCTAssertEqual(
            MomentSummary.lastNotable(store: store, categories: [.cpu, .memory], history: history, now: now),
            "CPU busy 23 min ago, mostly Xcode"
        )
    }

    func testAgoWording() {
        XCTAssertEqual(MomentSummary.ago(20), "1 min ago")
        XCTAssertEqual(MomentSummary.ago(59 * 60 + 45), "1 h ago")
        XCTAssertEqual(MomentSummary.ago(80 * 60), "1 h 20 min ago")
        XCTAssertEqual(MomentSummary.ago(7.5 * 3600), "7 h ago")
    }

    func testVerdictWaitsUntilTheProblemLasts() {
        let busy = HealthVerdict(title: "CPU is very busy", detail: nil, status: .warning, category: .cpu)
        var store = MetricsStore()
        for second in 0...10 { store.append(cpu(95, at: now.addingTimeInterval(Double(second)))) }
        XCTAssertEqual(VerdictGate.filter(busy, store: store, now: now.addingTimeInterval(9)), .allGood)
        XCTAssertEqual(VerdictGate.filter(busy, store: store, now: now.addingTimeInterval(10)), busy)
        store.append(cpu(20, at: now.addingTimeInterval(11)))
        store.append(cpu(95, at: now.addingTimeInterval(12)))
        XCTAssertEqual(VerdictGate.filter(busy, store: store, now: now.addingTimeInterval(12)), .allGood)
    }

    func testVerdictPicksTheWorstStatusAndNamesTheApp() {
        let verdict = HealthVerdict.make(statuses: [(.cpu, .warning), (.memory, .critical), (.disk, .elevated)], topApp: { "\($0.rawValue) app" })
        XCTAssertEqual(verdict.category, .memory)
        XCTAssertEqual(verdict.detail, "memory app")
        XCTAssertEqual(HealthVerdict.make(statuses: [(.cpu, .elevated)], topApp: { _ in nil }), .allGood)
    }

    func testLaneOrderAndDesktopPower() {
        let all = Set(MetricCategory.allCases)
        XCTAssertEqual(LaneModel.categories(enabled: all), [.cpu, .memory, .gpu, .thermal, .network, .disk, .power])
        XCTAssertEqual(LaneModel.categories(enabled: [.fan, .power], hasBattery: false), [.thermal])
        XCTAssertEqual(LaneModel.categories(enabled: [.power], hasBattery: false, hasSystemPower: true), [.power])
    }

    func testTraceColorsAreVisibleOnBothBackgrounds() {
        for pair in [PaletteContrast.Hex.trace, PaletteContrast.Hex.traceProblem, PaletteContrast.Hex.traceCritical] {
            XCTAssertGreaterThanOrEqual(RGBColor(hex: pair.light)!.contrastRatio(with: PaletteContrast.lightGlassBackground), 4)
            XCTAssertGreaterThanOrEqual(RGBColor(hex: pair.dark)!.contrastRatio(with: PaletteContrast.darkBackground), 4)
        }
    }
}
