#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// What is special to the Battery, Network and Disk pictures. `CutawayPartTests` checks every part of the gallery.
/// All names are invented.
@MainActor
final class CutawayRoutePartTests: XCTestCase {
    // MARK: Readings

    /// If the watts contradict each other, only what arrives is certain.
    func testWattsThatDoNotAddUp() {
        let reading = BatteryReading.level(56, .unclear)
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
            NetworkReading(sample: Sample(value: NetworkSample(connectionHealth: health, isWiFiOff: isWiFiOff), timestamp: BoardMoment.now), history: []).route
        }
        XCTAssertEqual(route(NetworkConnectionHealth(status: .connected, reason: "", isPathSatisfied: true, latencyMs: 14)), .online(delayMs: 14))
        XCTAssertEqual(route(NetworkConnectionHealth(status: .disconnected, reason: "", isPathSatisfied: true)), .noInternet)
        XCTAssertEqual(route(NetworkConnectionHealth(status: .disconnected, reason: "", isPathSatisfied: false)), .notConnected)
        XCTAssertEqual(route(NetworkConnectionHealth(status: .disconnected, reason: "", isPathSatisfied: false), isWiFiOff: true), .wifiOff)
    }

    func testDrivesWithoutPurgeableSpaceOrBesideOthers() {
        let plain = DriveReading.board(externals: [], purgeable: nil)
        XCTAssertNil(plain.startup?.purgeable)
        XCTAssertEqual(DriveSpace.Shown(plain, stage: .full(DriveArt.destination)).startup?.purgeable, 0)
        XCTAssertEqual(plain.sentence, "Drive health is good. 66% of 994 GB is used.")
        XCTAssertEqual(DriveReading.board().sentence, "Drive health is good. 62% of 994 GB is used.", "Without what macOS can clear, as in the picture")
        XCTAssertEqual(DriveReading.board().externals.map(\.isNearlyFull), [true])
        XCTAssertEqual(DriveReading.size(1_820_000_000_000), "1.82 TB")
        XCTAssertEqual(DriveReading.size(2_000_000_000_000), "2 TB")
        XCTAssertEqual(DriveReading.operations(12_400), "12k")
    }

    /// Another speed alone draws the lines of both speeds again, and leaves the drives as they are.
    func testASpeedLeavesTheDrivesAlone() async throws {
        let stage = Stage(DriveReading.board()), cache = PictureCache()
        let window = DrawingGallery.window(StageView(stage: stage, cache: cache), size: CGSize(width: 420, height: 330), isDark: true, scale: 1)
        defer { window.close() }
        try await DrawingGallery.waitForPicture(in: window)
        let live = DrawingGallery.views(PictureLiveView.self, in: window.contentView)
        XCTAssertEqual(live.map(\.changeCount), [1, 1, 1])
        stage.reading = .board(speed: 0.5)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(live.map(\.changeCount).sorted(), [1, 2, 2])
        XCTAssertEqual(cache.drawCount, 1)
    }

    private final class Stage: ObservableObject {
        @Published var reading: DriveReading
        init(_ reading: DriveReading) { self.reading = reading }
    }

    private struct StageView: View {
        @ObservedObject var stage: Stage
        let cache: PictureCache
        var body: some View { DrivePicture(reading: stage.reading, cache: cache) }
    }

    /// VoiceOver goes from the number to the drawing, and through it like the power, the packets and the names do.
    func testTheReadingOrder() async throws {
        let expected: [(GalleryPart, [String])] = [
            (.battery, ["Power, 14.2 watts. What your Mac is using. The battery lasts until about 19:30.", "No charger, Unplugged 10:36",
                        "This Mac, 14.2 W in use", "14.2 W from the battery", "Battery, 78% charged, 4 h 58 m left, empty 19:30"]),
            (.network, ["Down, 12.4 MB/s", "Up, 1.8 MB/s", "Traffic over the last 5 minutes. Downloads reached 21.0 MB/s, uploads 4.2 MB/s",
                        // The chart can be walked through with VoiceOver, as the other charts can.
                        "now, down 12.4 MB/s, up 1.8 MB/s",
                        "This Mac", "Wi-Fi 88%", "Home-5G", "14 ms", "Internet"]),
            (.disk, ["334 GB free on the startup drive. Drive health is good. 62% of 994 GB is used.",
                     "Macintosh HD, 62% used, 334 GB free, 48 GB can be cleared by macOS", "Samsung T7, 91% used, 180 GB free, nearly full",
                     "Reading, 84 MB/s, 1,240 IOPS", "Writing, 22 MB/s, 310 IOPS"]),
        ]
        for (part, words) in expected {
            let item = try XCTUnwrap(part.cases.first { $0.name == "board" })
            let spoken = try await CutawayPartTests.spoken(item, of: part)
            XCTAssertEqual(spoken, words)
        }
    }

    // MARK: - Cost

    /// `ISTATS_PARTS_BENCH=1`: how long the fixed layers and one new reading take to draw.
    func testDrawingTimes() throws {
        guard ProcessInfo.processInfo.environment["ISTATS_PARTS_BENCH"] != nil else { throw XCTSkip("Set ISTATS_PARTS_BENCH") }
        func time(_ name: String, _ count: Int, _ draw: () -> CGImage?) {
            let times = (0..<count).map { _ in
                let start = DispatchTime.now().uptimeNanoseconds
                _ = draw()
                return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            }.sorted()
            print(String(format: "BENCH %@: median %.1f ms, slowest %.1f ms", name, times[count / 2], times[count - 1]))
        }
        func live<Shown>(_ name: String, _ shown: Shown, _ area: CGRect, _ scale: CGFloat, _ draw: (Shown, Painter) -> Void) {
            time("\(name) reading \(Int(scale))x", 60) {
                Painter.image(size: area.size, scale: scale, isDark: true, isOpaque: false) {
                    $0.context.translateBy(x: -area.minX, y: -area.minY)
                    draw(shown, $0)
                }
            }
        }
        let power = PictureStage.full(BatteryArt.destination), net = PictureStage.full(NetworkArt.destination), disk = PictureStage.full(DriveArt.destination)
        let drives = DriveReading.board(), layout = DriveLayout(disk, externalCount: 1)
        for scale in [1.0, 2] {
            for (name, art, stage) in [("battery", BatteryArt(stage: power) as any PictureArt, power), ("network", NetworkArt(stage: net), net), ("disk", DriveArt(layout: layout), disk)] {
                time("\(name) fixed \(Int(scale))x", 15) { Painter.image(size: stage.size, scale: scale, isDark: true, isOpaque: true) { art.drawBack($0) } }
            }
            live("battery", BatteryFlow.Shown(.board("Charging"), stage: power), BatteryFlow.area(BatteryLayout(power)), scale, BatteryFlow.draw)
            live("network traffic", Traffic.Shown(.board(), stage: net), NetworkLayout(net).chart, scale, Traffic.draw)
            live("network route", RouteWay.Shown(.board(), stage: net), NetworkLayout(net).way, scale, RouteWay.draw)
            live("disk drives", DriveSpace.Shown(drives, stage: disk), DriveSpace.area(layout), scale, DriveSpace.draw)
            live("disk speed", SpeedLine.Shown(minute: drives.write?.minute, isWriting: true, isPaused: false, place: layout.writeLine), SpeedLine.area(layout.writeLine), scale, SpeedLine.draw)
        }
        time("battery curve", 60) { _ = BatteryFlow.Shown(.board("Charging"), stage: power); return nil }
        time("network curves", 60) { _ = Traffic.Shown(.board(), stage: net); return nil }
    }
}
#endif
