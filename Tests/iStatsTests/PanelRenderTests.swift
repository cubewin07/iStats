import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Renders every panel and Settings section from fixture data. Set `ISTATS_SNAPSHOT_DIR`
/// to also write the images as PNG files for visual review.
@MainActor
final class PanelRenderTests: XCTestCase {

    private struct Variant {
        let name: String
        var appearance: NSAppearance.Name = .darkAqua
        var hasBattery = true
        var hasFans = true
        var hasData = true
        var isUnderPressure = false
    }

    private let gb: UInt64 = 1_073_741_824

    func testEveryPanelRenders() throws {
        let variants = [
            Variant(name: "dark"),
            Variant(name: "light", appearance: .aqua),
            Variant(name: "desktop-fanless", hasBattery: false, hasFans: false),
            Variant(name: "no-data", hasData: false),
        ]
        for variant in variants {
            let (preferences, coordinator) = makeContext(variant)
            let destinations = [PanelDestination.overview] + MetricCategory.allCases.map(PanelDestination.category)
            for destination in destinations {
                let view = PanelFactory.makePanelView(
                    destination: destination, initialTab: .overview, coordinator: coordinator, preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
                .background(Color(nsColor: .windowBackgroundColor))
                let size = try render(view, appearance: variant.appearance, name: "\(variant.name)-\(destination.renderName)")
                XCTAssertGreaterThan(size.height, 100)
            }
        }
    }

    /// One, two and many alerts, in the panels and in Settings.
    func testAlertsRender() throws {
        let now = Date()
        func raise(_ kinds: [AlertKind], on coordinator: MetricsCoordinator, _ preferences: PreferencesStore) {
            for (index, kind) in kinds.enumerated() {
                coordinator.activateAlert(
                    kind, since: now.addingTimeInterval(Double(index - 4) * 200), isNewAlert: true,
                    condition: preferences.alertRule(for: kind).conditionText(),
                    detail: "Measured value when it was raised (threshold: 90%)."
                )
            }
        }
        for (name, kinds, appearance) in [
            ("one", [AlertKind.disk], NSAppearance.Name.darkAqua),
            ("two", [.cpu, .batteryFull], .aqua),
            ("many", [.cpu, .memory, .temperature, .disk], .darkAqua),
        ] {
            let (preferences, coordinator) = makeContext(Variant(name: "alerts"))
            raise(kinds, on: coordinator, preferences)
            for destination in [PanelDestination.overview] + kinds.map({ .category($0.category) }) {
                let view = PanelFactory.makePanelView(
                    destination: destination, initialTab: .overview, coordinator: coordinator, preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
                .background(Color(nsColor: .windowBackgroundColor))
                _ = try render(view, appearance: appearance, name: "alerts-\(name)-\(destination.renderName)")
            }
        }

        let (preferences, coordinator) = makeContext(Variant(name: "alerts-settings"))
        preferences.notificationsEnabled = true
        preferences.updateAlertRule(.cpu) { $0.enabled = true; $0.cooldownSeconds = 900 }
        raise([.temperature, .cpu], on: coordinator, preferences)
        coordinator.endAlert(.temperature, at: now)
        let navigation = SettingsNavigationModel(store: preferences)
        navigation.select(.notifications)
        let view = SettingsView(store: preferences, coordinator: coordinator, navigation: navigation)
            .frame(width: 920, height: 1_300)
            .background(Color(nsColor: .windowBackgroundColor))
        _ = try render(view, appearance: .darkAqua, name: "alerts-settings")
    }

    /// The Battery panel in every charging state, dark and light.
    func testEveryBatteryStateRenders() throws {
        let states: [(name: String, sample: PowerSample, variant: PowerStateVariant)] = [
            ("hold", PowerSample(hasBattery: true, charge: 76, state: .acConnected, powerDrawWatts: 5.1, adapterWatts: 96), .onHold),
            ("charging", PowerSample(hasBattery: true, charge: 41, state: .charging, timeRemaining: 4_200, powerDrawWatts: 38, adapterWatts: 96, amperageMilliAmps: 2_600), .charging),
            ("low", PowerSample(hasBattery: true, charge: 14, state: .discharging, timeRemaining: 1_900, powerDrawWatts: 11), .lowBattery),
            ("charged", PowerSample(hasBattery: true, charge: 100, state: .charged, powerDrawWatts: 9, adapterWatts: 96), .charged),
        ]
        for state in states {
            XCTAssertEqual(state.sample.variant, state.variant)
            let (preferences, coordinator) = makeContext(Variant(name: "battery"))
            coordinator.handleReadings([.power(Sample(value: state.sample, timestamp: Date()))])
            for (suffix, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
                let view = PanelFactory.makePanelView(
                    destination: .category(.power), initialTab: .overview, coordinator: coordinator, preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
                .background(Color(nsColor: .windowBackgroundColor))
                _ = try render(view, appearance: appearance, name: "battery-\(state.name)-\(suffix)")
            }
        }
    }

    /// Details and History of every category, the help sheet and the welcome window.
    func testSecondaryPagesRender() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "pages"))
        for category in MetricCategory.allCases {
            for tab in [PopoverTab.detail, .history] {
                let view = PanelFactory.makePanelView(
                    destination: .category(category), initialTab: tab, coordinator: coordinator, preferences: preferences
                )
                .environmentObject(preferences)
                .environmentObject(coordinator)
                .background(Color(nsColor: .windowBackgroundColor))
                _ = try render(view, appearance: .darkAqua, name: "page-\(category.rawValue)-\(tab == .detail ? "details" : "history")")
            }
        }
        let help = GlossarySheetView(
            destination: .overview, enabledCategories: Set(MetricCategory.allCases), hasBattery: true, onDismiss: {}
        )
        .background(Color(nsColor: .windowBackgroundColor))
        _ = try render(help, appearance: .darkAqua, name: "help")

        let welcome = WelcomeFlowModel(store: preferences, coordinator: coordinator, hasBattery: true, hasFans: true)
        for step in WelcomeFlowModel.Step.allCases {
            welcome.step = step
            _ = try render(WelcomeView(model: welcome), appearance: .darkAqua, name: "welcome-\(step.rawValue)")
        }
    }

