import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// The kept layers of the Cutaway pictures, and what a picture costs on the real screen.
@MainActor
final class PictureCostTests: XCTestCase {

    private static let panelSize = CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight)

    /// Counts its drawings, also of a front layer, which the CPU picture does not need.
    private struct SampleArt: PictureArt {
        var id = "sample"
        var hasFront: Bool { true }
        func drawBack(_ painter: Painter) {
            painter.light(of: .category(.cpu))
            painter.card(CGRect(x: 20, y: 20, width: 160, height: 80), radius: 20, of: .category(.cpu))
        }
        func drawFront(_ painter: Painter) {
            painter.cell(CGRect(x: 30, y: 30, width: 40, height: 10), radius: 5, color: RGBColor(red: 1, green: 1, blue: 1, alpha: 0.5))
        }
    }

    @MainActor
    private final class Stage: ObservableObject {
        @Published var reading: ChipReading
        @Published var selected = 0
        @Published var isDark = true
        @Published var scale: CGFloat = 1
        init(_ reading: ChipReading) { self.reading = reading }
    }

    private struct StageView: View {
        @ObservedObject var stage: Stage
        let cache: PictureCache
        var body: some View {
            ChipPicture(reading: stage.reading, selected: $stage.selected, cache: cache)
                .environment(\.colorScheme, stage.isDark ? .dark : .light)
                .environment(\.displayScale, stage.scale)
        }
    }

    // MARK: - Layers

    func testAReadingRedrawsTheLiveLayerOnly() throws {
        let cache = PictureCache()
        let stage = Stage(Self.reading(tick: 0))
        let window = Self.window(StageView(stage: stage, cache: cache))
        defer { window.close() }
        try Self.wait { Self.keptImages(in: window).first?.changeCount == 1 }
        Self.pause(0.5)
        XCTAssertEqual(cache.drawCount, 1)

        let live = try XCTUnwrap(Self.liveLayer(in: window))
        let before = live.changeCount
        for tick in 1...5 {
            stage.reading = Self.reading(tick: tick)
            Self.pause(0.1)
        }
        XCTAssertEqual(live.changeCount - before, 5, "Every reading is drawn once")
        stage.objectWillChange.send()
        Self.pause(0.1)
        XCTAssertEqual(live.changeCount - before, 5, "The same reading again changes nothing")
        XCTAssertEqual(cache.drawCount, 1, "The fixed layers stay")
        XCTAssertEqual(Self.keptImages(in: window).map(\.changeCount), [1])
    }

    func testNothingIsDrawnWithoutANewReading() throws {
        let cache = PictureCache()
        let stage = Stage(Self.reading(tick: 0))
        let window = Self.window(StageView(stage: stage, cache: cache))
        defer { window.close() }
        try Self.wait { !Self.keptImages(in: window).isEmpty }
        Self.pause(0.5)
        let live = try XCTUnwrap(Self.liveLayer(in: window))
        let before = live.changeCount
        Self.pause(5)
        XCTAssertEqual(live.changeCount, before)
        XCTAssertEqual(cache.drawCount, 1)
    }

    /// Other categories announce readings all the time, and the coordinator repeats values that did not change.
    func testTheFeedIgnoresEverythingButNewProcessorReadings() throws {
        let coordinator = try Self.coordinator()
        let sample = Self.cpu(tick: 0)
        let date = Date()
        coordinator.handleReadings([.cpu(Sample(value: Self.cpu(tick: 1), timestamp: date.addingTimeInterval(-1))), .cpu(Sample(value: sample, timestamp: date))])
        let feed = ChipFeed(coordinator: coordinator)
        XCTAssertNotNil(feed.reading)
        var changes = 0
        let watch = feed.objectWillChange.sink { changes += 1 }
        defer { watch.cancel() }
        for _ in 0..<5 { coordinator.handleReadings([.fan(Sample(value: FanSample(fans: [])))]) }
        coordinator.updateProcessesForTesting(ProcessSample())
        XCTAssertEqual(changes, 0)
        coordinator.handleReadings([.cpu(Sample(value: Self.cpu(tick: 2), timestamp: date.addingTimeInterval(1)))])
        XCTAssertEqual(changes, 1)

        // Covered: it waits, and catches up with one change.
        feed.setSeen(false)
        for tick in 3...6 { coordinator.handleReadings([.cpu(Sample(value: Self.cpu(tick: tick), timestamp: date.addingTimeInterval(Double(tick))))]) }
        XCTAssertEqual(changes, 1)
        feed.setSeen(true)
        XCTAssertEqual(changes, 2)
        XCTAssertEqual(feed.reading?.cores.first?.percent, Self.cpu(tick: 6).perCore.first)
    }

    func testAnotherModeOrDisplayDrawsTheFixedLayersOnceMore() throws {
        let cache = PictureCache()
        let stage = Stage(Self.reading(tick: 0))
        let window = Self.window(StageView(stage: stage, cache: cache))
        defer { window.close() }
        try Self.wait { Self.keptImages(in: window).first?.changeCount == 1 }
        XCTAssertEqual(cache.drawCount, 1)

        stage.isDark = false
        try Self.wait { Self.keptImages(in: window).first?.changeCount == 2 }
        XCTAssertEqual(cache.drawCount, 2)

        stage.scale = 2
        try Self.wait { Self.keptImages(in: window).first?.changeCount == 3 }
        XCTAssertEqual(cache.drawCount, 3)
        XCTAssertEqual(Self.keptImages(in: window).first?.layer?.contentsScale, 2)

        // Back within the 30 seconds: still there.
        stage.scale = 1
        try Self.wait { Self.keptImages(in: window).first?.changeCount == 4 }
        XCTAssertEqual(cache.drawCount, 3)
    }

    func testTheFrontIsKeptToo() async {
        let cache = PictureCache()
        let key = PictureCache.Key(art: "sample", size: CGSize(width: 200, height: 120), isDark: true, scale: 2)
        cache.use(key)
        async let first = cache.pictures(of: SampleArt(), key)
        async let second = cache.pictures(of: SampleArt(), key)
        let pictures = await [first, second]
        XCTAssertEqual(cache.drawCount, 1, "Two views share one drawing")
        XCTAssertTrue(pictures[0].front === pictures[1].front)
        XCTAssertEqual(pictures[0].back?.width, 400)
        XCTAssertEqual(pictures[0].front?.height, 240)
    }

    func testPicturesGoSomeTimeAfterTheLastUse() async throws {
        let cache = PictureCache(keepSeconds: 0.2)
        let key = PictureCache.Key(art: "sample", size: CGSize(width: 20, height: 12), isDark: true, scale: 1)
        cache.use(key)
        _ = await cache.pictures(of: SampleArt(), key)
        cache.release(key)
        cache.use(key) // opened again in time
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertNotNil(cache.kept(key))
        cache.release(key)
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertNil(cache.kept(key))
        XCTAssertEqual(cache.keptCount, 0)
    }

    /// 0, 50 and 100%, without cores and with many, in both modes.
    func testThePictureDrawsWithAnyReading() throws {
        for (cores, small) in [(12, 4), (24, 8), (8, 0)] {
            for percent in [0.0, 50, 100] {
                let reading = Self.reading(tick: 0, cores: cores, efficiency: small, fixed: percent)
                XCTAssertEqual(reading.cores.count, cores)
                for index in 0..<cores {
                    let cell = try XCTUnwrap(reading.layout.cell(ofCore: index))
                    let area = try XCTUnwrap(CoreMinutes.area(reading.cores[index].minute, in: cell, showsLabels: reading.layout.showsLabels))
                    XCTAssertTrue(cell.rect.insetBy(dx: -0.01, dy: -0.01).contains(area.boundingRect), "\(cores) cores at \(percent)%")
                    if reading.layout.showsLabels {
                        XCTAssertGreaterThanOrEqual(area.boundingRect.minY, cell.y + 21.9, "A full core leaves its number clear")
                    }
                }
            }
        }
    }

    func testAMissingReadingSaysSo() throws {
        let coordinator = try Self.coordinator()
        coordinator.handleReadings([.cpu(Sample(
            value: CPUSample(totalUsage: 0, perCore: [], user: 0, system: 0, idle: 0), availability: .unavailable(reason: "No access")))])
        let feed = ChipFeed(coordinator: coordinator)
        XCTAssertNil(feed.reading)
        XCTAssertEqual(feed.problem, "No access")
    }

    func testOpeningFiftyTimesGivesTheMemoryBack() throws {
        let cache = PictureCache(keepSeconds: 0.2)
        func open() throws {
            try autoreleasepool {
                let window = Self.window(StageView(stage: Stage(Self.reading(tick: 0)), cache: cache))
                try Self.wait { !Self.keptImages(in: window).isEmpty }
                window.contentView = nil
                window.close()
            }
            Self.pause(0.02)
        }
        // The first rounds load fonts and caches that stay.
        for _ in 0..<10 { try open() }
        Self.settle()
        let before = Self.memory()
        for _ in 0..<50 { try open() }
        try Self.wait { cache.keptCount == 0 }
        Self.settle()
        let growth = Self.memory() - before
        print(String(format: "MEMORY after 50 openings: %+.2f MB", growth))
        XCTAssertLessThan(growth, 5)
    }

    // MARK: - Helpers

    static func window<V: View>(_ view: V, at origin: CGPoint = CGPoint(x: -10_000, y: -10_000)) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: origin, size: panelSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        return window
    }

    static func views<V: NSView>(_ type: V.Type, in window: NSWindow) -> [V] {
        func all(_ view: NSView) -> [V] { (view as? V).map { [$0] } ?? view.subviews.flatMap(all) }
        return window.contentView.map(all) ?? []
    }

    static func keptImages(in window: NSWindow) -> [KeptImageView] { views(KeptImageView.self, in: window) }
    static func liveLayer(in window: NSWindow) -> CoreMinutes.LayerView? { views(CoreMinutes.LayerView.self, in: window).first }

    static func pause(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Lets released windows go and gives free memory back, so that only what is kept counts.
    static func settle() {
        pause(1)
        malloc_zone_pressure_relief(nil, 0)
        pause(0.2)
    }

    static func wait(_ condition: () -> Bool) throws {
        let end = Date().addingTimeInterval(5)
        while !condition() {
            guard Date() < end else { XCTFail("Took longer than 5 seconds"); throw CancellationError() }
            pause(0.01)
        }
    }

    /// Megabytes as Activity Monitor counts them.
    static func memory() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    // MARK: - Readings

    static func preferences() throws -> PreferencesStore {
        let suite = "test.istats.picture.\(UUID().uuidString)"
        let preferences = PreferencesStore(userDefaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        UserDefaults.standard.removePersistentDomain(forName: suite)
        return preferences
    }

    static func coordinator() throws -> MetricsCoordinator {
        let preferences = try preferences()
        let coordinator = MetricsCoordinator(scheduler: SampleScheduler(), store: MetricsStore(), preferencesStore: preferences)
        coordinator.samplesProcessesOnDemand = false
        return coordinator
    }

    static func processes(tick: Int) -> ProcessSample {
        ProcessSample(topCPU: ["Xcode", "Safari", "Music", "Mail", "Notes"].enumerated().map { index, name in
            ProcessInfoItem(
                pid: Int32(index + 1), name: name, cpuPercent: 300 / Double(index + 1) + Double(tick % 7) * 5, memoryBytes: 1 << 30,
                diskBytesPerSec: 0, energyWatts: 1, gpuPercent: 0, appPath: nil)
        })
    }

    static func cpu(tick: Int, cores: Int = 12, efficiency: Int = 4, fixed: Double? = nil) -> CPUSample {
        let perCore = (0..<cores).map { core in
            fixed ?? min(100, max(0, 60 - Double(core) * 4 + 22 * sin(Double(tick) / 5 + Double(core))))
        }
        return CPUSample(
            totalUsage: perCore.reduce(0, +) / Double(cores), perCore: perCore, user: 20, system: 10, idle: 70,
            efficiencyCoreCount: efficiency, performanceCoreCount: cores - efficiency,
            performanceClockHz: 3_400_000_000, efficiencyClockHz: 2_100_000_000)
    }

    static func reading(tick: Int, cores: Int = 12, efficiency: Int = 4, fixed: Double? = nil) -> ChipReading {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let history = (0...60).map { age in
            Sample(value: cpu(tick: tick - 60 + age, cores: cores, efficiency: efficiency, fixed: fixed), timestamp: now.addingTimeInterval(Double(age - 60)))
        }
        return ChipReading(sample: history[60], history: history, busiest: ("Xcode", 900))
    }
}

// MARK: - Next to the board

extension PictureCostTests {
    /// Writes the picture with the board's own readings: `ISTATS_BOARD_SERIES` is a file with one series per core,
    /// `ISTATS_SNAPSHOT_DIR` the folder for the images.
    func testWritesThePictureForTheBoard() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let file = environment["ISTATS_BOARD_SERIES"], let folder = environment["ISTATS_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set ISTATS_BOARD_SERIES and ISTATS_SNAPSHOT_DIR")
        }
        let series = try JSONDecoder().decode([String: [[Double]]].self, from: Data(contentsOf: URL(fileURLWithPath: file)))
        let boards: [(name: String, small: Int, total: Double, sentence: String)] = [
            ("twelve", 6, 34, "Xcode is building. Efficiency cores carry most of it."),
            ("many", 8, 49, "Xcode is building. Eight performance cores do most of it."),
        ]
        for board in boards {
            let cores = try XCTUnwrap(series[board.name])
            func mean(_ range: Range<Int>) -> Double { cores[range].compactMap(\.last).reduce(0, +) / Double(range.count) }
            let reading = ChipReading(
                cores: cores.map { values in ChipReading.Core(percent: values.last ?? 0, minute: values.enumerated().map {
                    MinuteCurve.Point(x: Double($0.offset) / Double(values.count - 1), value: $0.element)
                }) },
                layout: CoreArrangement(coreCount: cores.count, efficiencyCores: board.small, performanceCores: cores.count - board.small),
                totalPercent: board.total, efficiencyPercent: mean(0..<board.small), performancePercent: mean(board.small..<cores.count),
                efficiencyClockHz: 2_100_000_000, performanceClockHz: 3_400_000_000, sentence: board.sentence
            )
            for isDark in [false, true] {
                for scale in [1, 2] as [CGFloat] {
                    let stage = Stage(reading)
                    stage.isDark = isDark
                    stage.scale = scale
                    let window = Self.window(StageView(stage: stage, cache: PictureCache()))
                    window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
                    try Self.wait { !Self.keptImages(in: window).isEmpty }
                    Self.pause(0.3)
                    let view = try XCTUnwrap(window.contentView)
                    let bitmap = try XCTUnwrap(NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale),
                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
                    )?.retagging(with: .sRGB))
                    bitmap.size = view.bounds.size
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let name = "\(board.name)-\(isDark ? "dark" : "light")@\(Int(scale))x.png"
                    try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
                    window.close()
                }
            }
        }
    }
}

