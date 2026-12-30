import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// The Battery, Network and Disk pictures. All names and addresses are invented.
@MainActor
final class CutawayRoutePartTests: XCTestCase {
    nonisolated static let clockZone = TimeZone(secondsFromGMT: 0) ?? .current
    /// 14:32, as on the boards.
    static let now = Date(timeIntervalSince1970: 1_798_588_800 + 14 * 3600 + 32 * 60)

    // MARK: - Readings of the boards

    static func hour(_ hour: Double) -> Date { now.addingTimeInterval((hour - 14 - 32.0 / 60) * 3600) }

    /// A reading every five minutes on the curve of a board.
    static func charges(_ points: [(Double, Double)]) -> [ChartPoint] {
        let segments = SmoothCurve.segments(points.map { .init(x: $0.0, y: $0.1) })
        return stride(from: points[0].0, to: points[points.count - 1].0, by: 1.0 / 12).compactMap { hour in
            LiveChartMath.yPosition(atX: hour, on: segments).map { ChartPoint(timestamp: Self.hour(hour).timeIntervalSince1970, value: $0) }
        }
    }

    static func battery(_ board: String) -> BatteryReading {
        let now = 14 + 32.0 / 60
        switch board {
        case "Charging":
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 56, state: .charging, currentMaxCapacity: 11_830, voltageVolts: 12,
                                    charger: ChargerReading(sizeWatts: 70, arrivingWatts: 66.2, macWatts: 14.2, batteryWatts: 52)),
                at: Self.now, charges: charges([(7, 100), (8.5, 92), (10, 80), (11.5, 61), (13, 41), (13.9, 33.5), (14.1, 33), (14.3, 43), (now, 56)]),
                verdict: .strongEnough, cpuWatts: 6.3, gpuWatts: 4.6)
        case "Plugged":
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 100, state: .charged,
                                    charger: ChargerReading(sizeWatts: 65, arrivingWatts: 9.6, macWatts: 9.6, batteryWatts: 0)),
                at: Self.now, charges: charges([(7, 88), (8.5, 79), (10, 70), (11, 64), (11.4, 63), (11.9, 78), (12.5, 91), (13.1, 98), (13.6, 100), (now, 100)]),
                verdict: .plenty(.full), cpuWatts: 3.4, gpuWatts: 1.9, fullSince: hour(13.6))
        case "Weak":
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 58, state: .acConnected, currentMaxCapacity: 7_545, voltageVolts: 12,
                                    charger: ChargerReading(sizeWatts: 30, arrivingWatts: 29.1, macWatts: 41.3, batteryWatts: -12.2)),
                at: Self.now, charges: charges([(7, 100), (8.5, 93), (10, 85), (11.5, 76), (12.6, 69), (13.3, 65), (13.6, 63), (14.1, 60), (now, 58)]),
                verdict: .tooWeak, cpuWatts: 26.1, gpuWatts: 8.4)
        default:
            return BatteryReading(
                sample: PowerSample(hasBattery: true, charge: 78, state: .discharging, powerDrawWatts: 14.2), at: Self.now,
                charges: charges([(7, 62), (8.2, 80), (9.2, 96), (9.8, 100), (10.6, 100), (11.4, 95), (12.2, 91), (13, 88), (13.6, 84), (14.2, 80), (now, 78)]),
                forecast: BatteryForecast(energyWattHours: 70.6, drawWatts: 14.2, chargePercent: 78, date: Self.now),
                cpuWatts: 6.3, gpuWatts: 4.6, unpluggedAt: hour(10.6))
        }
    }

    /// Traffic that comes close to the board's: see `BoardSeries`.
    static func network(_ route: NetworkReading.Route = .online(delayMs: 14), link: String = "Wi-Fi 88%", name: String? = "Home-5G", times: Double? = 1) -> NetworkReading {
        /// Without a factor, the highest speed all the time.
        func points(_ megabytes: [Double]) -> [ChartPoint] {
            megabytes.map { value in times.map { value * $0 } ?? 20 }.enumerated().map { ChartPoint(timestamp: now.timeIntervalSince1970 - Double(megabytes.count - 1 - $0.offset) * 300 / 74, value: $0.element * 1e6) }
        }
        return NetworkReading(now: now, down: points(BoardSeries.down), up: points(BoardSeries.up), longestGap: 10, route: route, link: link, networkName: name)
    }

    static func volume(_ name: String, total: Double, free: Double, purgeable: Double? = nil, isStartup: Bool = false) -> VolumeCapacity {
        func bytes(_ gigabytes: Double) -> UInt64 { UInt64(gigabytes * 1e9) }
        return VolumeCapacity(
            name: name, mountPoint: isStartup ? "/" : "/Volumes/\(name)", total: bytes(total), used: bytes(total - free), free: bytes(free),
            purgeable: purgeable.map(bytes))
    }

    static let health = DiskHealth(smartLog: [UInt8](repeating: 0, count: 512))

    /// The board's drives: the startup drive and as many external ones as named.
    static func disk(externals: [VolumeCapacity] = [volume("Samsung T7", total: 2000, free: 180)], purgeable: Double? = 48, free: Double = 334, speed: Double = 1) -> DriveReading {
        let count = BoardSeries.read.count
        let samples = (0..<count).map { index in
            Sample(value: DiskSample(
                volumes: [volume("Macintosh HD", total: 994, free: free, purgeable: purgeable, isStartup: true)] + externals,
                io: DiskIO(bytesReadPerSec: BoardSeries.read[index] * 1e6 * speed, bytesWrittenPerSec: BoardSeries.write[index] * 1e6 * speed, readOpsPerSec: 1240, writeOpsPerSec: 310),
                health: health), timestamp: now.addingTimeInterval(Double(index - count + 1) * 60 / 29))
        }
        return DriveReading(sample: samples[count - 1], history: samples)
    }

    // MARK: - Pictures

    /// The whole view as pixels, drawn away from every display.
    static func bitmap(_ picture: some View, isDark: Bool, scale: CGFloat = 2, height: CGFloat = Cutaway.Size.panelHeight) throws -> NSBitmapImageRep {
        let view = picture
            .environment(\.colorScheme, isDark ? .dark : .light).environment(\.displayScale, scale)
            .environment(\.locale, Locale(identifier: "es_ES")).environment(\.timeZone, clockZone)
        let window = PictureCostTests.window(view)
        defer { window.close() }
        window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        try PictureCostTests.wait { !PictureCostTests.keptImages(in: window).isEmpty }
        PictureCostTests.pause(0.15)
        let content = try XCTUnwrap(window.contentView)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(content.bounds.width * scale), pixelsHigh: Int(content.bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB))
        bitmap.size = content.bounds.size
        content.cacheDisplay(in: content.bounds, to: bitmap)
        return bitmap
    }

    /// Writes each picture for `ISTATS_PARTS_DIR`, to be laid beside its board. `ISTATS_PARTS_ONLY=A-Disk` picks some.
    func testWritesThePicturesForTheBoards() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["ISTATS_PARTS_DIR"] else { throw XCTSkip("Set ISTATS_PARTS_DIR") }
        for (name, view) in Self.boards where environment["ISTATS_PARTS_ONLY"].map({ name.hasPrefix($0) }) ?? true {
            for isDark in [false, true] {
                let png = try XCTUnwrap(try Self.bitmap(view(), isDark: isDark).representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + (isDark ? "-Dark" : "") + ".png"))
            }
        }
    }

    static let boards: [(String, () -> AnyView)] = ["", "Charging", "Plugged", "Weak"].map { state in
        (state.isEmpty ? "A-Battery" : "A-Battery-\(state)", { batteryPicture(battery(state)) })
    } + [
        ("A-Battery-Pointed", { batteryPicture(battery(""), pointingAt: hour(12.2)) }),
        ("A-Battery-Pointed-Ahead", { batteryPicture(battery(""), pointingAt: hour(17)) }),
        ("A-Battery-Unclear", { batteryPicture(battery(charge: 56, .unclear)) }),
        ("A-Battery-Hold", { batteryPicture(battery(charge: 80, .hold)) }),
        ("A-Battery-Helping", { batteryPicture(battery(charge: 50, .helping)) }),
        ("A-Battery-Empty", { batteryPicture(battery(charge: 0, .alone)) }),
        ("A-Battery-First", { batteryPicture(nil) }),
        ("A-Network", { networkPicture(network()) }),
        ("A-Network-Pointed", { networkPicture(network(), pointingAt: now.addingTimeInterval(-90)) }),
        ("A-Network-Checking", { networkPicture(network(.checking, link: "Ethernet", name: nil)) }),
        ("A-Network-Not-Connected", { networkPicture(network(.notConnected, name: nil)) }),
        ("A-Network-Quiet", { networkPicture(network(times: 0)) }),
        ("A-Disk-Empty", { drivePicture(disk(externals: [volume("Stick", total: 64, free: 64)], purgeable: 0, free: 994)) }),
        ("A-Disk-Full", { drivePicture(disk(externals: [volume("Stick", total: 64, free: 0)], purgeable: nil, free: 0)) }),
        ("A-Disk-First", { drivePicture(nil) }),
        ("A-Network-No-Answer", { networkPicture(network(.noInternet)) }),
        ("A-Network-Off", { networkPicture(network(.wifiOff, name: nil)) }),
        ("A-Network-First", { networkPicture(nil) }),
        ("A-Disk", { drivePicture(disk()) }),
        ("A-Disk-Alone", { drivePicture(disk(externals: [], purgeable: nil)) }),
        ("A-Disk-Two", { drivePicture(disk(externals: [volume("Samsung T7", total: 2000, free: 180), volume("Photo Archive", total: 4000, free: 2610)])) }),
        ("A-Disk-Six", { drivePicture(disk(externals: ["Samsung T7", "Photo Archive", "Backup", "Films", "Scratch", "Stick"].enumerated().map {
            volume($0.element, total: 2000, free: 180 + 300 * Double($0.offset)) })) }),
    ]

    static func drivePicture(_ reading: DriveReading?) -> AnyView { AnyView(DrivePicture(reading: reading, cache: PictureCache())) }

    static func batteryPicture(_ reading: BatteryReading?, pointingAt moment: Date? = nil) -> AnyView {
        var scrub = ScrubModel()
        if let reading, let moment {
            scrub.point(at: moment.timeIntervalSince1970, on: BatteryPicture.chart, points: reading.scrubPoints, longestGap: BatteryReading.longestGap)
        }
        return AnyView(BatteryPicture(reading: reading, scrub: .constant(scrub), cache: PictureCache()))
    }

    static func networkPicture(_ reading: NetworkReading?, pointingAt moment: Date? = nil) -> AnyView {
        var scrub = ScrubModel()
        if let reading, let moment {
            scrub.point(at: moment.timeIntervalSince1970, on: NetworkPicture.chart, points: reading.down, longestGap: reading.longestGap)
        }
        return AnyView(NetworkPicture(reading: reading, scrub: .constant(scrub), cache: PictureCache()))
    }

    // MARK: - Any reading

    enum Supply: CaseIterable { case alone, charging, helping, hold, unclear }

    static func battery(charge: Double?, _ supply: Supply) -> BatteryReading {
        let charger: ChargerReading? = switch supply {
        case .alone: nil
        case .charging: ChargerReading(sizeWatts: 70, arrivingWatts: 66.2, macWatts: 14.2, batteryWatts: 52)
        case .helping: ChargerReading(sizeWatts: 30, arrivingWatts: 29.1, macWatts: 41.3, batteryWatts: -12.2)
        case .hold: ChargerReading(sizeWatts: 65, arrivingWatts: 9.6, macWatts: 9.6, batteryWatts: 0)
        // More goes out than comes in.
        case .unclear: ChargerReading(sizeWatts: 65, arrivingWatts: 20, macWatts: 50, batteryWatts: 30)
        }
        let state: BatteryState = switch supply { case .alone: .discharging; case .charging: .charging; default: .acConnected }
        let before = charge.map { charge in (0..<60).map { ChartPoint(timestamp: now.timeIntervalSince1970 - Double(60 - $0) * 300, value: charge) } } ?? []
        return BatteryReading(
            sample: PowerSample(hasBattery: true, charge: charge, state: state, currentMaxCapacity: 6000,
                                powerDrawWatts: supply == .alone ? 14.2 : nil, voltageVolts: 12, charger: charger),
            at: now, charges: before,
            forecast: supply == .alone ? charge.flatMap { BatteryForecast(energyWattHours: 0.7 * $0, drawWatts: 14.2, chargePercent: $0, date: now) } : nil,
            cpuWatts: 6.3, gpuWatts: 4.6)
    }

    /// A picture as its parts: what is behind the words, and the words with their colours.
    struct Case {
        let name: String
        let view: AnyView
        let art: any PictureArt
        /// Draws the live layer with the painter of the whole picture.
        let live: (Painter) -> Void
        let destination: PanelDestination
        let words: [Word]
    }

    struct Word {
        enum Role { case text, second, large, own((Bool) -> iStatsCore.RGBColor) }
        let area: CGRect
        let role: Role
        var isOnPill = false
        init(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ role: Role, isOnPill: Bool = false) {
            area = CGRect(x: x, y: y, width: width, height: height)
            self.role = role
            self.isOnPill = isOnPill
        }
    }

    static func batteryCase(_ name: String, _ reading: BatteryReading?) -> Case {
        Case(name: "Battery, \(name)", view: batteryPicture(reading), art: BatteryArt(),
             live: { BatteryFlow.draw(BatteryFlow.Shown(reading), with: $0) }, destination: BatteryArt.destination, words: [
                Word(70, 134, 108, 17, .text), Word(70, 152, 108, 16, .second), Word(180, 136, 62, 16, .text),
                Word(298, 134, 106, 17, .text), Word(298, 152, 106, 16, .second), Word(104, 207, 208, 16, .text),
                Word(36, 303, 120, 40, .large), Word(276, 248, 104, 20, .text), Word(276, 268, 104, 16, .second),
                Word(276, 302, 104, 20, .text), Word(276, 322, 104, 16, .second), Word(21, 360, 60, 14, .second),
             ])
    }

    static func networkCase(_ name: String, _ reading: NetworkReading?) -> Case {
        Case(name: "Network, \(name)", view: networkPicture(reading), art: NetworkArt(),
             live: { Traffic.draw(Traffic.Shown(reading), with: $0) }, destination: NetworkArt.destination, words: [
                Word(22, 52, 100, 16, .own(CutawayPalette.downloadText)), Word(241, 52, 100, 16, .own(CutawayPalette.uploadText)),
                Word(20, 70, 96, 44, .large), Word(20, 136, 90, 14, .second), Word(20, 260, 200, 16, .second), Word(340, 260, 60, 16, .text),
                Word(10, 339, 76, 15, .text), Word(150, 339, 120, 15, .text), Word(334, 339, 76, 15, .text),
             ])
    }

    static func driveCase(_ name: String, _ reading: DriveReading?) -> Case {
        let drives = reading?.arrangement ?? DriveArrangement(externalCount: 0)
        let start = drives.startup.offsetBy(dx: DriveArt.origin.x, dy: DriveArt.origin.y)
        var words = [
            Word(start.minX + 16, start.minY + 17, 110, 18, .text), Word(start.minX + 16, start.maxY - 52, 70, 16, .text),
            Word(start.minX + 16, start.maxY - 36, 84, 21, .text), Word(start.maxX - 82, start.maxY - 36, 66, 21, .text),
            Word(22, 270, 122, 16, .second), Word(22, 286, 100, 26, .text), Word(219, 270, 108, 16, .second), Word(219, 286, 100, 26, .text),
        ]
        for drive in drives.externals.map({ $0.offsetBy(dx: DriveArt.origin.x, dy: DriveArt.origin.y) }) {
            words += drive.width < drive.height
                ? [Word(drive.minX + 18, drive.minY + 25, 92, 18, .text), Word(drive.minX + 18, drive.maxY - 36, 92, 21, .text)]
                : [Word(drive.minX + 10, drive.minY + 8, 74, drive.height - 16, .text), Word(drive.maxX - 64, drive.minY + 8, 54, drive.height - 16, .text)]
        }
        return Case(name: "Disk, \(name)", view: drivePicture(reading), art: DriveArt(drives: drives), live: {
            DriveSpace.draw(DriveSpace.Shown(reading), with: $0)
        }, destination: DriveArt.destination, words: words)
    }

    static func cases() -> [Case] {
        var all = [batteryCase("no reading", nil), batteryCase("no charge", battery(charge: nil, .alone))]
        for board in ["", "Charging", "Plugged", "Weak"] { all.append(batteryCase("board \(board)", battery(board))) }
        for charge in [0.0, 50, 100] {
            for supply in Supply.allCases { all.append(batteryCase("\(supply) at \(Int(charge))%", battery(charge: charge, supply))) }
        }
        all += [
            networkCase("no reading", nil), networkCase("board", network()), networkCase("quiet", network(times: 0)),
            networkCase("full", network(times: nil)), networkCase("half", network(times: 0.5)),
        ]
        for route in [NetworkReading.Route.checking, .noInternet, .notConnected, .wifiOff] { all.append(networkCase("\(route)", network(route))) }
        let other = volume("Photo Archive", total: 4000, free: 2610)
        all += [driveCase("no reading", nil), driveCase("no drives", DriveReading(startup: nil, externals: [], read: nil, write: nil, sentence: nil))]
        for free in [994.0, 497, 0] {
            let same = volume("Samsung T7", total: 2000, free: 2000 * free / 994)
            all += [
                driveCase("alone, \(Int(free)) GB free", disk(externals: [], purgeable: nil, free: free)),
                driveCase("one more, \(Int(free)) GB free", disk(externals: [same], purgeable: min(200, 994 - free), free: free)),
                driveCase("six more, \(Int(free)) GB free", disk(externals: [same, same, other, other, other, other], purgeable: min(200, 994 - free), free: free)),
            ]
        }
        return all
    }

    // MARK: - Tests

    /// Every state in both modes: it draws, and each word is readable on the pixels behind it, whatever they show.
    func testBatteryWordsAreReadableOnTheDrawnPixels() throws { try checkWords(of: BatteryArt.destination) }
    func testNetworkWordsAreReadableOnTheDrawnPixels() throws { try checkWords(of: NetworkArt.destination) }
    func testDiskWordsAreReadableOnTheDrawnPixels() throws { try checkWords(of: DriveArt.destination) }

    private func checkWords(of destination: PanelDestination) throws {
        for part in Self.cases() where part.destination == destination {
            for isDark in [false, true] {
                try autoreleasepool {
                    let size = Cutaway.Size.panelHeight
                    let image = try XCTUnwrap(Painter.image(size: CGSize(width: Cutaway.Size.panelWidth, height: size), scale: 1, isDark: isDark, isOpaque: true) {
                        part.art.drawBack($0)
                        part.live($0)
                    })
                    let behind = try Pixels(image)
                    let whole = try Pixels(try XCTUnwrap(try Self.bitmap(part.view, isDark: isDark, scale: 1).cgImage))
                    let skin = CutawayPalette.Skin(for: part.destination, dark: isDark)
                    // The large number and the lines beside it are on every picture but Network's.
                    var words = part.words
                    if part.destination != NetworkArt.destination { words += [Word(20, 58, 110, 50, .large), Word(224, 68, 180, 18, .text)] }
                    var found = 0
                    for word in words {
                        guard let box = whole.changed(from: behind, in: word.area) else { continue }
                        found += 1
                        let (color, limit): (iStatsCore.RGBColor, Double) = switch word.role {
                        case .text: (skin.text, 4.5)
                        case .second: (skin.secondTextOnLight, 4.5)
                        case .large: (skin.text, 3)
                        case .own(let own): (own(isDark), 4.5)
                        }
                        let ratio = behind.lowestContrast(of: color, in: box)
                        XCTAssertGreaterThanOrEqual(ratio, limit, "\(part.name), \(isDark ? "dark" : "light"), words at \(word.area)")
                    }
                    XCTAssertGreaterThanOrEqual(found, 5, "\(part.name): the words are drawn")
                }
            }
        }
    }

    /// The pills of the route have their own ground.
    func testThePillsAreReadable() {
        for isDark in [false, true] {
            let skin = CutawayPalette.Skin(for: NetworkArt.destination, dark: isDark)
            for x in stride(from: 83.0, through: 350, by: 3) {
                let light = CutawayPalette.lightColor(for: NetworkArt.destination, dark: isDark, wide: false, x: x / 420, y: 314 / Cutaway.Size.panelHeight)
                XCTAssertGreaterThanOrEqual(skin.text.contrastRatio(with: skin.card.composited(over: light)), 4.5)
            }
        }
    }

    func testANewReadingRedrawsTheLiveLayerOnly() throws {
        try check(battery(charge: 50, .charging), battery(charge: 51, .charging)) {
            BatteryPicture(reading: $0, scrub: .constant(ScrubModel()), cache: $1)
        }
        try check(Self.network(), Self.network(times: 0.5)) { NetworkPicture(reading: $0, scrub: .constant(ScrubModel()), cache: $1) }
        // Another speed alone leaves the drives as they are, and the lines of both speeds follow.
        try check(Self.disk(), Self.disk(free: 200)) { DrivePicture(reading: $0, cache: $1) }
        try check(Self.disk(), Self.disk(speed: 0.5), changes: [0, 1, 1]) { DrivePicture(reading: $0, cache: $1) }
    }

    private func battery(charge: Double, _ supply: Supply) -> BatteryReading { Self.battery(charge: charge, supply) }

    private func check<Reading: Equatable, Picture: View>(
        _ first: Reading, _ second: Reading, changes: [Int]? = nil, line: UInt = #line, @ViewBuilder picture: @escaping (Reading, PictureCache) -> Picture
    ) throws {
        let cache = PictureCache(), stage = Stage(first)
        let window = PictureCostTests.window(StageView(stage: stage) { picture($0, cache) })
        defer { window.close() }
        try PictureCostTests.wait { PictureCostTests.keptImages(in: window).first?.changeCount == 1 }
        PictureCostTests.pause(0.4)
        XCTAssertEqual(cache.drawCount, 1, line: line)
        // In the order of the view: from the largest to the speeds.
        let live = PictureCostTests.views(ReadingLayerView.self, in: window)
        XCTAssertFalse(live.isEmpty, line: line)
        let before = live.map(\.changeCount)
        stage.objectWillChange.send()
        stage.reading = first
        PictureCostTests.pause(0.15)
        XCTAssertEqual(live.map(\.changeCount), before, "The same reading draws nothing", line: line)
        stage.reading = second
        PictureCostTests.pause(0.15)
        let after = zip(live, before).map { $0.changeCount - $1 }
        if let changes { XCTAssertEqual(after, changes, line: line) } else { XCTAssertEqual(after.first, 1, "A reading is drawn once", line: line) }
        PictureCostTests.pause(1)
        XCTAssertEqual(zip(live, before).map { $0.changeCount - $1 }, after, "Nothing moves by itself", line: line)
        XCTAssertEqual(cache.drawCount, 1, "The fixed layers stay", line: line)
        XCTAssertEqual(PictureCostTests.keptImages(in: window).map(\.changeCount), [1], line: line)
    }

    @MainActor
    private final class Stage<Reading>: ObservableObject {
        @Published var reading: Reading
        init(_ reading: Reading) { self.reading = reading }
    }

    private struct StageView<Reading, Picture: View>: View {
        @ObservedObject var stage: Stage<Reading>
        @ViewBuilder let picture: (Reading) -> Picture
        var body: some View { picture(stage.reading).environment(\.colorScheme, .dark).environment(\.displayScale, 1) }
    }

    // MARK: Readings

    /// If the watts contradict each other, only what arrives is certain.
    func testWattsThatDoNotAddUp() {
        let reading = Self.battery(charge: 56, .unclear)
        XCTAssertEqual(reading.flow, .unclear)
        XCTAssertNil(reading.macWatts)
        XCTAssertNil(reading.shares)
        XCTAssertEqual(reading.headlineNumber, "20.0")
        XCTAssertNil(reading.chargerWatts)
        XCTAssertNil(reading.batteryText)
        XCTAssertEqual(reading.chargerDetails { _ in "" }, ["20 W arriving"])
    }

    func testTheRouteFollowsTheConnection() {
        func route(_ health: NetworkConnectionHealth?, isWiFiOff: Bool? = nil) -> NetworkReading.Route {
            NetworkReading(sample: Sample(value: NetworkSample(connectionHealth: health), timestamp: Self.now), history: [], isWiFiOff: isWiFiOff).route
        }
        XCTAssertEqual(route(NetworkConnectionHealth(status: .connected, reason: "", isPathSatisfied: true, latencyMs: 14)), .online(delayMs: 14))
        XCTAssertEqual(route(NetworkConnectionHealth(status: .disconnected, reason: "", isPathSatisfied: true)), .noInternet)
        XCTAssertEqual(route(NetworkConnectionHealth(status: .disconnected, reason: "", isPathSatisfied: false)), .notConnected)
        XCTAssertEqual(route(NetworkConnectionHealth(status: .disconnected, reason: "", isPathSatisfied: false), isWiFiOff: true), .wifiOff)
    }

    func testDrivesWithoutPurgeableSpaceOrBesideOthers() {
        let plain = Self.disk(externals: [], purgeable: nil)
        XCTAssertNil(plain.startup?.purgeable)
        XCTAssertEqual(DriveSpace.Shown(plain).startup?.purgeable, 0)
        XCTAssertEqual(plain.sentence?.second, "66% of 994 GB is used.")
        XCTAssertEqual(Self.disk().sentence?.second, "62% of 994 GB is used.", "Without what macOS can clear, as in the picture")
        XCTAssertEqual(Self.disk().externals.map(\.isNearlyFull), [true])
        XCTAssertEqual(DriveReading.size(1_820_000_000_000), "1.82 TB")
        XCTAssertEqual(DriveReading.size(2_000_000_000_000), "2 TB")
        XCTAssertEqual(DriveReading.operations(12_400), "12k")
    }

    // MARK: - Cost

    /// `ISTATS_PARTS_BENCH=1`: how long the fixed layers and one new reading take to draw.
    func testDrawingTimes() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PARTS_BENCH"] != nil else { throw XCTSkip("Set ISTATS_PARTS_BENCH") }
        let size = CGSize(width: Cutaway.Size.panelWidth, height: Cutaway.Size.panelHeight)
        func time(_ name: String, _ count: Int, _ draw: () -> CGImage?) {
            let times = (0..<count).map { _ in
                let start = DispatchTime.now().uptimeNanoseconds
                _ = draw()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
            print(String(format: "BENCH %@: median %.1f ms, slowest %.1f ms", name, times[count / 2], times[count - 1]))
        }
        let battery = BatteryFlow.Shown(Self.battery("Charging")), traffic = Traffic.Shown(Self.network())
        let disk = Self.disk(), space = DriveSpace.Shown(disk), line = SpeedLine.Shown(minute: disk.read?.minute, isWriting: false)
        for scale in [1.0, 2] {
            for (name, art) in [("battery", BatteryArt() as any PictureArt), ("network", NetworkArt()), ("disk", DriveArt(drives: disk.arrangement))] {
                time("\(name) fixed \(scale)x", 15) { Painter.image(size: size, scale: scale, isDark: true, isOpaque: true) { art.drawBack($0) } }
            }
            time("battery reading \(scale)x", 60) { ReadingLayer.image(battery, area: BatteryFlow.area, scale: scale, isDark: true, draw: BatteryFlow.draw) }
            time("network reading \(scale)x", 60) { ReadingLayer.image(traffic, area: Traffic.area, scale: scale, isDark: true, draw: Traffic.draw) }
            time("disk drives \(scale)x", 60) { ReadingLayer.image(space, area: DriveSpace.area, scale: scale, isDark: true, draw: DriveSpace.draw) }
            time("disk speed line \(scale)x", 60) {
                ReadingLayer.image(line, area: CGRect(x: -8, y: -8, width: 86, height: 50), scale: scale, isDark: true) { SpeedLine.draw($0, width: 70, with: $1) }
            }
        }
        time("battery curve", 60) { _ = BatteryFlow.Shown(Self.battery("Charging")); return nil }
        time("network curves", 60) { _ = Traffic.Shown(Self.network()); return nil }
    }
}

