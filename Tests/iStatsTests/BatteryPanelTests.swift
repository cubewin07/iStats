#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// The Battery panel, and the Power panel of a Mac without a battery. All readings and names are invented.
@MainActor
final class BatteryPanelTests: XCTestCase {
    private static let destination = PanelDestination.category(.power)

    // MARK: - Readings of the boards

    enum Board: String, CaseIterable {
        case battery = "Battery", charging = "Battery-Charging", plugged = "Battery-Plugged", weak = "Battery-Weak"
        case hold = "Battery-Hold", low = "Battery-Low", desktop = "Power"
    }

    /// One reading. `charger` as on the boards, unless `isBare` leaves out what a charger may not say.
    static func sample(
        _ board: Board, charge: Double? = nil, watts: Double? = nil, isBare: Bool = false, charger other: ((ChargerReading) -> ChargerReading)? = nil
    ) -> PowerSample {
        if board == .desktop { return PowerSample(hasBattery: false, powerDrawWatts: watts ?? 12.6, systemWatts: watts ?? 12.6) }
        typealias Offer = ChargerReading.Offer
        let offers = [Offer(volts: 5, amps: 3), Offer(volts: 9, amps: 3), Offer(volts: 15, amps: 3), Offer(volts: 20, amps: 3.5)]
        func charger(_ arriving: Double, _ mac: Double, _ into: Double) -> ChargerReading {
            isBare ? ChargerReading(arrivingWatts: arriving) : ChargerReading(
                sizeWatts: 70, isWireless: false, agreedVolts: 20, agreedAmps: 3.5, offers: offers, arrivingWatts: arriving, arrivingVolts: 19.9,
                arrivingAmps: arriving / 19.9, macWatts: mac, batteryWatts: into)
        }
        let reading: (charge: Double, state: BatteryState, watts: Double, milliamps: Double, charger: ChargerReading?)
        switch board {
        case .battery: reading = (78, .discharging, watts ?? 14.2, -1230, nil)
        case .low: reading = (12, .discharging, watts ?? 14.2, -1230, nil)
        case .charging: reading = (56, .charging, 14.2, 4506, charger(66.2, 14.2, 52))
        case .plugged: reading = (100, .charged, watts ?? 9.6, 0, charger(watts ?? 9.6, watts ?? 9.6, 0))
        case .hold: reading = (80, .acConnected, 9.6, 0, charger(9.6, 9.6, 0))
        case .weak: reading = (58, .acConnected, 41.3, -1057, isBare ? charger(29.1, 0, 0) : ChargerReading(
            sizeWatts: 30, isWireless: false, agreedVolts: 20, agreedAmps: 1.5, offers: offers.map { Offer(volts: $0.volts, amps: min(3, 30 / $0.volts)) },
            arrivingWatts: 29.1, arrivingVolts: 19.8, arrivingAmps: 1.47, macWatts: 41.3, batteryWatts: -12.2))
        case .desktop: preconditionFailure()
        }
        return PowerSample(
            hasBattery: true, charge: charge ?? reading.charge, state: reading.state, cycleCount: 187, condition: "Normal", designCapacity: 8660,
            currentMaxCapacity: 7884, powerDrawWatts: reading.watts, voltageVolts: 11.54, amperageMilliAmps: reading.milliamps, designCycleCount: 1000,
            accessories: isBare ? [] : [.init(name: "Magic Mouse", percent: 64), .init(name: "Magic Keyboard", percent: 88)],
            charger: reading.charger.map { other?($0) ?? $0 })
    }