    /// Every widget style on light and dark menu bars, three times their real size.
    func testMenuBarWidgetsRender() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "widgets"))
        for (variant, appearance, color) in [
            ("dark", NSAppearance.Name.darkAqua, MenuBarAppearance.statusTint),
            ("light", .aqua, .statusTint), ("color", .darkAqua, .categoryColor),
        ] {
            preferences.menuBarAppearance = color
            let batteries: [(Double, PowerStateVariant)] = [
                (100, .charged), (64, .charging), (80, .onHold), (45, .powerDeficit), (52, .discharging), (8, .lowBattery),
            ]
            let view = VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 22) {
                    ForEach(batteries, id: \.0) { charge, state in
                        let image = MenuBarIconRenderer.drawBatteryInstrument(
                            charge: charge, state: nil, hasBattery: true, variant: state,
                            colorRole: color == .categoryColor ? .category : .label
                        )
                        Image(nsImage: image).scaleEffect(2.4).frame(width: 28 * 2.4, height: 44)
                    }
                }
                ForEach(MetricCategory.allCases, id: \.self) { category in
                    HStack(spacing: 22) {
                        Text(category.rawValue).frame(width: 60, alignment: .leading)
                        ForEach(WidgetCatalog.entries(for: category), id: \.style) { entry in
                            let result = MenuBarIconRenderer.render(
                                config: MenuBarItemConfig(category: category, style: entry.style),
                                coordinator: coordinator, preferences: preferences
                            )
                            VStack(spacing: 4) {
                                if let image = result.image {
                                    Image(nsImage: image).scaleEffect(2.4)
                                        .frame(width: image.size.width * 2.4, height: 50)
                                }
                                Text(entry.style.rawValue).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(20)
            .background(Color(nsColor: .windowBackgroundColor))
            _ = try render(view, appearance: appearance, name: "widgets-\(variant)")
        }
    }

    func testEverySettingsSectionRenders() throws {
        let (preferences, coordinator) = makeContext(Variant(name: "settings"))
        let navigation = SettingsNavigationModel(store: preferences)
        for section in [SettingsSection.general, .menuBar, .category(.cpu), .category(.network), .notifications, .about] {
            navigation.select(section)
            let view = SettingsView(store: preferences, coordinator: coordinator, navigation: navigation)
                .frame(width: 920, height: 700)
                .background(Color(nsColor: .windowBackgroundColor))
            _ = try render(view, appearance: .darkAqua, name: "settings-\(section.storageKey)")
        }
    }

    // MARK: - Benchmark

    /// CPU and GPU time of open panels on the real screen, in percent of one core. Slow and only meaningful on a
    /// Mac at rest, so it runs only with `ISTATS_PANEL_BENCH=<seconds per panel>`, best in a release build.
    /// `ISTATS_PANEL_BENCH_ONLY=cpu,fan` picks panels. `ISTATS_PANEL_BENCH_MOVING=1` moves something behind them, as a
    /// video or a scrolling page does: glass is then blended again for every frame.
    /// `ISTATS_PANEL_BENCH_CUTAWAY=1` measures the new interface, with apps read every two seconds as in use.
    func testOpenPanelCost() throws {
        guard let seconds = ProcessInfo.processInfo.environment["ISTATS_PANEL_BENCH"].flatMap(Double.init) else {
            throw XCTSkip("Set ISTATS_PANEL_BENCH to the seconds to measure each panel")
        }
        let battery = Variant(name: "bench")
        let cases: [(name: String, destination: PanelDestination?, tab: PopoverTab, isCharging: Bool)] = [
            ("closed", nil, .overview, false),
            ("glass-empty", nil, .overview, false),
            ("blur-empty", nil, .overview, false),
            ("solid-empty", nil, .overview, false),
            ("cpu-frozen", .category(.cpu), .overview, false),
            ("cpu", .category(.cpu), .overview, false),
            ("cpu-apps", .category(.cpu), .apps, false),
            ("cpu-details", .category(.cpu), .detail, false),
            ("cpu-history", .category(.cpu), .history, false),
            ("network", .category(.network), .overview, false),
            ("network-details", .category(.network), .detail, false),
            ("network-history", .category(.network), .history, false),
            ("fan", .category(.fan), .overview, false),
            ("fan-details", .category(.fan), .detail, false),
            ("fan-history", .category(.fan), .history, false),
            ("power-charging", .category(.power), .overview, true),
            ("power", .category(.power), .overview, false),
            ("power-charger", .category(.power), .charger, true),
            ("power-health", .category(.power), .health, false),
            ("power-history", .category(.power), .history, false),
            ("power-desktop", .category(.power), .overview, false),
            ("overview", .overview, .overview, false),
            ("memory", .category(.memory), .overview, false),
            ("memory-apps", .category(.memory), .apps, false),
            ("memory-details", .category(.memory), .detail, false),
            ("memory-history", .category(.memory), .history, false),
            ("gpu", .category(.gpu), .overview, false),
            ("gpu-apps", .category(.gpu), .apps, false),
            ("gpu-details", .category(.gpu), .detail, false),
            ("gpu-history", .category(.gpu), .history, false),
            ("disk", .category(.disk), .overview, false),
            ("disk-apps", .category(.disk), .apps, false),
            ("disk-volumes", .category(.disk), .detail, false),
            ("disk-health", .category(.disk), .health, false),
            ("disk-history", .category(.disk), .history, false),
            ("thermal", .category(.thermal), .overview, false),
            ("thermal-sensors", .category(.thermal), .detail, false),
            ("thermal-history", .category(.thermal), .history, false),
            ("thermal-33", .category(.thermal), .overview, false),
            ("thermal-sensors-33", .category(.thermal), .detail, false),
        ]
        print("BENCH low power mode: \(ProcessInfo.processInfo.isLowPowerModeEnabled), screen: \(NSScreen.main?.frame.size ?? .zero)")
        // A still background: over a playing video wallpaper the glass is blended again for every video frame.
        let isCutaway = ProcessInfo.processInfo.environment["ISTATS_PANEL_BENCH_CUTAWAY"] != nil
        let frame = isCutaway
            ? NSRect(x: 60, y: 60, width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight)
            : NSRect(x: 60, y: 120, width: Instrument.Size.panelWidth, height: 560)
        let backdrop = NSWindow(contentRect: frame.insetBy(dx: -60, dy: -60), styleMask: [.borderless], backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        backdrop.backgroundColor = .darkGray
        backdrop.level = .floating
        if ProcessInfo.processInfo.environment["ISTATS_PANEL_BENCH_MOVING"] != nil {
            let view = NSView(frame: NSRect(origin: .zero, size: backdrop.frame.size))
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
            backdrop.contentView = view
        }
        backdrop.orderFrontRegardless()
        defer { backdrop.close() }
        let only = ProcessInfo.processInfo.environment["ISTATS_PANEL_BENCH_ONLY"]?.split(separator: ",").map(String.init)
        for entry in cases where only?.contains(entry.name) ?? true {
            let (preferences, coordinator) = makeContext(battery)
            preferences.refreshInterval = 1
            var step = -200.0, beat = 0
            func feed() {
                // Every reading differs, as it does in use: a changed number or bar animates the panel.
                step += 7
                var latest = readings(battery, tick: step, date: Date())
                if entry.name.hasSuffix("-33") {
                    // As many sensors as a MacBook Pro has, and every one of them changes.
                    latest = latest.map { reading in
                        guard case .thermal(let sample) = reading else { return reading }
                        let more = (1...28).map { index in
                            SensorReading(name: index < 15 ? "CPU Core \(index)" : "Sensor \(index)", celsius: 48 + 6 * sin(step / 9 + Double(index)))
                        }
                        return .thermal(Sample(value: ThermalSample(sensors: sample.value.sensors + more, pressure: sample.value.pressure), timestamp: sample.timestamp))
                    }
                }
                if entry.isCharging {
                    latest.removeLast()
                    latest.append(.power(Sample(value: PowerSample(
                        hasBattery: true, charge: 41, state: .charging, timeRemaining: 4_200, powerDrawWatts: 38,
                        adapterWatts: 96, amperageMilliAmps: 2_600
                    ), timestamp: Date())))
                }
                #if DEBUG
                if isCutaway, entry.destination == .category(.power) || entry.destination == .overview {
                    // Every watt differs, on battery, on a charger and without a battery.
                    let watts = 14 + 3 * sin(step / 9), board: BatteryPanelTests.Board = entry.name == "power-desktop" ? .desktop : entry.isCharging ? .plugged : .battery
                    latest.removeAll { $0.category == .power }
                    latest.append(.power(Sample(value: BatteryPanelTests.sample(board, watts: watts), timestamp: Date())))
                }
                if isCutaway, [.category(.network), .category(.disk), .overview].contains(entry.destination) {
                    // The whole five minutes the first time, and every reading differs.
                    let now = Date(), wave = 1 + 0.3 * sin(step / 9), check = now.addingTimeInterval(-now.timeIntervalSince1970.truncatingRemainder(dividingBy: 5))
                    if beat == 0 { for age in (1...300).reversed() { coordinator.handleReadings(NetworkDiskPanelTests.readings(age: Double(age), at: now)) } }
                    latest.removeAll { $0.category == .network || $0.category == .disk }
                    latest += [
                        .network(Sample(value: NetworkDiskPanelTests.network(down: 12.4 * wave, up: 1.8 * wave, check: (14 * wave, check)), timestamp: now)),
                        .disk(Sample(value: NetworkDiskPanelTests.disk(read: 84 * wave, write: 22 * wave), timestamp: now)),
                    ]
                }
                #endif
                coordinator.handleReadings(latest)
                if isCutaway {
                    #if DEBUG
                    beat += 1
                    guard beat.isMultiple(of: 2) else { return }
                    let busy = 1 + 0.4 * sin(Double(beat) / 3), now = Date()
                    let apps = CutawayAppTests.boardApps(at: now).map { app in
                        AppUsage(
                            id: app.id, name: app.name, bundleID: app.bundleID,
                            // Only an app with a path can be quit, and only one with watts buys time.
                            appPath: entry.destination == .category(.power) ? app.appPath : nil, mainPID: app.mainPID, startDate: app.startDate, owner: app.owner,
                            parts: app.parts.map {
                                .init(
                                    pid: $0.pid, name: $0.name, startDate: $0.startDate, cpuPercent: $0.cpuPercent * busy,
                                    memoryBytes: UInt64(Double($0.memoryBytes) * (1 + (busy - 1) / 8)),
                                    diskReadBytesPerSec: $0.diskReadBytesPerSec * busy, diskWriteBytesPerSec: $0.diskWriteBytesPerSec * busy,
                                    energyWatts: $0.energyWatts * busy, gpuPercent: $0.gpuPercent * busy)
                            })
                    }
                    coordinator.recordAppsForTesting([(now, apps)], seconds: 2)
                    coordinator.updateProcessesForTesting(ProcessSample(apps: apps))
                    #endif
                } else {
                    coordinator.updateProcessesForTesting(processes(building: Int(step) % 2 == 0))
                }
            }
            feed()
            let panel = MetricPanel()
            panel.appearance = NSAppearance(named: .darkAqua)
            if let destination = entry.destination {
                panel.setSwiftUIContent(
                    PanelFactory.makePanelView(
                        destination: destination, initialTab: entry.tab, coordinator: coordinator, preferences: preferences,
                        cutaway: isCutaway || Cutaway.isEnabled)
                        .environment(\.isManagedByPanelController, true)
                        .environment(\.explicitMotionPolicy, entry.name.hasSuffix("frozen") ? .frozen : .full)
                )
            }
            if entry.name == "blur-empty" {
                let blur = NSVisualEffectView(frame: frame)
                blur.material = .popover
                blur.blendingMode = .behindWindow
                blur.state = .active
                panel.contentView = blur
            }
            if entry.name == "solid-empty" {
                // Opaque inside its rounded corners, as the Cutaway panels are (ADR 0019).
                let solid = NSView(frame: frame)
                solid.wantsLayer = true
                solid.layer?.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
                solid.layer?.cornerRadius = 18
                panel.contentView = solid
            }
            if entry.name != "closed" {
                panel.setFrame(frame, display: true)
                panel.orderFrontRegardless()
            }
            Self.runApp(for: 1.5) // opening animations

            let windowServer = Self.processID(named: "WindowServer")
            let before = Self.usage(windowServer: windowServer)
            let start = Date()
            while Date().timeIntervalSince(start) < seconds {
                feed()
                Self.runApp(for: 1)
            }
            let elapsed = Date().timeIntervalSince(start)
            let after = Self.usage(windowServer: windowServer)
            print(String(
                format: "BENCH %@ app cpu %.2f gpu %.2f | WindowServer cpu %.2f gpu %.2f",
                entry.name.padding(toLength: 16, withPad: " ", startingAt: 0),
                (after.cpu - before.cpu) / elapsed * 100, (after.gpu - before.gpu) / elapsed * 100,
                (after.serverCPU - before.serverCPU) / elapsed * 100, (after.serverGPU - before.serverGPU) / elapsed * 100
            ))
            #if DEBUG
            // A covered panel stops its work, and then the numbers above say nothing.
            let layers = DrawingGallery.views(NSView.self, in: panel.contentView).compactMap { ($0 as? any CountedLiveLayer)?.changeCount }
            print("BENCH \(entry.name) visible: \(panel.occlusionState.contains(.visible)), \(layers.count) live layers, drawn \(layers.max() ?? 0) times at most")
            #endif
            panel.orderOut(nil)
            panel.clearContent()
        }
    }

    /// Runs the application's own event loop. SwiftUI animations spin at full speed in a bare `RunLoop.run(until:)`,
    /// which would measure the test instead of the panel.
    private static func runApp(for seconds: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            NSApp.stop(nil)
            // `stop` takes effect after the next event.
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
        // "123:45.67"
        let server = run("/bin/ps", ["-o", "time=", "-p", String(windowServer)]).split(separator: ":")
            .reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        let gpu = GPUClientReader.gpuTimeByProcess()
        return (
            seconds(own.ru_utime) + seconds(own.ru_stime), Double(gpu[getpid()] ?? 0) / 1e9,
            server, Double(gpu[windowServer] ?? 0) / 1e9
        )
    }

    // MARK: - Rendering

    private func render<V: View>(_ view: V, appearance: NSAppearance.Name, name: String) throws -> CGSize {
        let hosting = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 700, height: 900),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        window.orderFrontRegardless()
        defer { window.close() }

        // Preferences and lazy grids settle after the first pass.
        for _ in 0..<2 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        if let directory = ProcessInfo.processInfo.environment["ISTATS_SNAPSHOT_DIR"] {
            // Always at Retina scale, whatever screen the tests run on.
            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(hosting.bounds.width * 2), pixelsHigh: Int(hosting.bounds.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            bitmap.size = hosting.bounds.size
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
        }
        return size
    }

    // MARK: - Fixtures

    private func makeContext(_ variant: Variant) -> (PreferencesStore, MetricsCoordinator) {
        let suite = "test.istats.render.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let preferences = PreferencesStore(userDefaults: defaults)
        let coordinator = MetricsCoordinator(
            scheduler: SampleScheduler(),
            store: MetricsStore(),
            preferencesStore: preferences
        )
        coordinator.samplesProcessesOnDemand = false
        guard variant.hasData else { return (preferences, coordinator) }

        // An hour of readings: a build 23 minutes ago, a GPU job 48 minutes ago, a download 40 minutes ago.
        let now = Date()
        for tick in Array(stride(from: -3_600.0, to: -60, by: 5)) + Array(stride(from: -60.0, through: 0, by: 1.5)) {
            coordinator.handleReadings(readings(variant, tick: tick, date: now.addingTimeInterval(tick)))
        }
        coordinator.updateProcessesForTesting(processes(building: false))
        return (preferences, coordinator)
    }

    private func bump(_ tick: Double, at minute: Double, width: Double) -> Double {
        exp(-pow((tick / 60 - minute) / width, 2))
    }

    private func readings(_ variant: Variant, tick: Double, date: Date) -> [MetricReading] {
        let noise = (sin(tick / 37) + sin(tick / 91) * 0.6 + 1.6) / 3.2
        let build = bump(tick, at: -23, width: 3)
        let wave = min(1, noise * 0.3 + bump(tick, at: -40, width: 3) + bump(tick, at: -48, width: 4) * 0.8)
        let usage = min(98, 9 + noise * 12 + build * 82)
        let cpu = CPUSample(
            totalUsage: usage,
            perCore: (0..<14).map { min(100, usage * (1.6 - Double($0) * 0.09)) },
            user: usage * 0.7, system: usage * 0.3, idle: 100 - usage,
            loadAverage: LoadAverage(oneMinute: 3.1, fiveMinute: 2.8, fifteenMinute: 2.4),
            frequencyHz: 2_900_000_000,
            efficiencyCoreCount: 4, performanceCoreCount: 10
        )
        let memory = MemorySample(
            total: 48 * gb, used: UInt64((29 + build * 9) * Double(gb)), free: 6 * gb, wired: 5 * gb, compressed: 4 * gb,
            cached: 11 * gb, swapUsed: 2 * gb, pressure: variant.isUnderPressure && tick > -300 ? .critical : .normal, appMemory: 20 * gb,
            swapTotal: 4 * gb, swapFree: 2 * gb,
            pageInBytesPerSec: 80_000, pageOutBytesPerSec: 0, swapInBytesPerSec: 1_200_000, swapOutBytesPerSec: 340_000
        )
        let gpu = GPUSample(
            utilization: 9 + wave * 30 + (tick > -40 && tick < -15 ? 45 * noise : 0), tempCelsius: 48, powerWatts: 3.4, coreCount: 20,
            deviceName: "Apple M4 Pro", allocatedMemory: 3 * gb, recommendedMaxMemory: 36 * gb,
            rendererUtilization: 12 + wave * 8, tilerUtilization: 7 + wave * 5, isUnifiedMemory: true,
            displayCount: 1, metalFeatureSet: "Metal 3"
        )
        let thermal = ThermalSample(
            sensors: [
                SensorReading(name: "CPU Performance Core 1", celsius: 46 + bump(tick, at: -2.2, width: 0.9) * 41 + noise * 4),
                SensorReading(name: "CPU Efficiency Core 1", celsius: 51),
                SensorReading(name: "GPU Cluster", celsius: 48),
                SensorReading(name: "SSD NAND", celsius: 39),
                SensorReading(name: "Battery", celsius: 31),
            ],
            pressure: .nominal
        )
        let fans = FanSample(fans: variant.hasFans ? [
            FanReading(name: "Left Fan", rpm: 2317, minRPM: 1500, maxRPM: 5800),
            FanReading(name: "Right Fan", rpm: 2502, minRPM: 1500, maxRPM: 6200),
        ] : [])
        let network = NetworkSample(
            interfaces: [InterfaceThroughput(
                interfaceName: "en0", bytesInPerSec: 20_000 + noise * 90_000 + bump(tick, at: -40, width: 2) * 40_000_000, bytesOutPerSec: 6_000 + noise * 40_000,
                totalBytesIn: 4 * gb, totalBytesOut: gb, ipv4Address: "192.168.1.23", type: .wifi
            )],
            primaryInterface: "en0", primaryType: .wifi, localIPv4: "192.168.1.23",
            gatewayIPv4: "192.168.1.1", primaryDNS: "192.168.1.1",
            wifiDetails: WiFiLinkTelemetry(ssid: "Home", rssi: -58, noise: -92, txRate: 866, channel: 44, band: "5 GHz"),
            connectionHealth: NetworkConnectionHealth(
                status: .connected, reason: "Connected", isPathSatisfied: true,
                isInternetReachable: true, latencyMs: 18
            )
        )
        let disk = DiskSample(
            volumes: [
                VolumeCapacity(name: "Macintosh HD", mountPoint: "/", total: 994 * gb, used: 612 * gb, free: 382 * gb),
                VolumeCapacity(name: "Backup Drive", mountPoint: "/Volumes/Backup", total: 1863 * gb, used: 1200 * gb, free: 663 * gb),
            ],
            io: DiskIO(bytesReadPerSec: (tick > -55 && tick < -30 ? 40_000_000 * noise : 0) + noise * 60_000 + build * 300_000_000, bytesWrittenPerSec: 30_000 + noise * 90_000 + build * 120_000_000, readOpsPerSec: 210, writeOpsPerSec: 80),
            health: DiskHealth(smartLog: smartLog)
        )
        let power = variant.hasBattery
            ? PowerSample(
                hasBattery: true, charge: 76 - tick / 60 * 0.3, state: .discharging, timeRemaining: 4.5 * 3600, cycleCount: 112,
                condition: "Normal", designCapacity: 6249, currentMaxCapacity: 5890, powerDrawWatts: 12.4,
                voltageVolts: 12.6, amperageMilliAmps: -980, designCycleCount: 1000, systemWatts: 11.8,
                accessories: [AccessoryBattery(name: "Magic Keyboard", percent: 82), AccessoryBattery(name: "Magic Mouse", percent: 14)]
            )
            : PowerSample(hasBattery: false, state: .acConnected, powerDrawWatts: 38, systemWatts: 38)

        return [
            .cpu(Sample(value: cpu, timestamp: date)),
            .memory(Sample(value: memory, timestamp: date)),
            .gpu(Sample(value: gpu, timestamp: date)),
            .thermal(Sample(value: thermal, timestamp: date)),
            .fan(Sample(value: fans, timestamp: date)),
            .network(Sample(value: network, timestamp: date)),
            .disk(Sample(value: disk, timestamp: date)),
            .power(Sample(value: power, timestamp: date)),
        ]
    }

    /// SMART log of a healthy drive: 3% used, 38 °C, 42 TB written, 190 days powered on.
    private var smartLog: [UInt8] {
        var log = [UInt8](repeating: 0, count: 512)
        func put(_ value: UInt64, at offset: Int, bytes: Int) {
            for i in 0..<bytes { log[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) }
        }
        put(311, at: 1, bytes: 2)
        log[3] = 100
        log[5] = 3
        put(82_000_000, at: 48, bytes: 8)
        put(4560, at: 128, bytes: 8)
        return log
    }

    private func processes(building: Bool) -> ProcessSample {
        func app(_ pid: Int32, _ name: String, _ path: String, cpu: Double, memory: UInt64, disk: Double = 0, watts: Double = 0, gpu: Double = 0) -> ProcessInfoItem {
            ProcessInfoItem(pid: pid, name: name, cpuPercent: cpu, memoryBytes: memory, diskBytesPerSec: disk, energyWatts: watts, gpuPercent: gpu, appPath: path)
        }
        let apps = [
            app(1, "Xcode", "/Applications/Xcode.app", cpu: building ? 980 : 12, memory: 8 * gb, disk: 2_400_000, watts: 1.9, gpu: 2),
            app(2, "Safari", "/Applications/Safari.app", cpu: 84, memory: 4 * gb, disk: 380_000, watts: 1.24, gpu: 9),
            app(3, "Music", "/System/Applications/Music.app", cpu: 24, memory: gb, disk: 24_000, watts: 0.31, gpu: 1),
            app(4, "Mail", "/System/Applications/Mail.app", cpu: 18, memory: gb / 2, watts: 0.12),
            app(5, "Notes", "/System/Applications/Notes.app", cpu: 3.2, memory: gb / 4, watts: 0.04),
        ]
        func top(_ value: (ProcessInfoItem) -> Double) -> [ProcessInfoItem] { apps.sorted { value($0) > value($1) } }
        return ProcessSample(
            topCPU: top(\.cpuPercent), topMemory: apps,
            topDisk: top(\.diskBytesPerSec), topEnergy: top(\.energyWatts),
            sleepBlockers: [SleepBlocker(pid: 3, name: "Music", reason: "Playing audio", kind: .system)],
            topGPU: top(\.gpuPercent)
        )
    }
}

private extension PanelDestination {
    var renderName: String {
        switch self {
        case .overview: return "overview"
        case .category(let category): return category.rawValue
        }
    }
}
