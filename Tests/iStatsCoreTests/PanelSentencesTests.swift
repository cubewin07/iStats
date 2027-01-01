import XCTest
@testable import iStatsCore

final class PanelSentencesTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_700_000_040)

    private func cpu(_ usage: Double, efficiency: Double? = nil) -> CPUSample {
        CPUSample(totalUsage: usage, perCore: [efficiency ?? usage, usage], user: usage, system: 0, idle: 100 - usage,
                  efficiencyCoreCount: efficiency == nil ? nil : 1, performanceCoreCount: efficiency == nil ? nil : 1)
    }

    private func memory(_ pressure: MemoryPressure) -> MemorySample {
        MemorySample(total: 38_654_705_664, used: 23, free: 0, wired: 0, compressed: 0, cached: 0, swapUsed: 0, pressure: pressure)
    }

    private func disk(_ name: String, percent: UInt64) -> DiskSample {
        DiskSample(volumes: [VolumeCapacity(name: name, mountPoint: "/", total: 994_000_000_000, used: 9_940_000_000 * percent, free: 0)])
    }

    // MARK: - Overview

    func testSentenceCaseKeepsNames() {
        for (title, words) in [
            ("GPU Is Turned Off", "GPU is turned off"), ("No Reading Yet", "No reading yet"), ("SoC Hot Spot A", "SoC hot spot A"),
            ("Storage Flash (NAND)", "Storage flash (NAND)"), ("Battery (Sensor 1)", "Battery (sensor 1)"), ("Chipset / SoC", "Chipset / SoC"), ("", "")
        ] { XCTAssertEqual(PanelSentences.sentenceCased(title), words) }
    }

    func testAllWellOnlyWithEveryReading() {
        let readings = PanelSentences.Readings(cpu: cpu(20), memory: memory(.normal))
        XCTAssertEqual(PanelSentences.overview(readings, watching: [.cpu, .memory]).text, "All running well.")

        let missing = PanelSentences.overview(readings, watching: [.cpu, .memory, .gpu])
        XCTAssertEqual(missing.text, "No problems seen. No reading from the GPU.")
        XCTAssertNil(missing.category)
        XCTAssertEqual(PanelSentences.overview(readings, watching: [.cpu, .gpu, .disk]).text,
                       "No problems seen. 2 readings are missing.")
    }

    func testTheWorstProblemComesFirstWithItsLink() {
        let readings = PanelSentences.Readings(cpu: cpu(10), memory: memory(.critical), disk: disk("Samsung T7", percent: 91))
        let both = PanelSentences.overview(readings, watching: [.cpu, .memory, .disk])
        XCTAssertEqual(both.text, "Memory is very tight. One more thing needs a look.")
        XCTAssertEqual(both.category, .memory)
        XCTAssertEqual(both.link, "Memory")
        XCTAssertEqual(both.level, .critical)

        let other = PanelSentences.overview(readings, watching: [.cpu, .disk])
        XCTAssertEqual(other.text, "All running well. Your Samsung T7 is nearly full.")
        XCTAssertEqual(other.link, "Samsung T7")
        XCTAssertEqual(other.pieces.filter(\.isLead).map(\.text), ["All running well."])
        XCTAssertEqual(other.category, .disk)

        let incomplete = PanelSentences.overview(readings, watching: [.cpu, .disk, .gpu])
        XCTAssertEqual(incomplete.text, "Your Samsung T7 is nearly full. No reading from the GPU.", "Not well while a reading is missing")
        XCTAssertEqual(incomplete.pieces.filter(\.isLead).map(\.text).joined(), "Your Samsung T7 is nearly full.")
    }

    func testPausedAndStarting() {
        let readings = PanelSentences.Readings(memory: memory(.critical))
        XCTAssertEqual(PanelSentences.overview(readings, watching: [.memory], isPaused: true).text, "Paused. These are the last readings.")
        XCTAssertEqual(PanelSentences.overview(.init(), watching: [.cpu, .memory], waiting: [.cpu, .memory]).text, "Taking the first reading.")
        XCTAssertEqual(PanelSentences.overview(.init(), watching: [.cpu, .memory]).text, "No readings right now.")
        XCTAssertEqual(
            PanelSentences.overview(.init(cpu: cpu(5)), watching: [.cpu, .memory], waiting: [.memory]).text,
            "No problems seen. Some readings are still on their way.", "Not well before every reading is there")
        XCTAssertEqual(PanelSentences.overview(.init(), watching: []).text, "Nothing is being watched.")
    }

    func testMacsWithoutFansOrBatteryAreComplete() {
        let readings = PanelSentences.Readings(fan: FanSample(), power: PowerSample(hasBattery: false, powerDrawWatts: 12))
        XCTAssertEqual(PanelSentences.overview(readings, watching: [.fan, .power]).text, "All running well.")
        let low = PanelSentences.Readings(power: PowerSample(hasBattery: true, charge: 9, state: .discharging))
        XCTAssertEqual(PanelSentences.overview(low, watching: [.power]).text, "The battery is down to 9%.")
    }

    func testAChargerThatIsTooWeakLinksToBattery() {
        let power = PowerSample(hasBattery: true, charge: 60, state: .discharging)
        let weak = PanelSentences.overview(.init(cpu: cpu(20), power: power), watching: [.cpu, .power], isChargerTooWeak: true)
        XCTAssertEqual(weak.text, "Your charger is too weak. The battery is helping.")
        XCTAssertEqual(weak.link, "charger")
        XCTAssertEqual(weak.category, .power)
        let tight = PanelSentences.overview(.init(memory: memory(.critical), power: power), watching: [.memory, .power], isChargerTooWeak: true)
        XCTAssertEqual(tight.text, "Memory is very tight. One more thing needs a look.")
        XCTAssertEqual(PanelSentences.overview(.init(cpu: cpu(20)), watching: [.cpu], isChargerTooWeak: true).text, "All running well.", "Battery is off")
    }

    func testAnAlertIsNeverBesideAllWell() {
        func alerts(_ kind: AlertKind, _ condition: String) -> [AlertRecord] {
            var log = AlertLog()
            log.activate(kind, since: start, isNewAlert: true, condition: condition, detail: "")
            return log.active
        }
        let own = PanelSentences.overview(.init(cpu: cpu(60)), watching: [.cpu], alerts: alerts(.cpu, "CPU above 50%"))
        XCTAssertEqual(own.text, "CPU above 50%.")
        XCTAssertEqual(own.category, .cpu)
        XCTAssertEqual(own.link, "CPU above 50%")
        XCTAssertEqual(
            PanelSentences.overview(.init(memory: memory(.critical)), watching: [.memory], alerts: alerts(.memory, "Memory above 80%")).text,
            "Memory is very tight.", "Not told twice")
        XCTAssertEqual(
            PanelSentences.overview(.init(cpu: cpu(5)), watching: [.cpu], alerts: alerts(.batteryFull, "Battery full")).text, "All running well.")
    }

    func testVolumesOfTheSystemAndHotSpotsAreNoProblem() {
        let hidden = DiskSample(volumes: [
            VolumeCapacity(name: "Mac", mountPoint: "/", total: 100, used: 40, free: 60),
            VolumeCapacity(name: "VM", mountPoint: "/System/Volumes/VM", total: 100, used: 99, free: 1, isHidden: true),
        ])
        XCTAssertEqual(PanelSentences.overview(.init(disk: hidden), watching: [.disk]).text, "All running well.")
        let hot = ThermalSample(sensors: [SensorReading(name: "CPU Hot Spot", celsius: 104), SensorReading(name: "CPU Core 1", celsius: 60)], pressure: .nominal)
        XCTAssertEqual(PanelSentences.overview(.init(thermal: hot), watching: [.thermal]).text, "All running well.")
        XCTAssertEqual(
            PanelSentences.overview(.init(cpu: cpu(5), thermal: ThermalSample(sensors: [], pressure: .nominal)), watching: [.cpu, .thermal]).text,
            "No problems seen. No reading from the heat sensors.")
    }

    // MARK: - App card

    private func verdict(cpu values: [Double], memory: [Double]? = nil, keepsAwake: Bool = false, isTopGraphics: Bool = false) -> String {
        let minutes = values.enumerated().map { index, value -> [AppUsage]? in
            [TestApps.app("a", cpu: value, memory: UInt64((memory?[index] ?? 500) * 1e6), gpu: 5)]
        }
        let history = TestApps.history(from: start, minutes: minutes)
        let date = start.addingTimeInterval(Double(values.count) * 60 - 1)
        return PanelSentences.app(TestApps.app("a", gpu: 5), history: history["a"], keepsAwake: keepsAwake, isTopGraphics: isTopGraphics, at: date)
    }

    func testAppVerdicts() {
        let steady = Array(repeating: 10.0, count: 30)
        XCTAssertEqual(verdict(cpu: steady), "About the same as the last 30 minutes.")
        XCTAssertEqual(verdict(cpu: Array(repeating: 10, count: 58)), "About the same as the last hour.")
        XCTAssertEqual(verdict(cpu: steady + Array(repeating: 180, count: 8)), "Busier than usual for the last 8 minutes.")
        XCTAssertEqual(verdict(cpu: steady + [180]), "Busier than usual for the last minute.")
        XCTAssertEqual(verdict(cpu: steady + [180, 180, 10]), "About the same as the last 33 minutes.", "It is over")
        XCTAssertEqual(verdict(cpu: steady + [29]), "About the same as the last 31 minutes.", "Too little to matter")
        XCTAssertEqual(verdict(cpu: steady, memory: (0..<30).map { 2_000 + Double($0) * 30 }), "Memory is up 0.8 GB in the last 29 minutes.")
        XCTAssertEqual(verdict(cpu: steady, keepsAwake: true), "Keeps your Mac awake.")
        XCTAssertEqual(verdict(cpu: steady, isTopGraphics: true), "Uses the graphics chip more than any other app.")
        XCTAssertEqual(verdict(cpu: [10, 200, 200]), "Not watched long enough to compare.")
        XCTAssertEqual(PanelSentences.app(TestApps.app("a"), history: nil, at: start), "Not watched long enough to compare.")
    }

    // MARK: - Panels

    func testMissingReadingsGiveNoSentence() {
        XCTAssertNil(PanelSentences.cpu(nil))
        XCTAssertNil(PanelSentences.memory(nil))
        XCTAssertNil(PanelSentences.gpu(GPUSample()))
        XCTAssertNil(PanelSentences.warmedUp(nil))
        XCTAssertNil(PanelSentences.fans(nil))
        XCTAssertNil(PanelSentences.network(nil, ConnectionFitness(health: nil, fastestDownload: nil)))
        XCTAssertNil(PanelSentences.disk(nil))
        XCTAssertNil(PanelSentences.battery(nil) { _ in "" })
        XCTAssertNil(PanelSentences.alert(nil))
        XCTAssertNil(PanelSentences.timeGained(nil))
        XCTAssertNil(PanelSentences.duration(.infinity))
        XCTAssertNil(PanelSentences.duration(.nan))
    }

    func testCPUMemoryGPUAndDisk() {
        XCTAssertEqual(PanelSentences.cpu(cpu(4)), "Mostly idle.")
        XCTAssertEqual(PanelSentences.cpu(cpu(50), busiest: ("Xcode", 60)), "Xcode does most of the work.")
        XCTAssertEqual(PanelSentences.cpu(cpu(50), busiest: ("Xcode", 40)), "Xcode is the busiest of several apps.")
        XCTAssertEqual(PanelSentences.cpu(cpu(20, efficiency: 80)), "Light work. Efficiency cores carry most of it.")
        XCTAssertEqual(PanelSentences.memory(memory(.normal)), "Pressure is normal. In use, out of 36 GB.")
        XCTAssertEqual(PanelSentences.gpu(GPUSample(utilization: 22, powerWatts: 4.6)), "Light work, drawing 4.6 W.")
        XCTAssertEqual(PanelSentences.gpu(GPUSample(utilization: 90)), "Working hard.")
        XCTAssertEqual(PanelSentences.disk(disk("Mac", percent: 62).volumes.first), "62% of 994 GB is used.")
    }

    func testFansComparedWithTheirUsualSpeed() {
        func say(_ rpm: Int, _ usual: FanCurve.Speed?, fans: Int = 2) -> String? {
            PanelSentences.fans(FanSample(fans: (0..<fans).map { FanReading(name: "\($0)", rpm: rpm, minRPM: 1_200, maxRPM: 7_200) }), usual: usual)
        }
        let usual = FanCurve.Speed(rpm: 2_500, isGuess: false)
        XCTAssertEqual(say(2_490, usual), "Quiet, and normal at this heat.")
        XCTAssertEqual(say(5_120, usual), "Loud, and faster than usual at this heat.")
        XCTAssertEqual(say(3_500, .init(rpm: 3_500, isGuess: true), fans: 1), "You can hear it. Not seen often enough at this heat to compare.")
        XCTAssertEqual(say(2_490, nil), "Quiet. Learning how your fans react.")
        XCTAssertEqual(say(0, usual), "The fans stand still.")
        XCTAssertEqual(PanelSentences.fans(FanSample()), "This Mac cools itself without fans.")
    }

    func testHeatNeverClaimsACause() throws {
        let heat = (0..<30).map { ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0) * 60, value: $0 < 15 ? 48 : 58) }
        let history = TestApps.history(from: start, minutes: (0..<30).map { [TestApps.app("xcode", cpu: $0 < 15 ? 0 : 180, memory: 20_000_000)] })
        let date = start.addingTimeInterval(1_799)
        let warmed = PanelSentences.warmedUp(HeatTimeline(heat: heat, history: history, at: date))
        XCTAssertEqual(warmed, "CPU heat began to rise around the same time as Xcode got busy.")
        XCTAssertEqual(PanelSentences.warmedUp(HeatTimeline(heat: heat, history: AppHistory(), at: date), unit: .fahrenheit),
                       "CPU heat rose by 18°. No app was seen getting busy around the same time.")
        XCTAssertEqual(PanelSentences.warmedUp(HeatTimeline(heat: Array(heat.prefix(15)), history: history, at: date)),
                       "CPU heat has not risen much in the last 30 minutes.")
        XCTAssertEqual(PanelSentences.warmedUp(HeatTimeline(heat: Array(heat.suffix(5)), history: history, at: date)),
                       "Not watched long enough to see what warms it up.")
    }

    func testNetwork() {
        let health = NetworkConnectionHealth(status: .connected, reason: "", isPathSatisfied: true)
        func say(_ latency: Double?) -> String? {
            PanelSentences.network(health, ConnectionFitness(latencyMs: latency, lossPercent: 0, jitterMs: 1, fastestDownload: nil))
        }
        XCTAssertEqual(say(14), "Good enough for video calls and online games.")
        XCTAssertEqual(say(80), "Good enough for video calls.")
        XCTAssertEqual(say(200), "Not good enough for video calls: 200 ms delay.")
        XCTAssertEqual(say(nil), "Connected. How good it is has not been measured.")
        XCTAssertEqual(PanelSentences.fitness(.notSeenYet), "Not seen yet")
    }

    func testBatterySaysAbout() throws {
        let forecast = try XCTUnwrap(BatteryForecast(energyWattHours: 50, drawWatts: 10, chargePercent: 50, date: start))
        XCTAssertEqual(PanelSentences.battery(forecast) { _ in "19:30" }, "The battery lasts until about 19:30.")
        XCTAssertEqual(PanelSentences.battery(forecast, without: ["Xcode", "Safari", "Slack"]) { _ in "21:31" },
                       "Without Xcode, Safari and Slack, it lasts until about 21:31.")
        XCTAssertEqual(PanelSentences.timeGained(forecast.timeGained(byRemoving: 3)), "+2 h 9 m")
        XCTAssertNil(PanelSentences.timeGained(299), "Not worth it")
        XCTAssertEqual(PanelSentences.duration(18_000), "5 h")
        XCTAssertEqual(PanelSentences.duration(1_620), "27 m")
    }

    func testAlertReplay() {
        func say(_ values: [Double], isAverage: Bool = false) -> String? {
            let readings = values.enumerated().map {
                AlertReplay.Reading(date: start.addingTimeInterval(Double($0.offset) * 60), value: $0.element, isAverage: isAverage)
            }
            return PanelSentences.alert(AlertReplay.run(rule: AlertRule(kind: .cpu, threshold: 90), readings: readings))
        }
        let quiet = Array(repeating: 10.0, count: 28)
        XCTAssertEqual(say(quiet + quiet), "Would have stayed quiet in the last hour.")
        XCTAssertEqual(say(quiet + [95] + quiet), "Would have told you once in the last hour.")
        XCTAssertEqual(say(quiet + [95] + quiet + [95], isAverage: true), "Would have told you about 2 times in the last hour.")
        XCTAssertEqual(say([95, 10]), "Not enough readings yet to try this limit.")
    }

    func testGrowthNamesTheTimeItWasWatched() throws {
        let points = (0...40).map { ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0) * 60, value: 2e9 + Double($0) * 21.5e6) }
        let growth = try XCTUnwrap(MemoryGrowth(memory: points, at: start.addingTimeInterval(2_400)))
        XCTAssertEqual(PanelSentences.growth(of: "Safari", growth), "Safari grew by 0.8 GB in the last 40 minutes.")
        XCTAssertEqual(PanelSentences.growthBadge(growth), "+0.8")
    }

    func testOneSentenceAboutTheLargestGrowth() throws {
        func grown(_ megabytes: Double) throws -> MemoryGrowth {
            let points = (0...59).map { ChartPoint(timestamp: start.timeIntervalSince1970 + Double($0) * 60, value: 1e9 + Double($0) / 59 * megabytes * 1_048_576) }
            return try XCTUnwrap(MemoryGrowth(memory: points, at: start.addingTimeInterval(59 * 60)))
        }
        let large = try grown(820), small = try grown(400)
        XCTAssertEqual(PanelSentences.growth([("Safari", large)], watched: 3600), "Safari grew by 0.8 GB in the last hour. The rest held steady.")
        XCTAssertEqual(PanelSentences.growth([("Slack", small), ("Safari", large)], watched: 3600), "Safari grew by 0.8 GB in the last hour. One more app grew.")
        XCTAssertEqual(PanelSentences.growth([("A", small), ("Safari", large), ("B", small)], watched: 3600), "Safari grew by 0.8 GB in the last hour. 2 more apps grew.")
        XCTAssertEqual(PanelSentences.growth([], watched: 3600), "No app grew much in the last hour.")
        XCTAssertEqual(PanelSentences.growth([], watched: 1500), "No app grew much in the last 25 minutes.")
        XCTAssertEqual(PanelSentences.growth([], watched: 1199), "After 20 minutes iStats can tell which apps grow.")
    }

    func testPressureOverTheHour() {
        func say(_ now: MemoryPressure, _ tight: [ClosedRange<TimeInterval>], watched: TimeInterval = 3600) -> String {
            PanelSentences.pressure(now, tight: tight, watched: watched, end: 3600) { "\(Int($0.timeIntervalSince1970))" }
        }
        XCTAssertEqual(say(.normal, []), "Normal for the last hour.")
        XCTAssertEqual(say(.normal, [], watched: 720), "Normal for the last 12 minutes.")
        XCTAssertEqual(say(.normal, [], watched: 10), "Normal now.")
        XCTAssertEqual(say(.normal, [1830...2010]), "Normal now. Tight for 4 minutes at 1830.")
        XCTAssertEqual(say(.normal, [1830...1830]), "Normal now. Tight for a minute at 1830.")
        XCTAssertEqual(say(.normal, [90...150, 1830...2010]), "Normal now. Tight 2 times, last at 1830.")
        XCTAssertEqual(say(.warning, [3390...3600]), "Tight now, for 4 minutes.")
        XCTAssertEqual(say(.warning, [3600...3600]), "Tight now.")
        XCTAssertEqual(say(.critical, [3600...3600]), "Very tight now.")
    }
}
