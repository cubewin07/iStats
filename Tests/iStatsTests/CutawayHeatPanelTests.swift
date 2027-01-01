#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// The Temperature and Fans panels. `CutawayPanelTests` has the checks that hold for every panel.
@MainActor
final class CutawayHeatPanelTests: XCTestCase {
    private static let thermal = PanelDestination.category(.thermal)
    private static let fan = PanelDestination.category(.fan)

    /// For `CutawayPanelTests.Panel.all`.
    static func driver(_ readings: CutawayPanelTests.Panel.Readings, for destination: PanelDestination) -> InstrumentGalleryTelemetryDriver {
        switch readings {
        case .full: return board()
        // One known part, a fan that does not say what it can do, no thermal pressure, and no app was read.
        case .partial: return board(sensors: [("CPU Package", 58)], fans: [FanReading(name: "Fan 1", rpm: 2_400)], pressure: nil, hours: 0.1, hasApps: false)
        case .none: return CutawayShellTests.ShellState.missing.driver(for: destination)
        }
    }

    // MARK: - One moment, one truth

    /// Headline, picture, cards and the bar of the Temperature panel.
    func testTemperatureShowsOneReadingEverywhere() throws {
        let driver = Self.board(), coordinator = driver.coordinator
        let picture = TemperatureFeed(coordinator: coordinator, preferences: driver.preferences)
        let now = WarmUpFeed(coordinator: coordinator, preferences: driver.preferences), sensors = SensorFeed(coordinator: coordinator, preferences: driver.preferences)
        let frame = PanelFeed(destination: Self.thermal, coordinator: coordinator, preferences: driver.preferences)
        func bar() -> String? { frame.bar.items.first { $0.destination == Self.thermal }?.text }
        func check(_ text: String, _ source: MetricSource?, line: UInt = #line) throws {
            let reading = try XCTUnwrap(picture.shown.reading), shown = reading.shown(nil, on: picture.shown.mac), unit = driver.preferences.temperatureUnit
            XCTAssertEqual(shown, source, line: line)
            XCTAssertEqual(reading.part(shown).map { TemperatureReading.degrees($0.celsius, unit) }, text, line: line)
            XCTAssertEqual(bar(), text, line: line)
            let warmUp = try XCTUnwrap(now.shown.warmUp), part = try XCTUnwrap(MetricSource.allCases.first { $0.displayName == warmUp.part })
            let celsius = try XCTUnwrap(warmUp.celsius.last ?? nil)
            XCTAssertEqual(celsius, reading.parts[part]?.celsius, line: line)
            let groups = try XCTUnwrap(sensors.reading)
            for group in groups.groups {
                guard let source = group.source else { continue }
                let hottest = try XCTUnwrap(reading.parts[source])
                XCTAssertTrue(group.sensors.contains { $0.text == TemperatureReading.degrees(hottest.celsius, unit) }, line: line)
                XCTAssertEqual(group.sensors.count, hottest.sensorCount, line: line)
            }
            XCTAssertEqual(groups.groups.reduce(0) { $0 + $1.sensors.count }, reading.sensorCount, line: line)
        }
        try check("58°", .cpu)
        // The next reading, exactly between two degrees.
        let later = Date().addingTimeInterval(1)
        coordinator.handleReadings([.thermal(Sample(value: ThermalSample(sensors: Self.sensors([("CPU Package", 61.5), ("GPU", 55)])), timestamp: later))])
        PictureCostTests.pause(0.1)
        try check("62°", .cpu)
        // A hot spot that belongs to no part: the bar shows the hottest of all, and so does the headline.
        coordinator.handleReadings([.thermal(Sample(
            value: ThermalSample(sensors: Self.sensors([("CPU Package", 60), ("SoC Hot Spot A", 101)])), timestamp: later.addingTimeInterval(1)))])
        PictureCostTests.pause(0.1)
        try check("101°", nil)
        XCTAssertEqual(picture.shown.reading?.sentence(for: nil), "Hot spot on the chip")
        // The limits of a part say nothing about it.
        let content = TemperatureContent(
            reading: picture.shown.reading, selected: nil, unit: .celsius, layout: TemperatureLayout(.full(TemperatureArt.destination), of: picture.shown.mac))
        XCTAssertEqual(content.scaleLabels.map(\.text), ["20°", "105°"])
        driver.preferences.temperatureUnit = .fahrenheit
        PictureCostTests.pause(0.1)
        try check("214°", nil)
    }

    func testFansShowOneReadingEverywhere() throws {
        let driver = Self.board(), coordinator = driver.coordinator
        let picture = FanFeed(coordinator: coordinator, preferences: driver.preferences), now = FanNowFeed(coordinator: coordinator)
        let details = FanDetailsFeed(coordinator: coordinator), frame = PanelFeed(destination: Self.fan, coordinator: coordinator, preferences: driver.preferences)
        func check(_ speeds: [Int], line: UInt = #line) throws {
            let reading = try XCTUnwrap(picture.reading), detail = try XCTUnwrap(details.reading)
            XCTAssertEqual(now.fans.map(\.rpm), speeds, line: line)
            XCTAssertEqual(detail.fans.compactMap { $0.points.last.map { Int($0.value) } }, speeds, line: line)
            XCTAssertEqual(detail.fans.map(\.speed), speeds.map { FanPictureReading.rpm(Double($0)) + " RPM" }, line: line)
            let fastest = FanPictureReading.rpm(Double(try XCTUnwrap(speeds.max())))
            XCTAssertEqual(reading.words(pointedAt: nil, isPaused: false, unit: .celsius)?.speed, fastest + " RPM", line: line)
            XCTAssertEqual(frame.bar.items.first { $0.destination == Self.fan }?.text, fastest, line: line)
        }
        try check([2_310, 2_490])
        let later = Date().addingTimeInterval(6)
        coordinator.handleReadings([.fan(Sample(value: FanSample(fans: Self.fans(3_333, 3_100)), timestamp: later))])
        PictureCostTests.pause(0.1)
        try check([3_333, 3_100])
    }

