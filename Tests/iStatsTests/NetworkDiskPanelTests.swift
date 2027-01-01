#if DEBUG
import AppKit
import SwiftUI
import XCTest
@testable import iStatsCore
@testable import iStats

/// The Network and Disk panels (task 10.16). `CutawayPanelTests` has the checks that hold for every panel.
/// Every name, address and drive is invented, and no real drive is ever ejected.
@MainActor
final class NetworkDiskPanelTests: XCTestCase {
    private static let networkPanel = PanelDestination.category(.network), diskPanel = PanelDestination.category(.disk)

    // MARK: - Network: one moment, one truth

    func testEveryPartOfTheNetworkShowsTheSameReading() throws {
        let driver = Self.board(), coordinator = driver.coordinator, preferences = driver.preferences
        let picture = NetworkFeed(coordinator: coordinator, preferences: preferences)
        let frame = PanelFeed(destination: Self.networkPanel, coordinator: coordinator, preferences: preferences)
        func check(_ down: String, _ up: String, line: UInt = #line) throws {
            let reading = try XCTUnwrap(picture.reading)
            XCTAssertEqual(reading.down.last.map { reading.rate($0.value).number }, down, line: line)
            XCTAssertEqual(reading.up.last.map { reading.rate($0.value).number }, up, line: line)
            XCTAssertEqual(frame.bar.items.first { $0.destination == Self.networkPanel }?.text, "↓ \(Int(Double(down) ?? 0))", "The bar has no room for decimals", line: line)
        }
        try check("12.4", "1.8")
        let reading = try XCTUnwrap(picture.reading)
        XCTAssertGreaterThan(reading.now.timeIntervalSince1970 - (reading.down.first?.timestamp ?? .infinity), 295, "All five minutes, not only the last one")
        XCTAssertEqual(reading.route, .online(delayMs: 14))
        XCTAssertEqual(reading.link, "Wi-Fi 88%")
        coordinator.handleReadings([.network(Sample(value: Self.network(down: 30, up: 4), timestamp: Date().addingTimeInterval(4)))])
        PictureCostTests.pause(0.1)
        try check("30.0", "4.0")
    }

    func testTheNumbersFollowThePointer() throws {
        let driver = Self.board(), feed = NetworkFeed(coordinator: driver.coordinator, preferences: driver.preferences)
        let reading = try XCTUnwrap(feed.reading), pointer = ChartScrub(), stage = PictureStage.full(NetworkArt.destination)
        let window = DrawingGallery.window(
            NetworkPicture(reading: reading, stage: stage, pointer: pointer), size: CGSize(width: 420, height: stage.height), isDark: false, scale: 1)
        defer { window.close() }
        PictureCostTests.pause(0.4)
        let numbers = try XCTUnwrap(DrawingGallery.views(PointedTextView.self, in: window.contentView).first)
        XCTAssertEqual(numbers.items.map(\.text), ["12.4", "MB/s", "1.8", "MB/s", "now"])
        let surface = try XCTUnwrap(DrawingGallery.views(ChartPointerView.self, in: window.contentView).first)
        let live = DrawingGallery.views(PictureLiveView.self, in: window.contentView), before = live.map(\.changeCount)
        surface.point(atX: 210)
        let point = try XCTUnwrap(reading.read(reading.down, at: pointer.model.moment))
        XCTAssertEqual(numbers.items.first?.text, reading.rate(point.value).number)
        XCTAssertEqual(numbers.items.last?.text, NetworkPicture.age(reading.now.timeIntervalSince1970 - point.timestamp))
        XCTAssertTrue(try XCTUnwrap(surface.accessibilityValue() as? String).contains("2 m"), "\(surface.accessibilityValue() ?? "")")
        XCTAssertEqual(live.map(\.changeCount), before, "Pointing draws no chart again")
        surface.leave()
        PictureCostTests.pause(0.05)
        XCTAssertEqual(numbers.items.last?.text, "now")
    }

    func testTheInterfaceChosenInSettingsApplies() throws {
        let driver = Self.board(), coordinator = driver.coordinator, preferences = driver.preferences
        let feed = NetworkFeed(coordinator: coordinator, preferences: preferences)
        preferences.networkInterfaceSelection = "utun3"
        PictureCostTests.pause(0.1)
        let vpn = try XCTUnwrap(feed.reading)
        XCTAssertEqual(vpn.down.last?.value, 0)
        XCTAssertEqual(vpn.link, "VPN")
        XCTAssertNil(vpn.networkName, "The name of the Wi-Fi does not belong to the VPN")
        let sample = try XCTUnwrap(coordinator.latestNetwork)
        let connection = NetworkConnectionReading(sample.value, interface: "utun3", unit: .bytesPerSecond, standard: .si)
        XCTAssertEqual(connection.signalNote, "This Mac is connected by VPN, not by Wi-Fi.")
        XCTAssertEqual(connection.route.last?.value, "utun3")
        XCTAssertEqual(connection.interfaces.first?.name, "VPN, utun3")
        let now = Self.now(sample, interface: "utun3")
        XCTAssertEqual(now.address, "10.8.0.2")
        // An interface that is gone: all of them, as before.
        preferences.networkInterfaceSelection = "en9"
        PictureCostTests.pause(0.1)
        XCTAssertEqual(feed.reading?.down.last?.value ?? 0, 12.4e6, accuracy: 1)
    }