// MARK: - Cost on the real screen

extension PictureCostTests {
    /// Processor, GPU and memory cost on the real screen, in percent of one core. It means something only on a Mac at
    /// rest, so it runs only with `ISTATS_PICTURE_BENCH=<seconds per case>`, best in a release build.
    /// `ISTATS_PICTURE_BENCH_ONLY=chip,glass` picks cases, `ISTATS_PICTURE_BENCH_MOVING=1` moves something behind.
    func testPictureCost() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let seconds = environment["ISTATS_PICTURE_BENCH"].flatMap(Double.init) else {
            throw XCTSkip("Set ISTATS_PICTURE_BENCH to the seconds to measure each case")
        }
        let only = environment["ISTATS_PICTURE_BENCH_ONLY"]?.split(separator: ",").map(String.init)
        let frame = NSRect(origin: CGPoint(x: 60, y: 120), size: Self.panelSize)
        let backdrop = Self.backdrop(around: frame, moves: environment["ISTATS_PICTURE_BENCH_MOVING"] != nil)
        defer { backdrop.close() }
        print("BENCH low power: \(ProcessInfo.processInfo.isLowPowerModeEnabled), scale: \(backdrop.backingScaleFactor), Hz: \(backdrop.screen?.maximumFramesPerSecond ?? 0)")