    /// Heat, speed and the curve come from one set of readings, and the picture is drawn once for it.
    func testASetOfReadingsIsShownOnce() throws {
        let driver = Self.board(), feed = FanFeed(coordinator: driver.coordinator, preferences: driver.preferences)
        var count = 0
        let watching = feed.$reading.dropFirst().sink { _ in count += 1 }
        defer { watching.cancel() }
        let date = Date().addingTimeInterval(1)
        func readings(_ rpm: Int, _ date: Date) -> [MetricReading] {
            [.fan(Sample(value: FanSample(fans: Self.fans(rpm, rpm)), timestamp: date)),
             .thermal(Sample(value: ThermalSample(sensors: Self.sensors([("CPU Package", 63)])), timestamp: date))]
        }
        driver.coordinator.handleReadings(readings(2_800, date))
        PictureCostTests.pause(0.1)
        XCTAssertEqual(count, 1)
        // Nobody can see it: nothing happens, and then everything at once.
        feed.setSeen(false)
        driver.coordinator.handleReadings(readings(2_900, date.addingTimeInterval(1)))
        PictureCostTests.pause(0.1)
        XCTAssertEqual(count, 1)
        feed.setSeen(true)
        XCTAssertEqual(count, 2)
        XCTAssertEqual(feed.reading?.words(pointedAt: nil, isPaused: false, unit: .celsius)?.speed, "2,900 RPM")
    }

    // MARK: - Temperature

    func testEachFamilyDrawsItsOwnMac() {
        func family(_ name: String?, _ identifier: String?, hasBattery: Bool) -> TemperatureFeed.Shown {
            let driver = Self.board(machine: name == nil && identifier == nil ? nil : Machine(productName: name, modelIdentifier: identifier), hasBattery: hasBattery)
            return TemperatureFeed(coordinator: driver.coordinator, preferences: driver.preferences).shown
        }
        for (name, hasBattery, expected) in [
            ("MacBook Pro (14-inch, 2024)", true, .macBookPro), ("MacBook Air (13-inch, M3, 2024)", true, .macBookAir), ("Mac mini (2024)", false, .macMini),
            ("Mac Studio (2025)", false, .macStudio), ("iMac (24-inch, 2024)", false, .iMac),
        ] as [(String, Bool, MachineFamily)] {
            XCTAssertEqual(family(name, nil, hasBattery: hasBattery).mac.family, expected, name)
            XCTAssertNil(family(name, nil, hasBattery: hasBattery).macName)
        }
        XCTAssertEqual(family(nil, nil, hasBattery: true).mac.family, .macBookPro)
        XCTAssertEqual(family(nil, "Mac99,1", hasBattery: true).mac.family, .macBookPro)
        XCTAssertEqual(family(nil, "Mac99,1", hasBattery: false).mac.family, .macMini)
        let pro = family("Mac Pro (2023)", nil, hasBattery: false)
        XCTAssertEqual(pro.macName, "Mac Pro (2023)", "Drawn as another Mac, so it is named")
        XCTAssertEqual(pro.fanCount, 2)
    }

    func testTheRangeSaysSinceWhen() throws {
        let shown = TemperatureFeed(coordinator: Self.board(hours: 0.2).coordinator, preferences: Self.board(hours: 0.2).preferences).shown
        // Shortly after midnight the board's readings do reach back to it.
        let minutes = Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 60
        try XCTSkipIf(minutes < 20, "Too soon after midnight")
        let details = try XCTUnwrap(shown.reading?.details(for: .cpu, .celsius).first)
        XCTAssertTrue(details.contains(" since "), details)
        XCTAssertFalse(details.contains("today"), details)
    }

    func testTheCardFollowsTheHotterOfProcessorAndGraphics() {
        func source(_ cpu: Double?, _ gpu: Double?, before: MetricSource? = nil) -> MetricSource {
            WarmUp.source(ThermalSample(sensors: Self.sensors([("CPU", cpu), ("GPU", gpu)].compactMap { name, value in value.map { (name, $0) } })), before: before)
        }
        XCTAssertEqual(source(58, 51), .cpu)
        XCTAssertEqual(source(58, 70), .gpu)
        XCTAssertEqual(source(58, 59), .cpu)
        XCTAssertEqual(source(58, 59, before: .gpu), .gpu, "It keeps its place")
        XCTAssertEqual(source(62, 59, before: .gpu), .cpu)
        XCTAssertEqual(source(nil, 40), .gpu)
        XCTAssertEqual(source(nil, nil), .peak)
    }