    /// The day of a board up to 14:32, read once a minute.
    static func board(
        _ board: Board, at now: Date = BoardMoment.now, firstHour: Double? = nil, isPartial: Bool = false, hasApps: Bool = true,
        charger other: ((ChargerReading) -> ChargerReading)? = nil
    ) -> InstrumentGalleryTelemetryDriver {
        func sample(_ board: Board, charge: Double? = nil, watts: Double? = nil, isBare: Bool = false) -> PowerSample {
            Self.sample(board, charge: charge, watts: watts, isBare: isBare, charger: other)
        }
        // Readings for the bottom bar, too old for this panel.
        let driver = InstrumentGalleryTelemetryDriver(referenceDate: now.addingTimeInterval(-40 * 3600), seedSampleCount: 20)
        let coordinator = driver.coordinator
        coordinator.samplesProcessesOnDemand = false
        func hour(_ hour: Double) -> Date { now.addingTimeInterval((hour - 14 - 32.0 / 60) * 3600) }
        func between(_ points: [(Double, Double)], _ x: Double) -> Double {
            guard let next = points.firstIndex(where: { $0.0 >= x }) else { return points[points.count - 1].1 }
            guard next > 0 else { return points[0].1 }
            let (a, b) = (points[next - 1], points[next])
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        let time = 14 + 32.0 / 60
        /// Which reading, at which charge.
        func past(_ x: Double) -> PowerSample {
            switch board {
            case .battery, .low:
                let end = board == .low ? 12.0 : 78
                let charge = (between([(-1, 74), (7, 62), (8.2, 80), (9.2, 96), (9.8, 100), (10.6, 100), (11.4, 95), (12.2, 91), (13, 88), (13.6, 84), (time, 78)], x))
                if x >= 7.8, x < 10.6 {
                    return x < 9.8 ? sampleCharging(charge) : sample(.plugged, watts: 9.6)
                }
                return sample(.battery, charge: x < 10.6 ? charge : 100 - (100 - charge) * (100 - end) / 22)
            case .charging: return x < 14.1 ? sample(.battery, charge: between([(-1, 100), (7, 88), (14.1, 38)], x)) : sample(.charging, charge: between([(14.1, 38), (time, 56)], x))
            case .plugged:
                if x < 12 { return sample(.battery, charge: between([(-1, 100), (8, 90), (12, 62)], x)) }
                if x < 13.4 { return sampleCharging(between([(12, 62), (13.4, 99)], x)) }
                return sample(.plugged, watts: x > 14 && x < 14.12 ? 14 : 9.6)
            case .hold: return x < 9 ? sample(.battery, charge: between([(-1, 95), (9, 70)], x)) : x < 9.5 ? sampleCharging(between([(9, 70), (9.5, 80)], x)) : sample(.hold)
            case .weak: return x < 13.2 ? sample(.battery, charge: between([(-1, 100), (13.2, 66)], x)) : sample(.weak, charge: between([(13.2, 66), (time, 58)], x))
            case .desktop: return sample(.desktop, watts: x > 14.2 && x < 14.3 ? 6 : 12 + 8 * exp(-pow((x - 13.95) / 0.12, 2)) + (abs(x - 11) < 0.01 ? 29 : 0) + sin(x * 40))
            }
        }
        func sampleCharging(_ charge: Double) -> PowerSample {
            let base = sample(.charging, charge: charge)
            return base
        }
        var readings: [MetricReading] = []
        // Before midnight here, so that the day is complete.
        var x = firstHour ?? min(-1, time + Calendar.current.startOfDay(for: now).timeIntervalSince(now) / 3600 - 0.1)
        while x < time - 0.02 {
            readings.append(.power(Sample(value: past(x), timestamp: hour(x))))
            x += 1.0 / 60
        }
        let latest = sample(board, isBare: isPartial)
        for age in stride(from: 60.0, through: 0, by: -2) { readings.append(.power(Sample(value: age == 0 ? latest : past(time - age / 3600), timestamp: now.addingTimeInterval(-age)))) }
        for age in stride(from: 3600.0, through: 0, by: -60) {
            let gpu = age == 0 ? (board == .desktop ? 1.4 : 4.6) : 2 + sin(age / 300)
            if !isPartial { readings.append(.gpu(Sample(value: GPUSample(utilization: 22, powerWatts: gpu), timestamp: now.addingTimeInterval(-age)))) }
        }
        readings.append(.thermal(Sample(value: ThermalSample(sensors: isPartial ? [] : [.init(name: "Battery", celsius: 30.2)]), timestamp: now)))
        // One at a time: the sessions and the verdict follow each set of readings.
        for reading in readings { coordinator.handleReadings([reading]) }

        if hasApps, !isPartial {
            let factor = board == .weak ? 31.2 / 4.1 : 1
            func apps(_ share: Double) -> [AppUsage] {
                Self.apps(at: now).map { app in
                    Self.scaled(app, by: app.name == "Xcode" ? share * factor : 1)
                }
            }
            coordinator.recordAppsForTesting(stride(from: 60, through: 0, by: -1).map { age in
                let isBusy = board == .plugged ? (25...32).contains(age) : age <= 13 || board != .desktop
                return (now.addingTimeInterval(-Double(age) * 60), apps(isBusy ? 1 : 0.1))
            })
            coordinator.updateProcessesForTesting(ProcessSample(
                sleepBlockers: [
                    .init(pid: 801, name: "Music", reason: "Playing", kind: .system), .init(pid: 90, name: "powerd", reason: "", kind: .system),
                ], skippedCount: 12, apps: apps(board == .plugged ? 0.1 : 1)))
        }
        return driver
    }

    static func scaled(_ app: AppUsage, by factor: Double) -> AppUsage {
        AppUsage(
            id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.appPath, mainPID: app.mainPID, startDate: app.startDate, owner: app.owner,
            parts: app.parts.map {
                .init(pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent * factor, memoryBytes: $0.memoryBytes,
                      energyWatts: $0.energyWatts * factor, gpuPercent: $0.gpuPercent)
            })
    }

    static func apps(at now: Date) -> [AppUsage] {
        let icons = FileManager.default.temporaryDirectory.appendingPathComponent("istats-panel-icons")
        return CutawayAppTests.boardApps(at: now).map { app in
            AppUsage(
                id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.owner == .system ? app.appPath : try? CutawayAppTests.inventedIcon(app.name, in: icons),
                mainPID: app.mainPID, startDate: app.startDate, owner: app.owner, parts: app.parts)
        }
    }

    private static func view(_ driver: InstrumentGalleryTelemetryDriver, _ tab: PopoverTab = .overview) -> some View {
        CutawayShellTests.panel(destination, driver, tab: tab)
            .environment(\.timeZone, BoardMoment.zone).environment(\.locale, Locale(identifier: "en_GB"))
    }

    private func reading(_ board: Board, isPartial: Bool = false) throws -> BatteryPanelReading {
        try XCTUnwrap(BatteryPanelModel(coordinator: Self.board(board, isPartial: isPartial).coordinator).reading)
    }

    private let clock = PanelClock(locale: Locale(identifier: "en_GB"), timeZone: BoardMoment.zone)

    // MARK: - One reading everywhere

    func testTheBoardOnBattery() throws {
        let reading = try reading(.battery), battery = reading.battery
        XCTAssertEqual(battery.headlineNumber, "14.2")
        XCTAssertEqual(battery.shares?.totalWatts, 14.2)
        XCTAssertEqual(battery.shares?.gpuWatts, 4.6)
        XCTAssertEqual(battery.shares?.cpuWatts ?? 0, reading.appWatts ?? -1, accuracy: 0.001)
        XCTAssertEqual(battery.chargerDetails(clock: clock.time).first, "Unplugged 10:36")
        XCTAssertEqual(reading.gains?.rows.map(\.app.name), ["Xcode", "Safari", "Slack"])
        XCTAssertEqual(reading.gains?.rows.compactMap { PanelSentences.timeGained($0.seconds) }.count, 3)
        XCTAssertNil(reading.outlook)
        XCTAssertEqual(reading.blockers?.map(\.name), ["Music"], "powerd only passes on what others want")
        XCTAssertEqual(reading.batteryCelsius, 30.2)
        XCTAssertGreaterThan(battery.charges.count, 400)
    }

    func testTheOtherBoards() throws {
        let charging = try reading(.charging)
        XCTAssertNil(charging.gains)
        XCTAssertEqual(charging.outlook?.rows.count, 3)
        XCTAssertEqual(charging.verdict, .strongEnough)
        XCTAssertEqual(charging.connected?.pluggedInAt.map(clock.time), "14:06")

        let full = try reading(.plugged)
        XCTAssertEqual(full.verdict, .plenty(.full))
        XCTAssertEqual(full.battery.fullSince.map(clock.time), "13:24")
        guard case .busy(let app, _)? = full.outlook?.rows.last?.moment else { return XCTFail("\(String(describing: full.outlook))") }
        XCTAssertEqual(app, "Xcode")

        XCTAssertTrue(try reading(.hold).battery.isOnHold)
        XCTAssertEqual(try reading(.hold).verdict, .plenty(.onHold))

        let weak = try reading(.weak)
        XCTAssertTrue(weak.isTooWeak)
        XCTAssertEqual(weak.help?.chargerWatts, 45)
        XCTAssertEqual(weak.help?.app?.name, "Xcode")
        XCTAssertEqual(weak.outlook?.rows.map(\.moment), [.now])

        let desktop = try reading(.desktop)
        XCTAssertEqual(desktop.power?.current.total, 12.6)
        XCTAssertEqual(desktop.apps.map(\.name), ["Xcode", "Safari", "Slack"])
        XCTAssertEqual(desktop.apps.first?.busyMinutes, 14)
        XCTAssertGreaterThanOrEqual(desktop.power?.moments.count ?? 0, 60)
        XCTAssertNil(desktop.gains)
    }

    /// The picture, the cards, the strip and the bottom bar.
    func testEveryPartFollowsTheSameReading() throws {
        let driver = Self.board(.battery), coordinator = driver.coordinator
        let picture = BatteryPanelModel.shared(for: coordinator), cards = BatteryPanelModel.shared(for: coordinator)
        XCTAssertTrue(picture === cards, "Selecting in a card changes the line in the picture")
        let frame = PanelFeed(destination: Self.destination, coordinator: coordinator, preferences: driver.preferences)
        coordinator.handleReadings([.power(Sample(value: Self.sample(.battery, charge: 77, watts: 20), timestamp: BoardMoment.now.addingTimeInterval(2)))])
        PictureCostTests.pause(0.1)
        XCTAssertEqual(picture.reading?.battery.headlineNumber, "20.0")
        XCTAssertEqual(picture.reading?.battery.shares?.totalWatts, 20)
        XCTAssertEqual(picture.reading?.battery.charge, 77)
        XCTAssertEqual(frame.bar.items.first { $0.destination == Self.destination }?.text, "77%")
    }

    // MARK: - The forecast

    func testWithoutDrawOrCapacityThereIsNoForecast() throws {
        for sample in [
            PowerSample(hasBattery: true, charge: 78, state: .discharging, currentMaxCapacity: 7884, voltageVolts: 11.5),
            PowerSample(hasBattery: true, charge: 78, state: .discharging, powerDrawWatts: 14.2),
        ] {
            let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 0)
            driver.coordinator.samplesProcessesOnDemand = false
            driver.coordinator.handleReadings([.power(Sample(value: sample, timestamp: BoardMoment.now))])
            let reading = try XCTUnwrap(BatteryPanelModel(coordinator: driver.coordinator).reading)
            XCTAssertEqual(reading.battery.ahead, .unknown)
            XCTAssertNil(reading.battery.timeLeft(clock: clock.time), "Never 0 h")
            XCTAssertNil(reading.gains)
            XCTAssertFalse(reading.battery.sentences(clock: clock.time).second?.contains("lasts until") ?? false)
        }
    }