    func testTheRouteInEachState() {
        func reading(_ sample: NetworkSample) -> NetworkReading { NetworkReading(sample: Sample(value: sample, timestamp: Date()), history: []) }
        XCTAssertEqual(reading(Self.network(.offline)).route, .notConnected)
        XCTAssertEqual(reading(Self.network(.wifiOff)).route, .wifiOff)
        XCTAssertEqual(reading(Self.network(.checking)).route, .checking)
        XCTAssertEqual(reading(Self.network(.noAnswer)).route, .noInternet)
        XCTAssertEqual(reading(Self.network(.ethernet)).link, "Ethernet")
        XCTAssertEqual(reading(Self.network(.vpn)).link, "VPN")
        XCTAssertEqual(reading(Self.network(.noDetails)).link, "Wi-Fi")
        XCTAssertEqual(reading(Self.network(.noDetails)).routerName, "Router")
    }

    func testNowSaysWhatItKnowsAndNoMore() {
        func now(_ state: NetworkState, fastest: Double? = nil) -> NetworkNowReading {
            Self.now(Sample(value: Self.network(state), timestamp: Date()), fastest: fastest)
        }
        let board = now(.board, fastest: 21e6)
        XCTAssertEqual(board.delay, "14 ms now")
        XCTAssertEqual(board.uses.map(\.words), ["14 ms delay", "nothing lost", "21 MB/s seen"])
        XCTAssertEqual(board.uses.map(\.mark), [.good, .good, .good])
        XCTAssertEqual(board.totals.value, "8.2 GB down, 1.1 GB up")
        XCTAssertEqual(now(.board).uses.last?.mark, .open, "Not seen yet says nothing against the connection")

        let checking = now(.checking)
        XCTAssertEqual(checking.delay, "Checking")
        XCTAssertEqual(checking.uses.map(\.mark), [.open, .open, .open])
        XCTAssertEqual(checking.uses.first?.words, "Not measured", "Never 0 ms")
        let offline = now(.offline)
        XCTAssertEqual(offline.delay, "Offline")
        XCTAssertNil(offline.address)
        XCTAssertEqual(offline.uses.map(\.mark), [.notGood, .notGood, .notGood])
        XCTAssertEqual(offline.uses.first?.words, "offline")
        XCTAssertEqual(now(.noAnswer).uses.map(\.words), ["no answer", "no answer", "no answer"], "The network itself is there")
        XCTAssertEqual(now(.vpn).totals.value, "8.2 GB down, 1.1 GB up", "The traffic of a VPN counts once")
        XCTAssertEqual(now(.wifiOff).sentence, "Wi-Fi is turned off, so there is nothing to measure.")
    }

    /// The log fills from the readings as they arrive.
    func testTheResponseTimeOfFiveMinutes() throws {
        let driver = Self.board(), sample = try XCTUnwrap(driver.coordinator.latestNetwork)
        let now = NetworkNowReading(
            sample, responses: driver.coordinator.responses, fastestDownload: driver.coordinator.fastestDownload.bytesPerSecond, since: nil,
            interface: nil, unit: .bytesPerSecond, standard: .si, clock: { _ in "14:31" })
        XCTAssertEqual(now.sentence, "Nothing lost in 5 minutes. One slow moment at 14:31, 96 ms.")
        XCTAssertGreaterThan(now.response.points.count, 55)
        XCTAssertEqual(now.uses.last?.words, "21 MB/s seen")
    }

    func testTotalsSaySinceWhen() throws {
        let driver = Self.board(), since = try XCTUnwrap(driver.coordinator.networkTotalsSince)
        let sample = try XCTUnwrap(driver.coordinator.latestNetwork)
        func name(_ since: Date) -> String { Self.now(sample, since: since).totals.name }
        if Calendar.current.isDate(since, inSameDayAs: sample.timestamp) { XCTAssertEqual(name(since), "Since " + HeatDay.clock(since)) }
        let earlier = since.addingTimeInterval(-3 * 86_400)
        XCTAssertTrue(name(earlier).hasSuffix(", " + HeatDay.clock(earlier)), name(earlier))
        XCTAssertGreaterThan(name(earlier).count, name(since).count, "Another day is named")
        driver.coordinator.handleReadings([.network(Sample(value: Self.network(), timestamp: Date().addingTimeInterval(5)))])
        XCTAssertEqual(driver.coordinator.networkTotalsSince, since)
    }