    func testTheHeatSentenceAndTheLanes() throws {
        let driver = Self.board(), warmUp = try XCTUnwrap(WarmUpFeed(coordinator: driver.coordinator, preferences: driver.preferences).shown.warmUp)
        XCTAssertEqual(warmUp.part, "CPU")
        XCTAssertTrue(warmUp.sentence.hasPrefix("Heat rose around the same time as Xcode got busy, 1"), warmUp.sentence)
        XCTAssertEqual(warmUp.lanes.first?.name, "Xcode")
        let xcode = try XCTUnwrap(warmUp.lanes.first)
        XCTAssertEqual(xcode.latest ?? 0, 182, accuracy: 0.01, "The number of the latest reading, not of a minute")
        XCTAssertNotNil(xcode.icon)
        let starts = warmUp.minutes.map(\.timeIntervalSince1970)
        XCTAssertEqual(Lanes.value(xcode.values, now: xcode.now, starts: starts, at: starts[3] + 20), xcode.values[3])
        XCTAssertNil(Lanes.value(xcode.values, now: xcode.now, starts: starts, at: starts[0] - 20))
        XCTAssertEqual(TemperatureNow.words(.nominal), "Thermal pressure: nominal")
        XCTAssertEqual(TemperatureNow.words(nil), "Thermal pressure: not reported")
    }

    /// Lists as `ThermalSampler` names them. The laptop's was recorded on an M-series MacBook Pro; the desktop is put together
    /// from the names in the code.
    func testSensorListsOfALaptopAndADesktop() {
        func groups(_ names: [String], hasBattery: Bool) -> SensorGroups {
            var order = SensorGroups.Order()
            let sample = Sample(value: ThermalSample(sensors: names.enumerated().map { SensorReading(name: $0.element, celsius: 40 + Double($0.offset)) }))
            return SensorGroups(sample, hasBattery: hasBattery, unit: .celsius, order: &order)
        }
        let laptop = groups(CutawayMac.laptopSensors, hasBattery: true)
        XCTAssertEqual(laptop.groups.map(\.title), ["CPU", "GPU", "Storage", "Battery", "Other sensors"], "No sensor for the memory")
        XCTAssertEqual(laptop.groups.map(\.sensors.count), [17, 3, 1, 4, 8])
        XCTAssertEqual(laptop.sensorCount, 33)
        let desktop = groups(CutawayMac.desktopSensors, hasBattery: false)
        XCTAssertEqual(desktop.groups.map(\.title), ["CPU", "GPU", "Storage", "Other sensors"])
        XCTAssertEqual(desktop.groups.last?.sensors.count, 3, "Nothing is left out, not even a battery that is not there")
        XCTAssertEqual(groups(["Heatsink"], hasBattery: false).groups.map(\.title), ["Other sensors"])
    }

    func testSensorsKeepTheirPlace() {
        var order = SensorGroups.Order()
        XCTAssertEqual(order.sorted([("A", 40), ("B", 60), ("C", 50)]), ["B", "C", "A"])
        XCTAssertEqual(order.sorted([("A", 90), ("B", 60), ("C", 50)]), ["B", "C", "A"], "A list that jumps cannot be read")
        XCTAssertEqual(order.sorted([("A", 90), ("C", 50), ("D", 99)]), ["C", "A", "D"])
    }

    func testSensorNamesAndSearch() throws {
        func groups(_ sensors: [(String, Double)], _ unit: Units.TemperatureUnit = .celsius) -> SensorGroups {
            var order = SensorGroups.Order()
            return SensorGroups(Sample(value: ThermalSample(sensors: Self.sensors(sensors))), hasBattery: true, unit: unit, order: &order)
        }
        XCTAssertEqual(groups([("CPU Package", 58.26)]).groups[0].sensors[0].exact, "58.3°", "The old panel had one decimal")

        let twins = groups([("GPU", 50), ("GPU", 40), ("Memory Proximity", 41), ("CPU Package", .nan)])
        XCTAssertEqual(twins.groups[0].sensors.map(\.name), ["GPU", "GPU 2"])
        XCTAssertEqual(twins.sensorCount, 3)
        XCTAssertEqual(twins.matching("prox").map(\.title), ["Memory"])
        XCTAssertEqual(twins.matching("gpu").first?.sensors.count, 2)
        XCTAssertEqual(twins.matching("gpu 2").first?.sensors.map(\.name), ["GPU 2"])
        XCTAssertEqual(twins.matching(" ").count, 2)
        XCTAssertTrue(twins.matching("xyz").isEmpty)
    }

