import XCTest
@testable import iStatsCore

/// The geometry behind the Battery, Network and Disk pictures.
final class RoutePartGeometryTests: XCTestCase {
    private let end = Date(timeIntervalSince1970: 1_000_000)
    private func points(_ values: [(Double, Double)]) -> [ChartPoint] {
        values.map { ChartPoint(timestamp: end.timeIntervalSince1970 - $0.0, value: $0.1) }
    }
    private func calm(_ values: [(Double, Double)], gap: Double = 10, easing: Int = 9) -> CalmCurve {
        CalmCurve(points: points(values), from: end.addingTimeInterval(-300), to: end, steps: 74, longestGap: gap, easing: easing)
    }

    // MARK: CalmCurve

    func testCalmCurveEndsAtTheLastReadingAndStaysInRange() throws {
        let noisy = (0...300).map { (Double($0), $0 % 2 == 0 ? 10.0 : 30.0) }
        let run = try XCTUnwrap(calm(noisy).runs.first)
        XCTAssertEqual(run.last?.x ?? 0, 1, accuracy: 1e-9)
        XCTAssertEqual(run.last?.y, 10)
        XCTAssertTrue(run.allSatisfy { $0.y >= 10 && $0.y <= 30 })
        let middle = run.filter { $0.x > 0.2 && $0.x < 0.8 }.map(\.y)
        XCTAssertLessThan(try XCTUnwrap(middle.max()) - XCTUnwrap(middle.min()), 1, "Noise is averaged away")
    }

    func testCalmCurveBreaksAtAGap() {
        let curve = calm((0...50).map { (Double($0), 5) } + (200...250).map { (Double($0), 5) })
        XCTAssertEqual(curve.runs.count, 2)
        XCTAssertNil(curve.height(at: 0.5))
        XCTAssertEqual(curve.height(at: 0.95) ?? 0, 5, accuracy: 1e-9)
        XCTAssertNil(calm([]).height(at: 0.5))
        XCTAssertEqual(calm([(20, 4)]).runs, [[.init(x: 280.0 / 300, y: 4)]], "One reading is a dot")
    }

    func testCalmCurveKeepsItsShapeAsTimeMovesOn() {
        let all = (0...400).map { ChartPoint(timestamp: 1_000_000 + Double($0), value: 10 + 8 * sin(Double($0) / 9)) }
        func value(shift: Double) -> Double? {
            let end = Date(timeIntervalSince1970: 1_000_350 + shift)
            return CalmCurve(points: all.filter { $0.timestamp <= end.timeIntervalSince1970 }, from: end.addingTimeInterval(-300), to: end, steps: 75, longestGap: 10)
                .height(at: (1_000_200 - end.timeIntervalSince1970 + 300) / 300)
        }
        XCTAssertEqual(value(shift: 0) ?? 0, value(shift: 3) ?? 1, accuracy: 0.05)
    }

    func testSparseReadingsAreJoinedStraight() {
        let curve = calm([(200, 0), (100, 10)], gap: 1000, easing: 0)
        XCTAssertEqual(curve.height(at: 0.5) ?? 0, 5, accuracy: 0.5)
    }

    // MARK: TrafficScale

    func testTheScaleOfTheBoard() {
        let scale = TrafficScale(down: 21e6, up: 4.2e6)
        XCTAssertEqual(scale.topSpeed, 20e6)
        XCTAssertEqual(scale.baseline, 104, accuracy: 1e-9)
        XCTAssertEqual(scale.length(1e6), 4, accuracy: 1e-9)
    }

    func testBothSidesAlwaysFit() {
        for base in [1000.0, 1024] {
            for down in [0, 1, 900, 5e4, 1e6, 1023 * 1024, 2.2e7, 1.2e9, .infinity, .nan] {
                for up in [0, 3e3, 7e5, 4.4e6, 3e8, .nan] {
                    let scale = TrafficScale(down: down, up: up, base: base)
                    let shown = (down: down.isFinite ? down : 0, up: up.isFinite ? up : 0)
                    XCTAssertGreaterThanOrEqual(scale.baseline - scale.length(shown.down), 19, "\(down) \(up)")
                    XCTAssertLessThanOrEqual(scale.baseline + scale.length(shown.up), TrafficScale.height - 1.9, "\(down) \(up)")
                    XCTAssertEqual(scale.baseline - scale.length(scale.topSpeed), TrafficScale.top, accuracy: 1e-6)
                    XCTAssertGreaterThanOrEqual(scale.baseline, 43)
                }
            }
        }
        XCTAssertLessThan(TrafficScale(down: 2000, up: 500).length(2000), 3, "Idle looks idle")
    }

    func testRoundNumbers() {
        XCTAssertEqual(TrafficScale.round(12, base: 1000), 15)
        XCTAssertEqual(TrafficScale.round(20, base: 1000), 20)
        XCTAssertEqual(TrafficScale.round(850, base: 1000), 1000)
        XCTAssertEqual(TrafficScale.round(1.3 * 1024 * 1024, base: 1024), 1.5 * 1024 * 1024)
        XCTAssertEqual(TrafficScale.round(1010, base: 1024), 1024)
        XCTAssertEqual(TrafficScale.round(0, base: 1000), 1)
    }

    // MARK: ChargeWindow