    func testSelectingAppsRedrawsTheForecast() throws {
        let model = BatteryPanelModel(coordinator: Self.board(.battery).coordinator)
        let rows = try XCTUnwrap(model.reading?.gains?.rows), before = try XCTUnwrap(model.reading?.battery.ahead)
        guard case .empties(let first) = before else { return XCTFail("\(before)") }
        model.toggle(rows[0])
        model.toggle(rows[1])
        let battery = try XCTUnwrap(model.reading?.battery)
        guard case .empties(let later) = battery.ahead else { return XCTFail("\(battery.ahead)") }
        XCTAssertEqual(battery.original, before)
        XCTAssertEqual(battery.without, ["Xcode", "Safari"])
        XCTAssertGreaterThan(later.timeIntervalSince(first), rows[0].seconds + rows[1].seconds, "Together, not added up")
        XCTAssertTrue(battery.sentences(clock: clock.time).second?.hasPrefix("Without Xcode and Safari, it lasts until about ") ?? false)
        XCTAssertEqual(battery.headlineNumber, "14.2", "Nothing has quit yet")

        model.toggle(rows[0])
        model.toggle(rows[1])
        XCTAssertEqual(model.reading?.battery.ahead, before)
        XCTAssertNil(model.reading?.battery.original)
    }