    func testConnectionListsEverything() {
        let connection = NetworkConnectionReading(Self.network(), interface: nil, unit: .bytesPerSecond, standard: .si)
        XCTAssertEqual(connection.signal.map(\.value), ["88%, excellent", "−56 dBm", "−98 dBm", "42 dB", "1,201 Mbps", "36, 5 GHz"])
        XCTAssertEqual(connection.route.map(\.value), ["192.168.1.1", "1.1.1.1", "en0"])
        XCTAssertEqual(connection.interfaces.map(\.name), ["Wi-Fi, en0", "VPN, utun3", "AirDrop, awdl0", "Ethernet, en5"])
        XCTAssertEqual(connection.interfaces.first?.value, "↓ 12.4  ↑ 1.8 MB/s")
        XCTAssertEqual(NetworkConnectionReading.rates(300e6, 9_000, unit: .bytesPerSecond, standard: .si), "↓ 300  ↑ <0.1 MB/s", "Little is not nothing")
        XCTAssertEqual(connection.interfaces.dropFirst().map(\.value), ["Idle", "Idle", "Not connected"])
        let ethernet = NetworkConnectionReading(Self.network(.ethernet), interface: nil, unit: .bytesPerSecond, standard: .si)
        XCTAssertEqual(ethernet.signalNote, "This Mac is connected by Ethernet, not by Wi-Fi.")
        XCTAssertTrue(ethernet.signal.isEmpty)
        let noDetails = NetworkConnectionReading(Self.network(.noDetails), interface: nil, unit: .bytesPerSecond, standard: .si)
        XCTAssertEqual(noDetails.signalNote, "macOS does not report the Wi-Fi signal right now.")
        let offline = NetworkConnectionReading(Self.network(.offline), interface: nil, unit: .bytesPerSecond, standard: .si)
        XCTAssertEqual(offline.route.map(\.value), ["Not reported", "Not reported", "None"])
        XCTAssertNil(offline.route.first?.copies)
    }

    /// Every state on both tabs, without a number that nobody measured.
    func testEveryNetworkStateIsSpoken() async throws {
        for state in NetworkState.allCases {
            for tab in [PopoverTab.overview, .detail] {
                let spoken = try await CutawayPanelTests.spoken(
                    CutawayShellTests.panel(Self.networkPanel, Self.board(network: state), tab: tab), Self.networkPanel)
                XCTAssertGreaterThan(spoken.count, 12, "\(state) \(tab)")
                XCTAssertFalse(spoken.contains { $0.contains("nan") || $0.contains("nil") }, "\(state): \(spoken)")
                if state == .checking || state == .offline { XCTAssertFalse(spoken.contains { $0.contains(" 0 ms") || $0.hasPrefix("0 ms") }, "\(spoken)") }
            }
        }
    }

    // MARK: - Disk

    func testEveryPartOfTheDiskShowsTheSameReading() throws {
        let driver = Self.board(), coordinator = driver.coordinator, preferences = driver.preferences
        let picture = DriveFeed(coordinator: coordinator, preferences: preferences), now = DiskNowFeed(coordinator: coordinator, preferences: preferences)
        let table = AppTableFeed(reading: .disk, coordinator: coordinator)
        let reading = try XCTUnwrap(picture.reading), disk = try XCTUnwrap(coordinator.latestDisk).value
        let cards = DriveCard.cards(disk, fullPercent: 90)
        XCTAssertEqual(reading.startup.map { DriveReading.size($0.free) }, "334 GB")
        XCTAssertEqual(cards.map(\.sentence), ["62% used. 334 GB free of 994 GB.", "91% used. 180 GB free of 2 TB."])
        XCTAssertEqual(cards.map(\.isNearlyFull), [reading.startup?.isNearlyFull, reading.externals.first?.isNearlyFull])
        XCTAssertEqual(now.purgeable, "48 GB")
        XCTAssertEqual(reading.read.map { reading.rate($0.bytesPerSec).number }, "84")
        XCTAssertEqual(DriveHealthReading(disk, unit: .celsius).activity.map(\.value), ["1,240 a second", "310 a second"])

        let users = try XCTUnwrap(now.users).rows
        XCTAssertEqual(users.prefix(3).map(\.name), ["Xcode", "Spotlight", "Photos"])
        XCTAssertEqual(users.prefix(3).map { DiskUsers.text($0.read, .si) }, ["52", "16", "8"])
        XCTAssertEqual(users.last?.name, "macOS")
        XCTAssertEqual(users.last.map { [DiskUsers.text($0.read, .si), DiskUsers.text($0.write, .si)] }, ["8", "9.9"], "What is left of macOS, together")
        for row in users where !row.isMacOS {
            let app = try XCTUnwrap(table.order.rows(matching: "").first { $0.app.id == row.id }?.app)
            XCTAssertEqual(row.read + row.write, app.diskBytesPerSec, accuracy: 1, row.name)
        }
    }