    /// One known part, none, 60 sensors, and Fahrenheit.
    func testTemperatureRendersWhateverMacOSReports() async throws {
        let many = (1...60).map { ("CPU Performance Core \($0)", 40 + Double($0) / 3) }
        for (name, driver, words) in [
            ("one", Self.board(sensors: [("CPU Package", 58)]), ["CPU package, 58°"]), ("none", Self.board(sensors: [("Heatsink", 41), ("Ambient", 30)]), ["Other sensors"]),
            ("60", Self.board(sensors: many), ["Find a sensor", "60 sensors", "Performance core 60, 60°"]),
            ("fahrenheit", Self.board(unit: .fahrenheit), ["Performance cluster 1, 136°"]),
        ] {
            for tab in [PopoverTab.overview, .detail] {
                let spoken = try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.thermal, driver, tab: tab), Self.thermal)
                XCTAssertFalse(spoken.contains { $0.contains("nan") || $0.contains("nil") }, "\(name) \(tab): \(spoken)")
                if tab == .detail { for text in words { XCTAssertTrue(spoken.contains { $0.contains(text) }, "\(name): \(text) is missing in \(spoken)") } }
            }
        }
    }

    func testVoiceOverReadsTemperature() async throws {
        let now = try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.thermal, Self.board()), Self.thermal)
        for text in ["CPU", "What warmed it up", "Thermal pressure: nominal", "Heat rose around the same time as Xcode"] {
            XCTAssertTrue(now.contains { $0.contains(text) }, "\(text) is missing in \(now)")
        }
    }

    func testArrowKeysChooseAPart() throws {
        let laptop = MachineLayout.of(.macBookPro, hasBattery: true)
        let places = laptop.parts.map { PartKeys.Place(source: $0.source, frame: $0.pane.frame, radius: 8) }
        // Every part can be reached from every other one.
        for start in places {
            var seen: Set<MetricSource> = [start.source], next = [start.source]
            while let source = next.popLast() {
                for direction in [PartKeys.Direction.left, .right, .up, .down] {
                    guard let found = PartKeys.next(places, from: source, toward: direction), seen.insert(found).inserted else { continue }
                    next.append(found)
                }
            }
            XCTAssertEqual(seen.count, places.count, "from \(start.source)")
        }
        XCTAssertNotNil(PartKeys.next(places, from: nil, toward: .left))
        XCTAssertNil(PartKeys.next([], from: nil, toward: .left))

        let window = Self.window(CutawayShellTests.panel(Self.thermal, Self.board()))
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.6)
        let keys = try XCTUnwrap(DrawingGallery.views(PartKeys.KeyView.self, in: window.contentView).first)
        XCTAssertTrue(keys.acceptsFirstResponder)
        XCTAssertEqual(keys.keys?.selected, .cpu)
        var chosen: Set<MetricSource> = []
        for (key, code) in [(NSRightArrowFunctionKey, 124), (NSDownArrowFunctionKey, 125), (NSLeftArrowFunctionKey, 123), (NSUpArrowFunctionKey, 126)] as [(Int, UInt16)] {
            let text = String(UnicodeScalar(key)!)
            keys.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)))
            PictureCostTests.pause(0.1)
            if let selected = keys.keys?.selected { chosen.insert(selected) }
        }
        XCTAssertGreaterThan(chosen.count, 1)
    }

    // MARK: - Fans

    func testLearningLoudStoppedOneAndNone() async throws {
        func reading(_ driver: InstrumentGalleryTelemetryDriver) -> FanPictureReading? { FanFeed(coordinator: driver.coordinator, preferences: driver.preferences).reading }
        let learning = try XCTUnwrap(reading(Self.board(hours: 0.02)))
        XCTAssertFalse(learning.plot.isLearned)
        XCTAssertEqual(learning.sentence.first, "Learning how your")
        XCTAssertFalse(learning.plot.line.isEmpty, "The estimate is there from the start")
        XCTAssertTrue(try XCTUnwrap(reading(Self.board())).plot.isLearned)

        let loud = Self.board(isLoud: true)
        // Whole minutes: 6, or one more or less.
        XCTAssertTrue(["Loud, after 5 hot", "Loud, after 6 hot", "Loud, after 7 hot"].contains(reading(loud)?.sentence.first), reading(loud)?.sentence.first ?? "-")
        XCTAssertEqual(reading(loud)?.sentence.second.first, "minutes of Xcode.")
        // Without the apps the picture still says that it is loud.
        XCTAssertTrue(try XCTUnwrap(reading(Self.board(isLoud: true, hasApps: false))).sentence.first.hasPrefix("Loud"))

        let stopped = Self.board(fans: Self.fans(0, 0)), details = try XCTUnwrap(FanDetailsFeed(coordinator: stopped.coordinator).reading)
        XCTAssertEqual(details.fans.map(\.speed), ["0 RPM", "0 RPM"])
        XCTAssertEqual(reading(stopped)?.words(pointedAt: nil, isPaused: false, unit: .celsius)?.speed, "0 RPM")

        let one = Self.board(fans: [FanReading(name: "Fan 1", rpm: 2_400)]), single = try XCTUnwrap(FanDetailsFeed(coordinator: one.coordinator).reading)
        XCTAssertEqual(single.fans.map(\.range), ["Not reported"])

        let none = Self.board(fans: [])
        XCTAssertNil(reading(none))
        XCTAssertTrue(FanFeed.isFanless(none.coordinator))
        let spoken = try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.fan, none), Self.fan)
        for text in ["Instead of fans", "Hottest now, CPU, 58°", "Open Temperature", "Nominal"] {
            XCTAssertTrue(spoken.contains { $0.contains(text) }, "\(text) is missing in \(spoken)")
        }
        XCTAssertFalse(spoken.contains { $0.contains("Who makes the heat") || $0.contains("RPM") }, "\(spoken)")
    }

    /// Finding 5: the hottest sensor of this Mac jumped while the fans stayed at their slowest speed. The marker moved with it, and the
    /// line became flat up to 100 degrees.
    func testPeaksMoveNeitherTheMarkerNorTheCurve() throws {
        let fans = [FanReading(name: "Left fan", rpm: 2_317, minRPM: 2_317, maxRPM: 7_826)], driver = Self.board(sensors: [("CPU Package", 62)], fans: fans)
        let start = Date().addingTimeInterval(600), coordinator = driver.coordinator, feed = FanFeed(coordinator: coordinator, preferences: driver.preferences)
        var places: [CGFloat] = []
        for step in 0..<240 {
            let date = start.addingTimeInterval(Double(step) * 2), celsius = step % 30 < 4 ? 88.0 : 62
            coordinator.handleReadings([
                .thermal(Sample(value: ThermalSample(sensors: Self.sensors([("CPU Package", celsius)])), timestamp: date)), .fan(Sample(value: FanSample(fans: fans), timestamp: date)),
            ])
            guard step > 60, step % 10 == 0 else { continue }
            feed.setSeen(false)
            feed.setSeen(true)
            let reading = try XCTUnwrap(feed.reading), marker = try XCTUnwrap(reading.marker(FanLayout(.full(FanArt.destination), reading.plot)))
            XCTAssertEqual(reading.plot.speed(at: try XCTUnwrap(reading.celsius))?.isGuess, false, "The marker is on the bright part")
            places.append(marker.x)
        }
        XCTAssertLessThan(try XCTUnwrap(places.max()) - (try XCTUnwrap(places.min())), 12, "2 degrees")
        XCTAssertGreaterThan(try XCTUnwrap(feed.reading?.plot.speed(at: 90)).rpm, 4_500)
        XCTAssertEqual(feed.reading?.plot.speed(at: 90)?.isGuess, true)
    }

    func testFanDetails() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000), sample = Sample(value: FanSample(fans: Self.fans(2_310, 2_490)), timestamp: start)
        let minutes = [BucketPoint(timestamp: start.timeIntervalSince1970 - 600, min: 1_400, max: 3_900.4, mean: 2_000)]
        let reading = FanDetailsReading(
            sample, plot: FanPlot(curve: FanCurve(), fans: sample.value.fans, celsius: 58), day: DayRange(minutes, at: start),
            clock: { _ in "11:20" }) { _ in [] }
        XCTAssertEqual(reading.fans.map(\.range), ["1,350 to 5,900 RPM", "1,350 to 5,900 RPM"])
        XCTAssertEqual(reading.fans.map(\.share), sample.value.fans.map(FanGauge.words))
        XCTAssertEqual(reading.fastest?.value, "3,900 RPM at 11:20")
        XCTAssertEqual(reading.zones.map(\.name), ["Quiet", "You can hear them", "Loud"])
        XCTAssertTrue(reading.zones[0].value.hasPrefix("Below ") && reading.zones[2].value.hasPrefix("Above "))
        XCTAssertEqual(reading.fans[0].points.last?.value, 2_310)
    }

    /// The rows add up to all processor power, and only busy apps say for how long.
    func testWhoMakesTheHeat() throws {
        let driver = Self.board(), makers = try XCTUnwrap(FanNowFeed(coordinator: driver.coordinator).makers)
        let apps = try XCTUnwrap(driver.coordinator.latestProcesses).value.apps
        XCTAssertEqual(makers.rows.first?.name, "Xcode")
        XCTAssertEqual(makers.rows.last?.name, "Everything else")
        XCTAssertEqual(makers.rows.reduce(0) { $0 + $1.watts }, apps.reduce(0) { $0 + $1.energyWatts }, accuracy: 0.001)
        XCTAssertTrue(try XCTUnwrap(makers.rows.first?.note).hasPrefix("busy for "))
        XCTAssertNil(makers.rows.last?.note)
        XCTAssertFalse(makers.isIdle)
        let idle = Self.board(watts: 0)
        XCTAssertTrue(FanNowFeed(coordinator: idle.coordinator).makers?.isIdle ?? true)
    }

    /// The pointer moves the marker and the words, and SwiftUI draws nothing.
    func testPointingAtTheCurveUpdatesOnlyTheMarker() throws {
        final class Counter { var count = 0 }
        let driver = Self.board(), pictures = Counter(), cards = Counter()
        let panel = CutawayPanel(destination: Self.fan, rememberLastTab: false, coordinator: driver.coordinator, preferences: driver.preferences) { stage in
            let _ = pictures.count += 1
            FanPanelPicture(stage: stage, coordinator: driver.coordinator, preferences: driver.preferences)
        } cards: { tab, moment in
            let _ = cards.count += 1
            FanPanelCards(tab: tab, moment: moment, coordinator: driver.coordinator, preferences: driver.preferences)
        }
        let window = Self.window(panel)
        defer { window.contentView = nil; window.close() }
        PictureCostTests.pause(0.8)
        let pointer = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first { $0.target?.chart == FanPointer.chart })
        let marker = try XCTUnwrap(DrawingGallery.views(FanMarkerView.self, in: window.contentView).first)
        let image = try XCTUnwrap(DrawingGallery.views(PictureLiveView.self, in: marker).first)
        func words() -> String { DrawingGallery.views(ChartNumbersView.self, in: window.contentView).map(\.text).joined(separator: " ") }
        func others() -> Int { DrawingGallery.views(PictureLiveView.self, in: window.contentView).filter { $0 !== image }.reduce(0) { $0 + $1.changeCount } }
        XCTAssertTrue(words().contains("Now, at 58°:"), words())
        let before = (pictures.count, cards.count, others(), image.changeCount)
        for x in stride(from: 60.0, through: 300, by: 12) {
            pointer.point(atX: x)
            PictureCostTests.pause(0.01)
        }
        XCTAssertTrue(words().contains("If it reaches "), words())
        XCTAssertEqual(pictures.count, before.0)
        XCTAssertEqual(cards.count, before.1)
        XCTAssertEqual(others(), before.2)
        XCTAssertGreaterThan(image.changeCount, before.3 + 5)
        pointer.leave()
        PictureCostTests.pause(0.05)
        XCTAssertTrue(words().contains("Now, at 58°:"), words())
        // VoiceOver goes on from there, five degrees at a time, and past the end it is back at now.
        XCTAssertTrue(pointer.accessibilityPerformIncrement())
        PictureCostTests.pause(0.05)
        XCTAssertTrue(words().contains("If it reaches 63°:"), words())
        for _ in 0..<7 { _ = pointer.accessibilityPerformIncrement() }
        XCTAssertEqual(pointer.target?.scrub.model.moment, 98)
        _ = pointer.accessibilityPerformIncrement()
        XCTAssertNil(pointer.target?.scrub.model.moment)
    }

    /// Nothing in these panels can reach the fans.
    func testNothingHereWritesToTheSMC() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for folder in ["Temperature", "Fans"] {
            let url = root.appendingPathComponent("iStats/UI/Cutaway/Panels/\(folder)")
            for file in try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                let text = try String(contentsOf: file, encoding: .utf8)
                for word in ["SMC", "IOKit", "sysctl", "setFan", "write("] { XCTAssertFalse(text.contains(word), "\(word) in \(file.lastPathComponent)") }
            }
        }
    }

    // MARK: - This Mac

    /// The panels and the samplers side by side. `ISTATS_LIVE_HEAT=1`, on the real Mac. Only reads.
    func testReadingsOfThisMac() async throws {
        guard ProcessInfo.processInfo.environment["ISTATS_LIVE_HEAT"] != nil else { throw XCTSkip("Set ISTATS_LIVE_HEAT=1") }
        let (heat, fans, machine) = try await Task.detached { (try ThermalSampler().sample(), try? FanSampler().sample(), MachineReader.read()) }.value
        let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 0), coordinator = driver.coordinator, now = Date()
        coordinator.setMachineForTesting(machine)
        coordinator.handleReadings([.thermal(Sample(value: heat, timestamp: now))] + (fans.map { [.fan(Sample(value: $0, timestamp: now))] } ?? []))
        let shown = TemperatureFeed(coordinator: coordinator, preferences: driver.preferences).shown
        let groups = try XCTUnwrap(SensorFeed(coordinator: coordinator, preferences: driver.preferences).reading)
        print("LIVE \(machine.family), drawn as \(shown.mac.family), pressure \(String(describing: heat.pressure)), fans \(fans?.fans.count ?? -1)")
        for group in groups.groups { print("LIVE \(group.title): \(group.sensors.map { "\($0.name) \($0.exact)" }.joined(separator: ", "))") }
        for (part, reading) in shown.reading?.parts ?? [:] {
            XCTAssertEqual(reading.celsius, ThermalSensorClassifier.peakCelsius(in: heat, for: part))
        }
        XCTAssertEqual(groups.sensorCount, heat.sensors.count)
        let peak = shown.reading.flatMap { $0.part($0.shown(nil, on: shown.mac)) }
        XCTAssertEqual(peak?.celsius, heat.peakTemperatureCelsius)
        print("LIVE headline \(shown.reading?.sentence(for: shown.reading?.shown(nil, on: shown.mac)) ?? "-"), \(peak.map { "\($0.sensor) \($0.celsius)" } ?? "-")")
        for fan in fans?.fans ?? [] { print("LIVE \(fan.name): \(fan.rpm) RPM, \(fan.minRPM ?? -1) to \(fan.maxRPM ?? -1)") }
    }

    // MARK: - Pictures to look at

    /// Writes PNG files of both panels to the folder in `ISTATS_HEAT_DIR`, with the readings of the boards.
    /// `ISTATS_HEAT_MODE=light` or `dark` writes only those, and `ISTATS_HEAT_ONLY` only names with this beginning.
    func testWritesTheHeatPanels() throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_HEAT_DIR"] else { throw XCTSkip("Set ISTATS_HEAT_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        typealias Driver = InstrumentGalleryTelemetryDriver
        func machine(_ name: String) -> Machine { Machine(productName: name, modelIdentifier: nil) }
        let many = Self.boardSensors(.macBookPro) + (1...20).map { ("CPU Performance Core \($0)", 40 + Double($0) / 2) } + [("SoC Hot Spot A", 97), ("Air Intake Left", 31)]
        let mode = ProcessInfo.processInfo.environment["ISTATS_HEAT_MODE"], only = ProcessInfo.processInfo.environment["ISTATS_HEAT_ONLY"]
        for isDark in [false, true] where mode == nil || (mode == "dark") == isDark {
            func write(
                _ name: String, _ destination: PanelDestination, _ driver: @autoclosure () -> Driver, _ tab: PopoverTab = .overview, height: CGFloat = 788
            ) throws {
                guard only.map(name.hasPrefix) ?? true else { return }
                let driver = driver()
                try CutawayShellTests.write(
                    CutawayShellTests.panel(destination, driver, tab: tab), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)\(isDark ? "-Dark" : "").png"))
            }
            func paused(_ driver: Driver) -> Driver {
                driver.coordinator.setSamplingPaused(true)
                return driver
            }
            let tabs = [("", PopoverTab.overview), ("-Details", .detail), ("-History", .history)]
            for (suffix, tab) in tabs {
                try write("A-Temperature\(suffix)", Self.thermal, Self.board(), tab)
                try write("A-Fans\(suffix)", Self.fan, Self.board(), tab)
                try write("A-Temperature-Paused\(suffix)", Self.thermal, paused(Self.board()), tab)
                try write("A-Fans-Paused\(suffix)", Self.fan, paused(Self.board()), tab)
            }
            for (name, family) in [("Air", "MacBook Air (13-inch)"), ("Mini", "Mac mini"), ("Studio", "Mac Studio"), ("iMac", "iMac (24-inch)"), ("Pro", "Mac Pro (2023)")] {
                let mac = machine(family)
                try write("A-Temperature-\(name)", Self.thermal, Self.board(
                    sensors: Self.boardSensors(mac.family), fans: name == "Air" ? [] : name == "Mini" ? [Self.fans(1_500, 0)[0]] : nil, machine: mac, hasBattery: name == "Air"))
            }
            try write("A-Fans-Loud", Self.fan, Self.board(isLoud: true))
            try write("A-Fans-Loud-Details", Self.fan, Self.board(isLoud: true), .detail)
            try write("A-Fans-None", Self.fan, Self.board(sensors: Self.boardSensors(.macBookAir), fans: [], machine: machine("MacBook Air (13-inch)")))
            try write("Fans-Learning", Self.fan, Self.board(hours: 0.02))
            try write("Fans-Stopped", Self.fan, Self.board(fans: Self.fans(0, 0)))
            try write("Fans-One", Self.fan, Self.board(fans: [FanReading(name: "Fan 1", rpm: 2_400)]))
            try write("Fans-One-Details", Self.fan, Self.board(fans: [FanReading(name: "Fan 1", rpm: 2_400)]), .detail)
            try write("Fans-NoWatts", Self.fan, Self.board(watts: 0))
            try write("Temperature-60", Self.thermal, Self.board(sensors: many))
            try write("Temperature-60-Details", Self.thermal, Self.board(sensors: many), .detail)
            try write("Temperature-One", Self.thermal, Self.board(sensors: [("CPU Package", 58)]))
            try write("Temperature-None", Self.thermal, Self.board(sensors: [("Heatsink", 41), ("Ambient", 30)]))
            try write("Temperature-Hot", Self.thermal, Self.board(isLoud: true), .detail)
            try write("Temperature-Fahrenheit", Self.thermal, Self.board(unit: .fahrenheit))
            for (name, destination) in [("Temperature", Self.thermal), ("Fans", Self.fan)] {
                for state in [CutawayShellTests.ShellState.first, .off, .missing] { try write("\(name)-\(state)", destination, state.driver(for: destination)) }
                for height in [700, 560] as [CGFloat] {
                    try write("\(name)-\(Int(height))", destination, Self.board(), height: height)
                    try write("\(name)-Details-\(Int(height))", destination, Self.board(), .detail, height: height)
                }
            }
        }
    }

    // MARK: - Helpers

    private static func window(_ view: some View) -> NSWindow {
        DrawingGallery.window(view, size: CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight), isDark: false, scale: 1)
    }

    static func sensors(_ list: [(String, Double)]) -> [SensorReading] { list.map { SensorReading(name: $0.0, celsius: $0.1) } }
    static func fans(_ left: Int, _ right: Int) -> [FanReading] {
        [FanReading(name: "Left fan", rpm: left, minRPM: 1_350, maxRPM: 5_900), FanReading(name: "Right fan", rpm: right, minRPM: 1_350, maxRPM: 5_900)]
    }

    /// The sensors of the boards, with names that `ThermalSensorClassifier` knows. All of them invented.
    static func boardSensors(_ family: MachineFamily) -> [(String, Double)] {
        let parts = TemperatureReading.board(family).parts
        return [(.cpu, "CPU Performance Cluster"), (.gpu, "GPU Cluster"), (.memory, "Memory Proximity"), (.ssd, "Storage Flash"), (.battery, "Battery Cell")]
            .flatMap { (source: MetricSource, name: String) in
                parts[source].map { part in (1...part.sensorCount).map { ("\(name) \($0)", part.celsius - Double($0 - 1) * 0.8) } } ?? []
            }
    }

    /// The readings of the boards `A-Temperature` and `A-Fans`, all of them invented.
    /// - Parameter hours: How long iStats has been reading. Left out, since before midnight.
    static func board(
        sensors: [(String, Double)]? = nil, fans: [FanReading]? = nil, isLoud: Bool = false, pressure: ThermalPressure? = .nominal, hours: Double? = nil,
        machine: Machine? = Machine(productName: "MacBook Pro (14-inch, 2024)", modelIdentifier: nil), hasBattery: Bool = true, hasApps: Bool = true,
        watts: Double = 1, unit: Units.TemperatureUnit = .celsius
    ) -> InstrumentGalleryTelemetryDriver {
        let now = Date(), midnight = Calendar.current.startOfDay(for: now)
        let start = hours.map { now.addingTimeInterval($0 * -3600) } ?? min(midnight, now.addingTimeInterval(-7200))
        // Other readings for the bottom bar. The curve must learn only from those below.
        let driver = InstrumentGalleryTelemetryDriver(seedSampleCount: 0), coordinator = driver.coordinator
        coordinator.samplesProcessesOnDemand = false
        driver.preferences.temperatureUnit = unit
        if let machine { coordinator.setMachineForTesting(machine) }
        let other = CutawayShellTests.coordinator().coordinator
        coordinator.handleReadings([
            other.latestCPU.map { .cpu($0) }, other.latestMemory.map { .memory($0) }, other.latestGPU.map { .gpu($0) }, other.latestNetwork.map { .network($0) },
            other.latestDisk.map { .disk($0) },
        ].compactMap { $0 })
        coordinator.handleReadings([.power(Sample(value: PowerSample(hasBattery: hasBattery, charge: hasBattery ? 78 : nil), timestamp: now))])

        let sensors = sensors ?? boardSensors(.macBookPro), peak = isLoud ? 84.0 : 58
        let speeds = fans ?? (isLoud ? Self.fans(4_950, 5_120) : Self.fans(2_310, 2_490))
        /// How much cooler than now it was.
        func cooler(_ age: TimeInterval) -> Double {
            let minutes = age / 60, wave = 1.2 * sin(age / 137) + 0.8 * sin(age / 61)
            if isLoud { return minutes < 6 ? max(0, minutes - 1) * 1.44 : min(26, 16 + (minutes - 6) * 4) + wave }
            if minutes < 13 { return max(0, minutes - 5) * 1.3 + (age < 5 ? 0 : wave / 2) }
            // Once today it was 71 degrees.
            return 10.4 + wave / 4 - 23.4 * exp(-pow((minutes - 75) / 14, 2))
        }
        func speed(_ celsius: Double) -> Double { 1_350 + 4_550 / (1 + exp(-(celsius - 70) / 10)) }
        let total = now.timeIntervalSince(start)
        var ages = Array(stride(from: total, to: 3_600, by: -30)) + Array(stride(from: min(total, 3_600), to: 0, by: -5))
        ages.append(0)
        // One by one: the curve learns from each set.
        for age in ages {
            let date = now.addingTimeInterval(-age), less = age == 0 ? 0 : cooler(age), factor = speed(peak - less) / speed(peak)
            coordinator.handleReadings([
                .thermal(Sample(value: ThermalSample(sensors: sensors.map {
                    // The battery hardly notices.
                    let share = $0.0.contains("Battery") ? 0.1 : $0.0.contains("CPU") ? 1 : 0.6
                    return SensorReading(name: $0.0, celsius: (isLoud && $0.0.contains("CPU") ? $0.1 + 26 : $0.1) - less * share)
                }, pressure: pressure), timestamp: date)),
                .fan(Sample(value: FanSample(fans: speeds.map {
                    FanReading(name: $0.name, rpm: $0.rpm == 0 ? (less < -8 ? 1_400 : 0) : max($0.minRPM ?? 0, Int(Double($0.rpm) * factor)), minRPM: $0.minRPM, maxRPM: $0.maxRPM)
                }), timestamp: date)),
            ])
        }

        guard hasApps else { return driver }
        let icons = FileManager.default.temporaryDirectory.appendingPathComponent("istats-panel-icons")
        let apps = CutawayAppTests.boardApps(at: now)
        func busy(_ app: AppUsage, _ minute: Int) -> Double {
            switch app.name {
            case "Xcode": return minute < 14 ? 1 : 0.02
            case "Safari": return (21...24).contains(minute) ? 2.4 : minute == 0 ? 1 : 0.05
            case "WindowServer": return 1
            default: return 0.6
            }
        }
        func scaled(_ app: AppUsage, _ minute: Int) -> AppUsage {
            let share = busy(app, minute), isKnown = ["Xcode", "Safari", "Slack", "Figma", "Spotlight", "Photos", "Music"].contains(app.name)
            return AppUsage(
                id: app.id, name: app.name, bundleID: app.bundleID, appPath: isKnown ? try? CutawayAppTests.inventedIcon(app.name, in: icons) : nil,
                mainPID: app.mainPID, startDate: app.startDate, owner: app.owner, parts: app.parts.map {
                    .init(pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent * share, memoryBytes: $0.memoryBytes,
                          energyWatts: $0.energyWatts * share * watts, gpuPercent: $0.gpuPercent)
                })
        }
        let minutes = min(60, Int(total / 60))
        coordinator.recordAppsForTesting((0...minutes).reversed().map { minute in
            (now.addingTimeInterval(Double(minute) * -60 - 1), apps.map { scaled($0, minute) })
        }, seconds: 60)
        coordinator.updateProcessesForTesting(ProcessSample(skippedCount: 12, apps: apps.map { scaled($0, 0) }))
        return driver
    }
}
#endif