        for name in ["closed", "glass", "solid", "old-cpu", "chip", "chip-still", "chip-many",
                     "fans-turning", "fans-still", "dots-moving", "dots-still"] where only?.contains(name) ?? true {
            try autoreleasepool { try measure(name, seconds: seconds, frame: frame) }
        }
    }

    private func measure(_ name: String, seconds: Double, frame: NSRect) throws {
        let coordinator = try Self.coordinator()
        let start = Date()
        for age in stride(from: 60, through: 1, by: -1) {
            coordinator.handleReadings([.cpu(Sample(value: Self.cpu(tick: -age), timestamp: start.addingTimeInterval(Double(-age))))])
        }
        let memoryBefore = Self.memory()
        let cache = PictureCache()
        let stage = Stage(Self.reading(tick: 0, cores: name == "chip-many" ? 24 : 12, efficiency: name == "chip-many" ? 8 : 4))
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.appearance = NSAppearance(named: .darkAqua)
        func round(_ view: NSView) -> NSView {
            view.wantsLayer = true
            view.layer?.cornerRadius = Cutaway.Radius.panel
            view.layer?.masksToBounds = true
            return view
        }
        switch name {
        case "closed": break
        case "glass": panel.contentView = PanelBackgroundView(frame: frame)
        case "solid":
            let view = round(NSView(frame: frame))
            view.layer?.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
            panel.contentView = view
        case "old-cpu":
            let old = MetricPanel(contentRect: NSRect(x: frame.minX, y: frame.minY, width: Instrument.Size.panelWidth, height: 560))
            old.setSwiftUIContent(PanelFactory.makePanelView(destination: .category(.cpu), initialTab: .overview, coordinator: coordinator, preferences: try Self.preferences(), cutaway: false)
                .environment(\.isManagedByPanelController, true).environment(\.explicitMotionPolicy, .full))
            old.appearance = panel.appearance
            old.orderFrontRegardless()
            defer { old.orderOut(nil); old.clearContent() }
            try sample(name, seconds: seconds, memoryBefore: memoryBefore) { tick in
                coordinator.handleReadings([.cpu(Sample(value: Self.cpu(tick: tick), timestamp: Date()))])
                if tick % 2 == 0 { coordinator.updateProcessesForTesting(Self.processes(tick: tick)) }
            }
            return
        case "chip", "chip-many", "chip-still":
            panel.contentView = round(NSHostingView(rootView: StageView(stage: stage, cache: cache)))
        case "fans-turning", "fans-still": panel.contentView = round(MotionBench.fans(size: frame.size, turning: name == "fans-turning"))
        default: panel.contentView = round(MotionBench.dots(size: frame.size, moving: name == "dots-moving"))
        }
        if name != "closed" { panel.orderFrontRegardless() }
        defer { panel.orderOut(nil); panel.contentView = nil; panel.close() }
        let isMany = name == "chip-many"
        try sample(name, seconds: seconds, memoryBefore: memoryBefore) { tick in
            guard name.hasPrefix("chip"), name != "chip-still" else { return }
            stage.reading = Self.reading(tick: tick, cores: isMany ? 24 : 12, efficiency: isMany ? 8 : 4)
        }
    }

    private func sample(_ name: String, seconds: Double, memoryBefore: Double, feed: (Int) -> Void) throws {
        Self.runApp(for: 1.5) // opening
        let server = Self.processID(named: "WindowServer")
        let before = Self.usage(windowServer: server)
        let start = Date()
        var tick = 0
        while Date().timeIntervalSince(start) < seconds {
            tick += 1
            feed(tick)
            Self.runApp(for: 1)
        }
        let elapsed = Date().timeIntervalSince(start)
        let after = Self.usage(windowServer: server)
        func share(_ a: Double, _ b: Double) -> Double { (b - a) / elapsed * 100 }
        print(String(
            format: "BENCH %@ app cpu %.2f gpu %.2f | WindowServer cpu %.2f gpu %.2f | memory %+.1f MB",
            name.padding(toLength: 13, withPad: " ", startingAt: 0), share(before.cpu, after.cpu), share(before.gpu, after.gpu),
            share(before.serverCPU, after.serverCPU), share(before.serverGPU, after.serverGPU), Self.memory() - memoryBefore))
    }

    private static func backdrop(around frame: NSRect, moves: Bool) -> NSWindow {
        let window = NSWindow(contentRect: frame.insetBy(dx: -40, dy: -40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .darkGray
        window.level = .floating
        if moves {
            let view = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
            view.wantsLayer = true
            let stripe = CALayer()
            stripe.backgroundColor = NSColor.systemTeal.cgColor
            stripe.frame = CGRect(x: 0, y: 0, width: 120, height: view.bounds.height)
            let move = CABasicAnimation(keyPath: "position.x")
            move.fromValue = 0
            move.toValue = view.bounds.width
            move.duration = 2
            move.autoreverses = true
            move.repeatCount = .infinity
            stripe.add(move, forKey: "move")
            view.layer?.addSublayer(stripe)
            window.contentView = view
        }
        window.orderFrontRegardless()
        return window
    }

    /// The application's own event loop; a bare run loop would measure the test.
    private static func runApp(for seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            NSApp.stop(nil)
            if let event = NSEvent.otherEvent(
                with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                context: nil, subtype: 0, data1: 0, data2: 0
            ) { NSApp.postEvent(event, atStart: true) }
        }
        NSApplication.shared.run()
    }

    private static func run(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func processID(named name: String) -> pid_t {
        pid_t(run("/usr/bin/pgrep", ["-x", name]).prefix { $0.isNumber }) ?? 0
    }

    private static func usage(windowServer: pid_t) -> (cpu: Double, gpu: Double, serverCPU: Double, serverGPU: Double) {
        var own = rusage()
        getrusage(RUSAGE_SELF, &own)
        func seconds(_ time: timeval) -> Double { Double(time.tv_sec) + Double(time.tv_usec) / 1e6 }
        let server = run("/bin/ps", ["-o", "time=", "-p", String(windowServer)]).split(separator: ":")
            .reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        let gpu = GPUClientReader.gpuTimeByProcess()
        return (seconds(own.ru_utime) + seconds(own.ru_stime), Double(gpu[getpid()] ?? 0) / 1e9, server, Double(gpu[windowServer] ?? 0) / 1e9)
    }

    /// From the click to the complete picture, first with nothing kept, then with the layers still there.
    func testTimeFromClickToPicture() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PICTURE_BENCH"] != nil else {
            throw XCTSkip("Set ISTATS_PICTURE_BENCH")
        }
        let origin = CGPoint(x: 60, y: 120)
        var first: [Double] = [], again: [Double] = [], drawing: [Double] = [], twice: [Double] = []
        for _ in 0..<10 {
            let cache = PictureCache()
            for isFirst in [true, false] {
                let start = Date()
                let window = Self.window(StageView(stage: Stage(Self.reading(tick: 0)), cache: cache), at: origin)
                window.level = .statusBar
                while Self.keptImages(in: window).isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                CATransaction.flush()
                (isFirst ? { first.append($0) } : { again.append($0) })(Date().timeIntervalSince(start) * 1_000)
                window.contentView = nil
                window.close()
                Self.pause(0.1)
            }
            drawing.append(cache.lastDrawingSeconds * 1_000)
            let start = Date()
            let art = ChipArt(cores: CoreArrangement(coreCount: 12, efficiencyCores: 4, performanceCores: 8))
            XCTAssertNotNil(Painter.image(size: Self.panelSize, scale: 2, isDark: false, isOpaque: true, draw: art.drawBack))
            twice.append(Date().timeIntervalSince(start) * 1_000)
        }
        func text(_ values: [Double]) -> String { String(format: "median %.1f, slowest %.1f ms", values.sorted()[values.count / 2], values.max() ?? 0) }
        print("CLICK first \(text(first)) | again \(text(again)) | fixed layers \(text(drawing)) | at 2x, light \(text(twice))")
    }
}