    func testTheWindowOfTheBoard() throws {
        let zone = try XCTUnwrap(TimeZone(secondsFromGMT: 13 * 3600))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 14, minute: 32)))
        let window = ChargeWindow(now: now, timeZone: zone)
        XCTAssertEqual(calendar.dateComponents([.hour, .minute], from: window.start), DateComponents(hour: 7, minute: 0))
        XCTAssertEqual(calendar.dateComponents([.hour, .minute], from: window.end), DateComponents(hour: 23, minute: 30))
        XCTAssertEqual(window.share(of: now), 7.533 / 16.5, accuracy: 0.001)
        XCTAssertEqual(window.date(atShare: 2), window.end)
        for minutes in stride(from: 0.0, to: 1440, by: 7) {
            let now = now.addingTimeInterval(minutes * 60)
            let share = ChargeWindow(now: now, timeZone: zone).share(of: now)
            XCTAssertTrue((0.454...0.485).contains(share), "\(share)")
        }
    }

    func testTheChargeAhead() throws {
        let later = end.addingTimeInterval(4320)
        XCTAssertNil(ChargeAhead.unknown.charge(at: later, now: end, charge: 50))
        XCTAssertNil(ChargeAhead.stays.charge(at: end.addingTimeInterval(-1), now: end, charge: 50))
        XCTAssertEqual(ChargeAhead.stays.charge(at: later, now: end, charge: 80), 80)
        XCTAssertEqual(ChargeAhead.empties(at: later).charge(at: end.addingTimeInterval(2160), now: end, charge: 50), 25)
        XCTAssertEqual(ChargeAhead.empties(at: later).charge(at: later.addingTimeInterval(60), now: end, charge: 50), 0)
        let fills = ChargeAhead.fills(at: later)
        XCTAssertEqual(try XCTUnwrap(fills.charge(at: end, now: end, charge: 56)), 56, accuracy: 0.01)
        XCTAssertEqual(fills.charge(at: later, now: end, charge: 56), 100)
        var before = 56.0
        for second in stride(from: 0.0, through: 4320, by: 60) {
            let charge = try XCTUnwrap(fills.charge(at: end.addingTimeInterval(second), now: end, charge: 56))
            XCTAssertGreaterThanOrEqual(charge, before - 1e-6)
            before = charge
        }
        let bend = try XCTUnwrap(fills.bend(now: end, charge: 56, in: ChargeWindow(now: end)))
        XCTAssertEqual(bend.start.y, 56)
        XCTAssertEqual(bend.end.y, 100)
        XCTAssertNil(ChargeAhead.stays.bend(now: end, charge: 56, in: ChargeWindow(now: end)))
    }

    // MARK: DriveArrangement

    func testDrivesFitAndDoNotOverlap() {
        XCTAssertEqual(DriveArrangement(externalCount: 1).startup.width, 262)
        XCTAssertEqual(DriveArrangement(externalCount: 1).externals, [CGRect(x: 270, y: 0, width: 122, height: 132)])
        XCTAssertEqual(DriveArrangement(externalCount: -1).externals, [])
        for height in [132.0, 88, 75, 54] { for count in 0...8 {
            let drives = DriveArrangement(externalCount: count, height: height)
            let space = CGRect(x: 0, y: 0, width: 392, height: height)
            XCTAssertEqual(drives.externals.count + drives.hiddenCount, count)
            XCTAssertEqual(drives.countLine != nil, drives.hiddenCount > 0)
            if height == 132 { XCTAssertEqual(drives.externals.count, min(count, 3)) }
            if count > 0 { XCTAssertGreaterThan(drives.externals.count, 0) }
            for row in drives.externals { XCTAssertGreaterThanOrEqual(row.height, 24) }
            let all = [drives.startup] + drives.externals + (drives.countLine.map { [$0] } ?? [])
            for (index, rect) in all.enumerated() {
                XCTAssertTrue(space.contains(rect))
                for other in all[(index + 1)...] { XCTAssertFalse(rect.intersects(other)) }
            }
        } }
    }

    // MARK: PowerShares

    func testPowerSharesAddUp() throws {
        let shares = try XCTUnwrap(PowerShares(total: 14.2, cpu: 6.3, gpu: 4.6))
        XCTAssertEqual(shares.restWatts, 3.3, accuracy: 1e-9)
        let segments = shares.segments(width: 137)
        XCTAssertEqual(segments.map(\.kind), [.cpu, .gpu, .rest])
        XCTAssertEqual(segments.last.map { $0.x + $0.width } ?? 0, 137, accuracy: 1e-9)
        XCTAssertEqual(segments[1].x - segments[0].width, 2, accuracy: 1e-9)
    }

    func testUnknownPartsJoinTheRest() throws {
        XCTAssertNil(PowerShares(total: nil, cpu: 3))
        XCTAssertNil(PowerShares(total: 0))
        let unknown = try XCTUnwrap(PowerShares(total: 10, cpu: .nan))
        XCTAssertEqual(unknown.restWatts, 10)
        XCTAssertEqual(unknown.segments(width: 100).map(\.width), [100])
        let tooMuch = try XCTUnwrap(PowerShares(total: 10, cpu: 15, gpu: 5))
        XCTAssertEqual(tooMuch.cpuWatts ?? 0, 7.5, accuracy: 1e-9)
        XCTAssertEqual(tooMuch.restWatts, 0)
        XCTAssertEqual(tooMuch.segments(width: 100).map(\.kind), [.cpu, .gpu])
    }
}