    // MARK: - Unplugging and plugging in

    func testThePanelFollowsTheChargerWithinOneReading() throws {
        let driver = Self.board(.battery), coordinator = driver.coordinator, model = BatteryPanelModel.shared(for: coordinator)
        func read(_ sample: PowerSample, _ seconds: Double) -> BatteryPanelReading? {
            coordinator.handleReadings([.power(Sample(value: sample, timestamp: BoardMoment.now.addingTimeInterval(seconds)))])
            PictureCostTests.pause(0.05)
            return model.reading
        }
        XCTAssertFalse(model.reading?.battery.isPlugged ?? true)
        let plugged = try XCTUnwrap(read(Self.sample(.charging, charge: 78), 2))
        XCTAssertEqual(plugged.battery.flow, .charging(macWatts: 14.2, batteryWatts: 52))
        XCTAssertNil(plugged.gains)
        XCTAssertNotNil(plugged.outlook)
        XCTAssertEqual(plugged.connected?.pluggedInAt, BoardMoment.now.addingTimeInterval(2))
        XCTAssertEqual(ChargerWords(try XCTUnwrap(plugged.sample.charger), verdict: plugged.verdict).title, "70 W charger")

        let unplugged = try XCTUnwrap(read(Self.sample(.battery), 4))
        XCTAssertEqual(unplugged.battery.flow, .onBattery)
        XCTAssertNotNil(unplugged.gains)
        XCTAssertNil(unplugged.outlook)
        XCTAssertNil(unplugged.connected)
        XCTAssertEqual(unplugged.battery.unpluggedAt, BoardMoment.now.addingTimeInterval(4))
        XCTAssertEqual(unplugged.last?.charger.sizeWatts, 70)
    }