/// An image as plain bytes, counted from the upper left.
private struct Pixels {
    let width: Int, height: Int
    private var bytes: [UInt8]

    init(_ image: CGImage) throws {
        (width, height) = (image.width, image.height)
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let copy = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        bytes = Array(UnsafeBufferPointer(start: copy, count: width * height * 4))
    }

    func color(_ x: Int, _ y: Int) -> iStatsCore.RGBColor {
        let start = (y * width + x) * 4
        return iStatsCore.RGBColor(red: Double(bytes[start]) / 255, green: Double(bytes[start + 1]) / 255, blue: Double(bytes[start + 2]) / 255)
    }

    /// The box around everything in `area` that is clearly different in `other`: the words.
    func changed(from other: Pixels, in area: CGRect) -> CGRect? {
        var box: CGRect?
        for y in Int(area.minY)..<min(height, Int(area.maxY)) {
            for x in Int(area.minX)..<min(width, Int(area.maxX)) {
                let start = (y * width + x) * 4
                guard (0..<3).contains(where: { abs(Int(bytes[start + $0]) - Int(other.bytes[start + $0])) > 60 }) else { continue }
                let pixel = CGRect(x: x, y: y, width: 1, height: 1)
                box = box?.union(pixel) ?? pixel
            }
        }
        return box
    }