    func testDrivesOfEveryKind() {
        func reading(_ volumes: [VolumeCapacity], fullPercent: Double = 90) -> DriveReading {
            DriveReading(sample: Sample(value: DiskSample(volumes: volumes), timestamp: Date()), history: [], fullPercent: fullPercent)
        }
        let startup = VolumeCapacity.sample("Macintosh HD", total: 994, free: 334, isStartup: true)
        let hidden = VolumeCapacity(name: "Preboot", mountPoint: "/System/Volumes/Preboot", total: 994_000_000_000, used: 600_000_000_000, free: 394_000_000_000, isHidden: true)
        XCTAssertTrue(reading([startup, hidden]).externals.isEmpty, "The system's own volumes are parts of the startup drive")
        XCTAssertEqual(DriveCard.cards(DiskSample(volumes: [startup, hidden]), fullPercent: 90).count, 1)
        XCTAssertFalse(VolumeCapacity(name: "", mountPoint: "/", total: 1, used: 0, free: 1, isHidden: true).isHidden)

        let six = reading([startup] + DriveReading.six), layout = DriveLayout(.full(DriveArt.destination), externalCount: 6)
        XCTAssertEqual(six.externals.count, 6)
        XCTAssertEqual(layout.externals.count + layout.drives.hiddenCount, 6)
        XCTAssertEqual(DriveCard.cards(DiskSample(volumes: [startup] + DriveReading.six), fullPercent: 90).count, 7, "Volumes lists all")
        // The limit is that of the alert.
        XCTAssertEqual(reading([startup], fullPercent: 60).startup?.isNearlyFull, true)
        XCTAssertNil(reading([startup]).startup?.purgeable)
        XCTAssertFalse(DriveCard(startup, fullPercent: 90).canEject)
        XCTAssertFalse(DriveCard(hidden, fullPercent: 90).canEject)
        XCTAssertTrue(DriveCard(DriveReading.six[0], fullPercent: 90).canEject)
    }

    func testHealthThatIsNotReported() {
        let reading = DriveHealthReading(DiskSample(volumes: []), unit: .celsius)
        XCTAssertTrue(reading.health.isEmpty)
        XCTAssertEqual(reading.activity.map(\.value), ["Not reported", "Not reported"], "Never 0")
        let known = DriveHealthReading(Self.disk(), unit: .celsius)
        XCTAssertEqual(known.health.map(\.value), ["Good", "3% used", "41.2 TB", "412 days", "41°"])
        XCTAssertEqual(DriveHealthReading(Self.disk(), unit: .fahrenheit).health.last?.value, "106°")
    }

    /// Nothing is ejected here: the test stands in for macOS.
    func testEjecting() async throws {
        struct InUse: Error {}
        let stick = DriveCard(.sample("Stick", total: 64, free: 32), fullPercent: 90), archive = DriveCard(.sample("Archive", total: 64, free: 32), fullPercent: 90)
        let startup = DriveCard(.sample("Macintosh HD", total: 994, free: 334, isStartup: true), fullPercent: 90)
        let ejector = DriveEjector { url in
            XCTAssertFalse(Thread.isMainThread)
            XCTAssertNotEqual(url.path, "/")
            if url.lastPathComponent == "Archive" { throw InUse() }
        }
        ejector.eject(startup)
        XCTAssertTrue(ejector.results.isEmpty)
        ejector.eject(stick)
        ejector.eject(archive)
        XCTAssertEqual(ejector.results[stick.id], .busy("Stick"))
        for _ in 0..<50 where ejector.results.values.contains(where: { if case .busy = $0 { true } else { false } }) { try await Task.sleep(nanoseconds: 20_000_000) }
        XCTAssertEqual(ejector.results[stick.id], .done("Stick is safe to unplug."))
        XCTAssertEqual(ejector.results[archive.id], .failed("Could not eject Archive. It may be in use."))
        XCTAssertEqual(ejector.farewells(without: [startup, archive]), ["Stick is safe to unplug."])
        XCTAssertEqual(ejector.farewells(without: [startup, stick, archive]), [])
        ejector.forget([stick.id])
        XCTAssertNil(ejector.results[stick.id], "Plugged in again")
    }

    func testTheFullDriveOpensInFinder() throws {
        let driver = Self.board()
        driver.preferences.alertRules = driver.preferences.alertRules.map { rule in
            var rule = rule
            if rule.kind == .disk { rule.target = "/Volumes/Samsung T7" }
            return rule
        }
        driver.coordinator.activateAlert(.disk, since: Date(), isNewAlert: true, condition: "Disk more than 90% full", detail: "")
        let state = PanelFeed(destination: Self.diskPanel, coordinator: driver.coordinator, preferences: driver.preferences).state
        guard case .alert(let alert)? = state.strip else { return XCTFail("No strip") }
        XCTAssertEqual(alert.text, "Samsung T7 is 91% full")
        XCTAssertEqual(alert.action, .open(.showInFinder("/Volumes/Samsung T7")))
        guard case .open(let quick)? = alert.action else { return XCTFail("No button") }
        XCTAssertEqual(quick.title, "Show in Finder")
    }