    func testTheWeakStrip() throws {
        func strip(_ board: Board, _ destination: PanelDestination = BatteryPanelTests.destination, isPaused: Bool = false) -> PanelStrip? {
            let driver = Self.board(board)
            if isPaused { driver.coordinator.setSamplingPaused(true) }
            return PanelFeed(destination: destination, coordinator: driver.coordinator, preferences: driver.preferences).state.strip
        }
        XCTAssertEqual(strip(.weak), .weakCharger("Charger too weak. The battery is helping."))
        XCTAssertNil(strip(.weak, .category(.cpu)))
        XCTAssertNil(strip(.charging))
        guard case .paused? = strip(.weak, isPaused: true) else { return XCTFail("Paused comes first") }
    }

    // MARK: - Charger tab

    func testACompleteCharger() throws {
        let words = ChargerWords(try XCTUnwrap(Self.sample(.charging).charger), verdict: .strongEnough)
        XCTAssertEqual(words.arriving, "66.2")
        XCTAssertEqual(words.ofSize, "of 70 W in use")
        XCTAssertEqual(words.whereItGoes, [.init(name: "Running the Mac", value: "14.2 W"), .init(name: "Into the battery", value: "52.0 W")])
        XCTAssertEqual(words.connection, [
            .init(name: "Type", value: "USB-C Power Delivery"), .init(name: "Agreed", value: "20 V, 3.5 A"),
            .init(name: "Arriving now", value: "19.9 V, 3.33 A"), .init(name: "Can also supply", value: "5, 9 and 15 V"),
        ])
        XCTAssertEqual(ChargerWords(try XCTUnwrap(Self.sample(.plugged).charger), verdict: .plenty(.full)).whereItGoes.last?.value, "0 W, it is full")
        let weak = ChargerWords(try XCTUnwrap(Self.sample(.weak).charger), verdict: .tooWeak)
        XCTAssertEqual(weak.verdict?.text, "It gives all it can, and the battery adds the missing 12.2 W.")
        XCTAssertEqual(weak.whereItGoes.last?.value, "0 W, nothing is left over")
        XCTAssertEqual(weak.connection.last?.value, "5, 9 and 15 V, 30 W at most")
    }

    func testAChargerThatSaysLittleOrNothing() {
        let watts = ChargerWords(ChargerReading(sizeWatts: 65, arrivingWatts: 40), verdict: .unknown)
        XCTAssertEqual([watts.title, watts.arriving, watts.ofSize], ["65 W charger", "40.0", "of 65 W in use"])
        XCTAssertTrue(watts.whereItGoes.isEmpty && watts.connection.isEmpty)
        XCTAssertNil(watts.verdict)
        let nothing = ChargerWords(ChargerReading(), verdict: nil)
        XCTAssertEqual(nothing.title, "Charger")
        XCTAssertNil(nothing.arriving)
        XCTAssertNil(nothing.share)
        XCTAssertTrue(nothing.whereItGoes.isEmpty && nothing.connection.isEmpty)
    }