/// A fan and the flow of power as in the drawings, to find out whether they may move (design.md §2).
@MainActor
private enum MotionBench {
    static func ground(_ size: CGSize, _ destination: PanelDestination) -> NSView {
        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.contents = Painter.image(size: size, scale: 2, isDark: true, isOpaque: true) { $0.light(of: destination) }
        return view
    }

    /// One fan of the Fans panel, radius 44: blades as one kept image that Core Animation turns.
    static func fans(size: CGSize, turning: Bool) -> NSView {
        let view = ground(size, .category(.fan))
        let side = 88.0, count = 15
        let blades = Painter.image(size: CGSize(width: side, height: side), scale: 2, isDark: true, isOpaque: false) { painter in
            let color = CutawayPalette.light(for: .category(.fan), dark: true).accent
            painter.context.translateBy(x: side / 2, y: side / 2)
            painter.context.setFillColor(color.withAlpha(0.6).cgColor)
            let rim = 36.5, hub = rim * 0.3
            for index in 0..<count {
                painter.context.saveGState()
                painter.context.rotate(by: Double(index) * 2 * .pi / Double(count))
                let steps = (0...14).map { Double($0) / 14 }
                func point(_ u: Double, _ turn: Double) -> CGPoint {
                    let radius = hub + (rim - 1.5 - hub) * u, angle = 1.05 * pow(u, 1.15) - .pi / 2 + turn
                    return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
                }
                painter.context.addLines(between: steps.map { point($0, 0) } + steps.reversed().map {
                    point($0, 2 * .pi / Double(count) * 0.8 * (1 - 0.25 * $0))
                })
                painter.context.fillPath()
                painter.context.restoreGState()
            }
        }
        let layer = CALayer()
        layer.contents = blades
        layer.contentsScale = 2
        layer.frame = CGRect(x: size.width / 2 - side / 2, y: size.height / 2 - side / 2, width: side, height: side)
        if turning {
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.fromValue = 0
            turn.toValue = -2 * Double.pi
            turn.duration = 2
            turn.repeatCount = .infinity
            turn.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
            layer.add(turn, forKey: "turn")
        }
        view.layer?.addSublayer(layer)
        return view
    }

    /// Dots between charger, Mac and battery: two dashed lines.
    static func dots(size: CGSize, moving: Bool) -> NSView {
        let view = ground(size, .category(.power))
        for y in [size.height * 0.7, size.height * 0.62] {
            let line = CAShapeLayer()
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 120, y: y))
            path.addLine(to: CGPoint(x: 300, y: y))
            line.path = path
            line.strokeColor = CutawayPalette.light(for: .category(.power), dark: true).accent.cgColor
            line.lineWidth = 3
            line.lineCap = .round
            line.lineDashPattern = [0.1, 8]
            line.contentsScale = 2
            if moving {
                let flow = CABasicAnimation(keyPath: "lineDashPhase")
                flow.fromValue = 0
                flow.toValue = -8.1
                flow.duration = 0.5
                flow.repeatCount = .infinity
                flow.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 24, preferred: 24)
                line.add(flow, forKey: "flow")
            }
            view.layer?.addSublayer(line)
        }
        return view
    }
}