    /// Leaves out the worst 8 percent, as `CutawayPaletteTests` does: a glyph is not lost on a thin line.
    func lowestContrast(of color: iStatsCore.RGBColor, in box: CGRect) -> Double {
        var ratios: [Double] = []
        for y in Int(box.minY)..<Int(box.maxY) {
            for x in Int(box.minX)..<Int(box.maxX) { ratios.append(color.contrastRatio(with: self.color(x, y))) }
        }
        ratios.sort()
        return ratios[Int(Double(ratios.count) * 0.08)]
    }
}

/// The sample readings of the boards in MB/s, before smoothing, printed from `part3.js`.
enum BoardSeries {
    static let down: [Double] = [
        8.635, 10.01, 11.32, 11.91, 11.36, 9.976, 8.658, 8.412, 9.706, 12.15, 14.92, 17.29, 18.87, 19.62, 19.92, 20.19,
        20.46, 20.38, 19.65, 18.33, 16.75, 15.15, 13.67, 12.44, 11.44, 10.32, 8.828, 7.143, 5.602, 4.371, 3.389, 2.626,
        2.093, 1.882, 2.081, 2.813, 4.053, 5.537, 6.642, 6.81, 5.963, 4.782, 4.241, 5.397, 8.528, 12.68, 16.39, 18.92,
        20.38, 21, 20.92, 20.46, 19.92, 19.65, 19.75, 20.05, 20.22, 19.81, 18.48, 16.31, 14, 12.56, 12.36, 13.03,
        13.95, 14.75, 15.6, 16.42, 16.9, 16.83, 16.4, 15.71, 14.63, 13.57, 12.4,
    ]
    static let up: [Double] = [
        0.7945, 0.9468, 1.345, 2.023, 2.784, 3.36, 3.633, 3.692, 3.685, 3.745, 3.917, 4.101, 4.2, 4.193, 4.104, 3.969,
        3.811, 3.632, 3.405, 3.109, 2.787, 2.52, 2.371, 2.361, 2.448, 2.539, 2.537, 2.407, 2.237, 2.149, 2.206, 2.319,
        2.335, 2.187, 1.955, 1.807, 1.867, 2.193, 2.712, 3.188, 3.406, 3.333, 3.06, 2.741, 2.529, 2.559, 2.812, 3.13,
        3.336, 3.329, 3.119, 2.801, 2.466, 2.215, 2.091, 2.08, 2.077, 1.983, 1.775, 1.525, 1.326, 1.222, 1.198, 1.208,
        1.215, 1.199, 1.154, 1.077, 1.004, 1.022, 1.165, 1.372, 1.567, 1.691, 1.8,
    ]
    static let read: [Double] = [
        76.32, 82.96, 87.25, 87.19, 83.12, 77.37, 71.61, 66.9, 64.3, 65.01, 68.72, 75.54, 84.91, 92.98, 94.89, 89.41,
        81.06, 75.14, 73.48, 73.97, 73.53, 71.55, 69.62, 68.84, 69.31, 71.06, 74.44, 79.01, 82.72, 84,
    ]
    static let write: [Double] = [
        19.39, 19.73, 19.79, 19.45, 18.87, 18.15, 17.35, 16.56, 16.11, 16.35, 17.46, 18.69, 19.17, 18.58, 17.53, 16.72,
        16.17, 15.33, 14.16, 13.29, 13.27, 13.95, 14.56, 14.7, 14.94, 16.09, 18.1, 20.19, 21.57, 22,
    ]
}