    func testTheSplitAddsUpOrIsHidden() throws {
        let split = try XCTUnwrap(Self.sample(.charging).charger?.split)
        XCTAssertEqual(split.macWatts + split.batteryWatts, 66.2, accuracy: 0.05)
        let contradicting = ChargerReading(sizeWatts: 70, arrivingWatts: 60, macWatts: 14, batteryWatts: 39)
        XCTAssertTrue(ChargerWords(contradicting, verdict: .strongEnough).whereItGoes.isEmpty, "More than 10% apart")
    }

    func testTheLastCharger() throws {
        let last = try XCTUnwrap(reading(.battery).last)
        XCTAssertEqual(BatteryCharger.last(last).map(\.name), ["Charger", "Added", "Highest power"])
        XCTAssertEqual(BatteryCharger.last(last).first?.value, "70 W, USB-C")
        XCTAssertTrue(BatteryCharger.last(last)[1].value.contains("% in 2 h 4"), BatteryCharger.last(last)[1].value)
        XCTAssertEqual(clock.moment(BoardMoment.now.addingTimeInterval(-86_400), now: BoardMoment.now).split(separator: " ").count, 2, "With the day")
    }

    func testHealth() {
        let now = BatteryHealth.now(Self.sample(.battery), celsius: 30.2, unit: .celsius)
        XCTAssertEqual(now.map(\.value), ["11.54 V", "1,230 mA out", "30°"])
        XCTAssertEqual(BatteryHealth.now(Self.sample(.battery), celsius: 30, unit: .fahrenheit).last?.value, "86°")
        XCTAssertEqual(BatteryHealth.now(PowerSample(hasBattery: true), celsius: nil, unit: .celsius), [])
        XCTAssertEqual(BatteryHealth.percent(PowerSample(hasBattery: true, designCapacity: 100, currentMaxCapacity: 104)), 100)
        XCTAssertNil(BatteryHealth.percent(PowerSample(hasBattery: true)))
    }

    // MARK: - Quitting

    private final class FakeApp: QuittableApp {
        let bundleIdentifier: String?
        let bundleURL: URL?
        var isTerminated = false
        private(set) var requests = 0
        init(_ app: AppUsage) { (bundleIdentifier, bundleURL) = (app.bundleID, app.appPath.map { URL(fileURLWithPath: $0) }) }
        func terminate() -> Bool { requests += 1; isTerminated = true; return true }
        func forceTerminate() -> Bool { XCTFail("Never forced here"); return false }
    }

    private struct FakeApps: QuittableApps {
        let apps: [Int32: FakeApp]
        let started: [Int32: Date]
        func app(pid: Int32) -> (any QuittableApp)? { apps[pid] }
        func startDate(of pid: Int32) async -> Date? { started[pid] }
    }

    func testQuitAsksFirstAndThenOnlyTheSelectedApps() throws {
        let driver = Self.board(.battery), usages = driver.coordinator.latestProcesses?.value.apps ?? []
        let fakes = Dictionary(uniqueKeysWithValues: usages.map { ($0.mainPID, FakeApp($0)) })
        let started = Dictionary(uniqueKeysWithValues: usages.compactMap { app in app.startDate.map { (app.mainPID, $0) } })
        let quitter = AppQuitter(apps: FakeApps(apps: fakes, started: started), patience: .seconds(1), checkInterval: .milliseconds(10))
        let model = BatteryPanelModel(coordinator: driver.coordinator, quitter: quitter)
        let rows = try XCTUnwrap(model.reading?.gains?.rows)
        model.toggle(rows[0])
        model.toggle(rows[1])
        XCTAssertEqual(fakes.values.map(\.requests).reduce(0, +), 0, "Selecting quits nothing")
        model.askToQuit()
        XCTAssertEqual(model.asksToQuit.map(\.name), ["Xcode", "Safari"])
        model.cancelQuit()
        model.confirmQuit()
        PictureCostTests.pause(0.1)
        XCTAssertEqual(fakes.values.map(\.requests).reduce(0, +), 0, "Cancelled")
        model.askToQuit()
        model.confirmQuit()
        PictureCostTests.pause(0.3)
        XCTAssertEqual(rows.map { fakes[$0.app.mainPID]?.requests }, [1, 1, 0])
        XCTAssertEqual(fakes.values.map(\.requests).reduce(0, +), 2)
        XCTAssertEqual(model.requests.map(\.report), [.hasQuit, .hasQuit])

        // Gone from the next reading, and so from the forecast.
        driver.coordinator.updateProcessesForTesting(ProcessSample(apps: usages.filter { !["Xcode", "Safari"].contains($0.name) }))
        PictureCostTests.pause(0.1)
        XCTAssertEqual(model.selection, [])
        XCTAssertNil(model.reading?.battery.original)
    }