    func testEveryDiskStateIsSpoken() async throws {
        let startup = VolumeCapacity.sample("Macintosh HD", total: 994, free: 334, isStartup: true)
        let full = VolumeCapacity.sample("Macintosh HD", total: 994, free: 12, purgeable: 4, isStartup: true)
        for (name, sample) in [
            ("one", Self.disk([startup])), ("six", Self.disk([startup] + DriveReading.six)), ("full", Self.disk([full])),
            ("no health", Self.disk(hasHealth: false)), ("nothing", DiskSample()),
        ] {
            for tab in [PopoverTab.overview, .detail, .health] {
                let spoken = try await CutawayPanelTests.spoken(CutawayShellTests.panel(Self.diskPanel, Self.board(disk: sample), tab: tab), Self.diskPanel)
                XCTAssertGreaterThan(spoken.count, 10, "\(name) \(tab)")
                XCTAssertFalse(spoken.contains { $0.contains("nan") || $0.contains("nil") }, "\(name): \(spoken)")
            }
        }
    }

    // MARK: - Against the tools of macOS

    /// The readings behind the panels, `netstat`, `iostat`, `df` and `ping` over the same time. `ISTATS_TOP=1`, on the real Mac.
    /// Prints numbers without names and addresses. The disk is kept busy with a file that is removed again.
    func testReadingsAgreeWithTheTools() async throws {
        guard ProcessInfo.processInfo.environment["ISTATS_TOP"] != nil else { throw XCTSkip("Set ISTATS_TOP=1") }
        func run(_ path: String, _ arguments: [String]) throws -> (Process, Pipe) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            process.standardOutput = pipe
            try process.run()
            return (process, pipe)
        }
        func text(_ started: (Process, Pipe)) -> String {
            let text = String(decoding: started.1.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            started.0.waitUntilExit()
            return text
        }
        /// Bytes in and out of the interfaces that iStats counts, once each.
        func counters(_ names: Set<String>) throws -> (Double, Double) {
            var seen = Set<String>(), total = (0.0, 0.0)
            for line in try text(run("/usr/sbin/netstat", ["-ibn"])).split(separator: "\n") where line.contains("<Link#") {
                let words = line.split(separator: " "), name = String(words[0])
                guard names.contains(name), seen.insert(name).inserted, words.count >= 10, let down = Double(words[words.count - 5]), let up = Double(words[words.count - 2]) else { continue }
                total = (total.0 + down, total.1 + up)
            }
            return total
        }
        let monitor = NetworkConnectivityMonitor.shared
        monitor.setForegroundProbing(true)
        defer { monitor.setForegroundProbing(false) }
        let network = NetworkSampler(), disk = DiskSampler()
        disk.setReadsPurgeableSpace(true)
        let ping = try run("/sbin/ping", ["-c", "20", "1.1.1.1"]), iostat = try run("/usr/sbin/iostat", ["-d", "-w", "10", "-c", "2"])
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("istats-tools-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let writer = try run("/bin/sh", ["-c", "for i in 1 2 3 4 5 6 7 8 9 10 11 12; do dd if=/dev/urandom of='\(file.path)' bs=1m count=60 conv=fsync 2>/dev/null; sleep 0.6; done"])
        defer { writer.0.terminate() }

        let names = Set(try network.sample().interfaces.map(\.interfaceName))
        _ = try disk.sample()
        let before = try counters(names), start = Date()
        var delays: [Date: Double] = [:]
        func look() throws -> NetworkSample {
            let sample = try network.sample()
            if let probe = sample.probe, let delay = probe.latencyMs { delays[probe.timestamp] = delay }
            return sample
        }
        try await Task.sleep(nanoseconds: 10_000_000_000)
        let traffic = try network.sample(), after = try counters(names), seconds = Date().timeIntervalSince(start), drive = try disk.sample()
        for _ in 0..<10 {
            _ = try look()
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        let down = traffic.interfaces.reduce(0) { $0 + $1.bytesInPerSec }, up = traffic.interfaces.reduce(0) { $0 + $1.bytesOutPerSec }
        print(String(format: "TOOLS network down %.1f KB/s (netstat %.1f), up %.1f KB/s (netstat %.1f)", down / 1e3, (after.0 - before.0) / seconds / 1e3, up / 1e3, (after.1 - before.1) / seconds / 1e3))
        let last = try XCTUnwrap(text(iostat).split(separator: "\n").last).split(separator: " ").compactMap { Double($0) }
        let megabytes = stride(from: 2, to: last.count, by: 3).reduce(0) { $0 + last[$1] }
        let io = try XCTUnwrap(drive.io)
        print(String(format: "TOOLS disk %.1f MiB/s (iostat %.1f)", (io.bytesReadPerSec + io.bytesWrittenPerSec) / 1_048_576, megabytes))
        let startup = try XCTUnwrap(drive.volumes.first { $0.mountPoint == "/" })
        let space = try text(run("/bin/df", ["-k", "/"])).split(separator: "\n")[1].split(separator: " ")
        print(String(format: "TOOLS size %.1f GB (df %.1f), free %.1f GB (df %.1f)", Double(startup.total) / 1e9, Double(space[1])! * 1024 / 1e9, Double(startup.free) / 1e9, Double(space[3])! * 1024 / 1e9))
        let purgeable = try disk.sample().volumes.first { $0.mountPoint == "/" }?.purgeable
        let values = try URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        print("TOOLS purgeable \(purgeable.map(DriveReading.size) ?? "not reported") (macOS \(DriveReading.size(UInt64(max(0, values.volumeAvailableCapacityForImportantUsage! - Int64(values.volumeAvailableCapacity!))))))")
        let pinged = text(ping).split(separator: "\n").last { $0.contains("min/avg/max") }.flatMap { $0.split(separator: "/").dropFirst(4).first }.flatMap { Double($0) }
        let average = delays.isEmpty ? nil : delays.values.reduce(0, +) / Double(delays.count)
        print("TOOLS delay \(average.map { String(format: "%.1f", $0) } ?? "-") ms over \(delays.count) checks (ping \(pinged.map { "\($0)" } ?? "-") ms)")
        XCTAssertEqual(try XCTUnwrap(average), try XCTUnwrap(pinged), accuracy: 10)
        XCTAssertEqual(down, (after.0 - before.0) / seconds, accuracy: max(2_000, down * 0.1))
        XCTAssertEqual(up, (after.1 - before.1) / seconds, accuracy: max(2_000, up * 0.1))
        XCTAssertEqual((io.bytesReadPerSec + io.bytesWrittenPerSec) / 1_048_576, megabytes, accuracy: megabytes * 0.1)
        XCTAssertEqual(Double(startup.free), Double(space[3])! * 1024, accuracy: 1e9)
    }

    // MARK: - Pictures to look at

    /// Writes PNG files of both panels to the folder in `ISTATS_PANEL_DIR`.
    func testWritesTheNetworkAndDiskPanels() throws {
        guard let folder = ProcessInfo.processInfo.environment["ISTATS_PANEL_DIR"] else { throw XCTSkip("Set ISTATS_PANEL_DIR to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for isDark in [false, true] {
            func write(_ panel: PanelDestination, _ name: String, _ driver: InstrumentGalleryTelemetryDriver, _ tab: PopoverTab = .overview, height: CGFloat = 788) throws {
                try CutawayShellTests.write(
                    CutawayShellTests.panel(panel, driver, tab: tab), size: CGSize(width: 420, height: height), isDark: isDark,
                    to: URL(fileURLWithPath: folder).appendingPathComponent("\(panel == Self.diskPanel ? "A-Disk" : "A-Network")\(name)\(isDark ? "-Dark" : "").png"))
            }
            func alerting() -> InstrumentGalleryTelemetryDriver {
                let driver = Self.board()
                driver.coordinator.activateAlert(.disk, since: Date(), isNewAlert: true, condition: "", detail: "")
                return driver
            }
            for (name, tab) in [("", PopoverTab.overview), ("-Connection", .detail), ("-History", .history)] { try write(Self.networkPanel, name, Self.board(), tab) }
            for (name, tab) in [("", PopoverTab.overview), ("-Apps", .apps), ("-Volumes", .detail), ("-Health", .health), ("-History", .history)] {
                try write(Self.diskPanel, name, tab == .overview ? alerting() : Self.board(), tab)
            }
            for state in NetworkState.allCases where state != .board {
                try write(Self.networkPanel, "-\(state)", Self.board(network: state))
                try write(Self.networkPanel, "-Connection-\(state)", Self.board(network: state), .detail)
            }
            let startup = VolumeCapacity.sample("Macintosh HD", total: 994, free: 12, isStartup: true)
            try write(Self.diskPanel, "-six", Self.board(disk: Self.disk([startup] + DriveReading.six)))
            try write(Self.diskPanel, "-Volumes-six", Self.board(disk: Self.disk([startup] + DriveReading.six)), .detail)
            try write(Self.diskPanel, "-Health-none", Self.board(disk: Self.disk(hasHealth: false)), .health)
            for panel in [Self.networkPanel, Self.diskPanel] {
                try write(panel, "-560", Self.board(), height: 560)
                try write(panel, "-Second-560", Self.board(), .detail, height: 560)
                try write(panel, "-first", CutawayShellTests.ShellState.first.driver(for: panel))
                let paused = Self.board()
                paused.coordinator.setSamplingPaused(true)
                try write(panel, "-paused", paused)
            }
        }
    }

    // MARK: - Invented readings

    enum NetworkState: String, CaseIterable { case board, offline, wifiOff, ethernet, vpn, noDetails, checking, noAnswer }

    static func now(_ sample: Sample<NetworkSample>, interface: String? = nil, fastest: Double? = nil, since: Date? = nil) -> NetworkNowReading {
        NetworkNowReading(
            sample, responses: ResponseLog(), fastestDownload: fastest, since: since, interface: interface, unit: .bytesPerSecond, standard: .si)
    }

    /// The readings of `A-Network` and `part3.js`.
    /// - Parameter check: The answer of the latest check and its time.
    static func network(
        _ state: NetworkState = .board, down: Double = 12.4, up: Double = 1.8, check: (milliseconds: Double?, date: Date)? = nil, age: Double = 0
    ) -> NetworkSample {
        let isOffline = state == .offline || state == .wifiOff, delay = check?.milliseconds ?? 14
        let kind: NetworkConnectionType = state == .ethernet ? .ethernet : state == .vpn ? .vpn : .wifi
        let used = kind == .ethernet ? "en5" : kind == .vpn ? "utun3" : "en0"
        func interface(_ name: String, _ address: String?, isConnected: Bool = true) -> InterfaceThroughput {
            // The traffic of a VPN goes through Wi-Fi as well.
            let isUsed = (name == used || kind == .vpn && name == "en0") && !isOffline
            return InterfaceThroughput(
                interfaceName: name, bytesInPerSec: isUsed ? down * 1e6 : 0, bytesOutPerSec: isUsed ? up * 1e6 : 0,
                // The highest speed seen comes from the totals.
                totalBytesIn: name == used || kind == .vpn && name == "en0" ? 8_200_000_000 - UInt64(age * 21e6) : 0,
                totalBytesOut: name == used || kind == .vpn && name == "en0" ? 1_100_000_000 : 0,
                ipv4Address: isOffline ? nil : address, isConnected: isConnected && !(isOffline && name == "en0"))
        }
        let health: NetworkConnectionHealth = switch state {
        case .offline, .wifiOff:
            NetworkConnectionHealth(status: .disconnected, reason: "No network", isPathSatisfied: false, isInternetReachable: false, packetLossPercent: 100)
        case .checking: NetworkConnectionHealth(status: .connected, reason: "Checking connection…", isPathSatisfied: true, isProbing: true)
        case .noAnswer:
            NetworkConnectionHealth(status: .disconnected, reason: "No answer", isPathSatisfied: true, isInternetReachable: false, packetLossPercent: 100)
        default:
            NetworkConnectionHealth(status: .connected, reason: "", isPathSatisfied: true, isInternetReachable: true, latencyMs: delay, packetLossPercent: 0, jitterMs: 3)
        }
        let probe = check.flatMap { check in
            isOffline || state == .checking ? nil : NetworkProbeSnapshot(
                isReachable: state != .noAnswer, latencyMs: state == .noAnswer ? nil : check.milliseconds, packetLossPercent: health.packetLossPercent,
                timestamp: check.date)
        }
        return NetworkSample(
            interfaces: [interface("awdl0", nil), interface("en0", "192.168.1.24"), interface("en5", "192.168.1.30", isConnected: kind == .ethernet), interface("utun3", "10.8.0.2")],
            primaryInterface: isOffline ? nil : used, primaryType: isOffline ? nil : kind,
            localIPv4: isOffline ? nil : kind == .ethernet ? "192.168.1.30" : kind == .vpn ? "10.8.0.2" : "192.168.1.24",
            gatewayIPv4: isOffline ? nil : "192.168.1.1", primaryDNS: isOffline ? nil : "1.1.1.1",
            wifiDetails: isOffline || kind != .wifi || state == .noDetails ? nil
                : WiFiLinkTelemetry(ssid: "Home-5G", rssi: -56, noise: -98, txRate: 1201, channel: 36, band: "5 GHz"),
            connectionHealth: health, probe: probe, isWiFiOff: isOffline ? state == .wifiOff : nil)
    }

    static func disk(
        _ volumes: [VolumeCapacity] = [.sample("Macintosh HD", total: 994, free: 334, purgeable: 48, isStartup: true), .sample("Samsung T7", total: 2000, free: 180)],
        read: Double = 84, write: Double = 22, hasHealth: Bool = true
    ) -> DiskSample {
        var log = [UInt8](repeating: 0, count: 512)
        func put(_ value: UInt64, at offset: Int) { for index in 0..<8 { log[offset + index] = UInt8(truncatingIfNeeded: value >> (8 * UInt64(index))) } }
        log[1] = UInt8((41 + 273) & 255)
        log[2] = UInt8((41 + 273) >> 8)
        log[3] = 100
        log[5] = 3
        put(41_200_000_000_000 / 512_000, at: 48)
        put(412 * 24, at: 128)
        return DiskSample(
            volumes: volumes, io: DiskIO(bytesReadPerSec: read * 1e6, bytesWrittenPerSec: write * 1e6, readOpsPerSec: 1240, writeOpsPerSec: 310),
            health: hasHealth ? DiskHealth(smartLog: log) : nil)
    }

    /// Network and disk of one moment of the boards.
    static func readings(age: Double, at now: Date, state: NetworkState = .board, disk: DiskSample = disk()) -> [MetricReading] {
        let date = now.addingTimeInterval(-age)
        func value(_ series: [Double], over seconds: Double) -> Double {
            let place = min(Double(series.count - 1), max(0, (1 - age / seconds) * Double(series.count - 1))), index = min(series.count - 2, Int(place))
            return series[index] + (series[index + 1] - series[index]) * (place - Double(index))
        }
        // A check every five seconds, one of them slow (`lat` in `part3.js`).
        let check = (age / 5).rounded(.up) * 5, slow = check == 75
        var past = disk
        if age > 0, disk.io != nil {
            past = DiskSample(
                volumes: disk.volumes,
                io: DiskIO(bytesReadPerSec: value(BoardSeries.read, over: 60) * 1e6, bytesWrittenPerSec: value(BoardSeries.write, over: 60) * 1e6, readOpsPerSec: 1200, writeOpsPerSec: 300),
                health: disk.health)
        }
        return [
            .network(Sample(value: network(
                state, down: value(BoardSeries.down, over: 300), up: value(BoardSeries.up, over: 300),
                check: (slow ? 96 : 14 + (check == 0 ? 0 : 3 * sin(check)), now.addingTimeInterval(-check)), age: age), timestamp: date)),
            .disk(Sample(value: past, timestamp: date)),
        ]
    }

    static func board(
        network state: NetworkState = .board, disk: DiskSample = disk(), hasApps: Bool = true, seconds: Int = 310, seedAge: TimeInterval = 3_700
    ) -> InstrumentGalleryTelemetryDriver {
        let now = Date()
        let driver = InstrumentGalleryTelemetryDriver(referenceDate: now.addingTimeInterval(-seedAge), seedSampleCount: 3)
        driver.preferences.byteUnitStandard = .si
        let coordinator = driver.coordinator
        // A panel asks for readings, and those must not be of this Mac.
        coordinator.samplesProcessesOnDemand = false
        // One after the other as in use: each check is noted when its reading arrives.
        for age in stride(from: seconds, through: 0, by: -1) { coordinator.handleReadings(readings(age: Double(age), at: now, state: state, disk: disk)) }
        guard hasApps else { return driver }
        let icons = FileManager.default.temporaryDirectory.appendingPathComponent("istats-panel-icons")
        let apps = CutawayAppTests.boardApps(at: now).map { app in
            AppUsage(
                id: app.id, name: app.name, bundleID: app.bundleID, appPath: app.name == "WindowServer" ? nil : try? CutawayAppTests.inventedIcon(app.name, in: icons),
                mainPID: app.mainPID, startDate: app.startDate, owner: app.owner, parts: app.parts)
        }
        // Two more of macOS, which share a row.
        let system = (0..<2).map { index in
            AppUsage(
                id: "com.example.service\(index)", name: ["Backup", "Updates"][index], bundleID: nil, appPath: nil, mainPID: Int32(900 + index),
                startDate: now.addingTimeInterval(-86_400), owner: .system,
                parts: [.init(
                    pid: Int32(900 + index), name: "service", startDate: now.addingTimeInterval(-86_400), cpuPercent: 1, memoryBytes: 50_000_000,
                    diskReadBytesPerSec: 4e6, diskWriteBytesPerSec: 4.95e6, energyWatts: 0.01, gpuPercent: 0)])
        }
        coordinator.recordAppsForTesting([(now, apps + system)], seconds: 2)
        coordinator.updateProcessesForTesting(ProcessSample(apps: apps + system))
        return driver
    }

    static func driver(_ readings: CutawayPanelTests.Panel.Readings, for destination: PanelDestination) -> InstrumentGalleryTelemetryDriver {
        switch readings {
        case .full: return board()
        // No Wi-Fi details and a minute and a half of readings; no health, nothing about what macOS can clear, no activity, and no app was read.
        case .partial:
            return board(
                network: .noDetails,
                disk: DiskSample(volumes: [.sample("Macintosh HD", total: 994, free: 334, isStartup: true)]), hasApps: false, seconds: 90)
        case .none: return CutawayShellTests.ShellState.missing.driver(for: destination)
        }
    }
}
#endif