    // MARK: - States

    func testAllVariantsAreDrawn() throws {
        var seen: [PowerStateVariant: Data] = [:]
        for variant in PowerStateVariant.allCases {
            let driver: InstrumentGalleryTelemetryDriver
            switch variant {
            case .charging: driver = Self.board(.charging)
            case .onHold: driver = Self.board(.hold)
            case .powerDeficit: driver = Self.board(.weak)
            case .discharging: driver = Self.board(.battery)
            case .lowBattery: driver = Self.board(.low)
            case .charged: driver = Self.board(.plugged)
            case .acDesktop: driver = Self.board(.desktop)
            case .unavailable: driver = CutawayShellTests.ShellState.missing.driver(for: Self.destination)
            }
            if variant != .unavailable { XCTAssertEqual(driver.coordinator.latestPower?.value.variant, variant) }
            for isDark in [false, true] {
                let bitmap = try CutawayShellTests.bitmap(Self.view(driver), size: PanelLightArt.size, isDark: isDark, scale: 1, settle: 0.12)
                let pixels = Data(bytes: try XCTUnwrap(bitmap.bitmapData), count: bitmap.bytesPerRow * bitmap.pixelsHigh)
                if isDark { XCTAssertFalse(seen.values.contains(pixels), "\(variant)"); seen[variant] = pixels }
            }
        }
        XCTAssertEqual(seen.count, 8)
    }

    /// While nobody can see the panel nothing is worked out, and pausing changes no number.
    func testAPanelNobodySeesDoesNothing() {
        let driver = Self.board(.battery), model = BatteryPanelModel(coordinator: driver.coordinator), before = model.updateCount
        model.setSeen(false)
        for second in 1...5 {
            driver.coordinator.handleReadings([.power(Sample(value: Self.sample(.battery, watts: 15), timestamp: BoardMoment.now.addingTimeInterval(Double(second))))])
            PictureCostTests.pause(0.02)
        }
        XCTAssertEqual(model.updateCount, before)
        XCTAssertEqual(model.reading?.battery.headlineNumber, "14.2")
        model.setSeen(true)
        XCTAssertEqual(model.updateCount, before + 1)
        XCTAssertEqual(model.reading?.battery.headlineNumber, "15.0")
    }

    /// Moving the pointer changes AppKit text only: the panel is not laid out again.
    func testPointingAtTheDayReadsAnyTime() throws {
        let reading = try reading(.battery).battery, layout = BatteryLayout(.full(Self.destination))
        func label(_ hour: Double?) -> [String] {
            BatteryPicture.times(reading, at: hour.map { BoardMoment.hour($0).timeIntervalSince1970 }, layout: layout, clock: clock.time).map(\.text)
        }
        XCTAssertEqual(label(nil).prefix(2), ["7:00", "Now, 78%"])
        XCTAssertTrue(label(nil).last?.hasPrefix("empty ") ?? false)
        XCTAssertTrue(label(9)[1].hasPrefix("9:00"), "\(label(9))")
        XCTAssertTrue(label(17)[1].hasPrefix("17:00"), "\(label(17))")
        XCTAssertEqual(label(17).count, 2, "The time pointed at has the place of the end")
    }

    func testPointingChangesOnlyTheTextThatFollows() async throws {
        for board in [Board.battery, .desktop] {
            let reading = try reading(board), scrub = ChartScrub(), cache = PictureCache(), stage = PictureStage.full(Self.destination, hasBattery: board == .battery)
            let view = Group {
                if let power = reading.power {
                    PowerPicture(reading: power, stage: stage, selected: .constant(nil), scrub: scrub, cache: cache)
                } else {
                    BatteryPicture(reading: reading.battery, stage: stage, scrub: scrub, cache: cache)
                }
            }
            let window = DrawingGallery.window(view, size: stage.size, isDark: true, scale: 1)
            defer { window.close() }
            try await DrawingGallery.waitForPicture(in: window)
            let texts = try XCTUnwrap(DrawingGallery.views(PointedTextView.self, in: window.contentView).first)
            let before = texts.items, drawings = CutawayPanelTests.drawings(in: window)
            let points = reading.power?.scrubPoints ?? reading.battery.scrubPoints
            scrub.change {
                $0.point(
                    at: BoardMoment.now.addingTimeInterval(-1500).timeIntervalSince1970, on: board == .battery ? BatteryPicture.chart : PowerPicture.chart,
                    points: points, longestGap: 1800)
            }
            XCTAssertNotEqual(texts.items, before, "\(board)")
            if board == .desktop { XCTAssertTrue(texts.items.contains { $0.text == "25 min ago" }, "\(texts.items.map(\.text))") }
            try await Task.sleep(nanoseconds: 150_000_000)
            XCTAssertEqual(CutawayPanelTests.drawings(in: window), drawings, "The picture stays")
        }
    }

    /// `ISTATS_BATTERY_LIVE=1`: what the panel says about this Mac, to compare with `pmset -g batt` and System Information.
    /// Names of chargers and accessories are left out.
    func testPrintsThisMac() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_BATTERY_LIVE"] != nil else { throw XCTSkip("Set ISTATS_BATTERY_LIVE=1") }
        let power = try PowerSampler().sample()
        guard power.hasBattery else { throw XCTSkip("No battery here") }
        let words = power.charger.map { ChargerWords($0, verdict: nil) }
        print("LIVE charge \(power.charge ?? -1), state \(power.state?.rawValue ?? "-"), cycles \(power.cycleCount ?? -1), condition \(power.condition ?? "-")")
        print("LIVE health \(BatteryHealth.percent(power) ?? -1), full \(power.currentMaxCapacity ?? -1) of \(power.designCapacity ?? -1)")
        print("LIVE charger size \(power.charger?.sizeWatts ?? -1), arriving \(words?.arriving ?? "-"), rows \(words?.connection ?? []), split \(words?.whereItGoes ?? [])")
    }

    // MARK: - Pictures to look at

    /// `ISTATS_BATTERY_DIR=<folder>`: every tab with the readings of the boards. `ISTATS_BATTERY_ONLY=light` or `dark` writes half of them.
    func testWritesTheBatteryPanel() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["ISTATS_BATTERY_DIR"] else { throw XCTSkip("Set ISTATS_BATTERY_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for isDark in [false, true] where environment["ISTATS_BATTERY_ONLY"].map({ $0 == (isDark ? "dark" : "light") }) ?? true {
            func write(_ name: String, _ driver: InstrumentGalleryTelemetryDriver, _ tab: PopoverTab = .overview, height: CGFloat = 788, prepare: (MetricsCoordinator) -> Void = { _ in }) throws {
                let model = BatteryPanelModel.shared(for: driver.coordinator)
                prepare(driver.coordinator)
                try CutawayShellTests.write(
                    Self.view(driver, tab), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)\(isDark ? "-Dark" : "").png"))
                withExtendedLifetime(model) {}
            }
            for board in Board.allCases {
                for tab in CutawayTabs.tabs(for: Self.destination, hasBattery: board != .desktop) where tab == .overview || [.battery, .weak, .desktop].contains(board) || tab == .charger {
                    try write("\(board.rawValue)-\(tab)", Self.board(board), tab)
                }
            }
            func select(_ coordinator: MetricsCoordinator, asks: Bool) {
                let model = BatteryPanelModel.shared(for: coordinator)
                for row in (model.reading?.gains?.rows ?? []).prefix(2) { model.toggle(row) }
                if asks { model.askToQuit() }
            }
            try write("Battery-selected", Self.board(.battery)) { select($0, asks: false) }
            try write("Battery-asks", Self.board(.battery)) { select($0, asks: true) }
            for board in [Board.battery, .weak, .desktop] {
                try write("\(board.rawValue)-partial", Self.board(board, isPartial: true))
                try write("\(board.rawValue)-560", Self.board(board), height: 560)
            }
            try write("Battery-Charging-charger-partial", Self.board(.charging, isPartial: true), .charger)
            try write("Battery-health-560", Self.board(.battery), .health, height: 560)
            let midnight = 14 + 32.0 / 60 + Calendar.current.startOfDay(for: BoardMoment.now).timeIntervalSince(BoardMoment.now) / 3600
            try write("Power-since", Self.board(.desktop, firstHour: midnight + 1.2))
            try write("Battery-paused", Self.board(.battery)) { $0.setSamplingPaused(true) }
            for state in [CutawayShellTests.ShellState.first, .off, .missing] { try write("Battery-\(state)", state.driver(for: Self.destination)) }
        }
    }
}
#endif
