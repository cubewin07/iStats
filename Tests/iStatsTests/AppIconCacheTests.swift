import AppKit
import XCTest
@testable import iStats

@MainActor
final class AppIconCacheTests: XCTestCase {
    /// Counts loads. Can hold them back until told.
    private actor Loader {
        private(set) var paths: [String] = []
        private var isHeld: Bool
        private var waiting: [CheckedContinuation<Void, Never>] = []

        init(isHeld: Bool = false) { self.isHeld = isHeld }

        func load(_ path: String) async -> CGImage? {
            paths.append(path)
            if isHeld { await withCheckedContinuation { waiting.append($0) } }
            return CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                             space: CGColorSpaceCreateDeviceRGB(),
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }

        func letGo() {
            isHeld = false
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private func makeCache(_ loader: Loader, limit: Int = 10, delay: Duration = .seconds(60)) -> AppIconCache {
        AppIconCache(limit: limit, releaseDelay: delay, load: { await loader.load($0) })
    }

    private func wait(until condition: () async -> Bool) async throws {
        for _ in 0..<400 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("Waited too long")
    }

    func testLoadsEachIconOnce() async {
        let loader = Loader()
        let cache = makeCache(loader)
        cache.startDemand()
        XCTAssertNil(cache.loadedIcon(for: "/a.app"))
        let first = await cache.icon(for: "/a.app")
        let second = await cache.icon(for: "/a.app")
        XCTAssertNotNil(first)
        XCTAssertTrue(first === second)
        XCTAssertTrue(cache.loadedIcon(for: "/a.app") === first)
        let paths = await loader.paths
        XCTAssertEqual(paths, ["/a.app"])
    }

    func testRowsThatAskAtTheSameTimeShareOneLoad() async throws {
        let loader = Loader(isHeld: true)
        let cache = makeCache(loader)
        cache.startDemand()
        let rows = (0..<5).map { _ in Task { await cache.icon(for: "/a.app") } }
        try await wait { await loader.paths.count == 1 }
        try await Task.sleep(for: .milliseconds(20))
        await loader.letGo()
        for row in rows {
            let icon = await row.value
            XCTAssertNotNil(icon)
        }
        let paths = await loader.paths
        XCTAssertEqual(paths.count, 1)
    }

    func testKeepsNoMoreThanTheLimitAndDropsTheLeastUsed() async {
        let cache = makeCache(Loader(), limit: 2)
        cache.startDemand()
        _ = await cache.icon(for: "/a.app")
        _ = await cache.icon(for: "/b.app")
        XCTAssertNotNil(cache.loadedIcon(for: "/a.app"))
        _ = await cache.icon(for: "/c.app")
        XCTAssertEqual(cache.count, 2)
        XCTAssertNotNil(cache.loadedIcon(for: "/a.app"))
        XCTAssertNil(cache.loadedIcon(for: "/b.app"))
        XCTAssertNotNil(cache.loadedIcon(for: "/c.app"))
    }

    func testReleasesOnlyAfterTheLastPanelClosed() async throws {
        let cache = makeCache(Loader(), delay: .milliseconds(30))
        cache.startDemand()
        cache.startDemand()
        _ = await cache.icon(for: "/a.app")
        cache.stopDemand()
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(cache.count, 1, "another panel is still open")
        cache.stopDemand()
        XCTAssertEqual(cache.count, 1, "the next panel may open at once")
        try await wait { cache.count == 0 }
    }

    func testOpeningTheNextPanelKeepsTheIcons() async throws {
        let cache = makeCache(Loader(), delay: .milliseconds(40))
        cache.startDemand()
        _ = await cache.icon(for: "/a.app")
        cache.stopDemand()
        cache.startDemand()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(cache.count, 1)
    }

    func testALoadThatEndsAfterTheReleaseIsNotKept() async throws {
        let loader = Loader(isHeld: true)
        let cache = makeCache(loader)
        cache.startDemand()
        let row = Task { await cache.icon(for: "/a.app") }
        try await wait { await loader.paths.count == 1 }
        cache.stopDemand()
        cache.release()
        await loader.letGo()
        let icon = await row.value
        XCTAssertNotNil(icon)
        XCTAssertEqual(cache.count, 0)
    }

    func testNothingIsKeptWithoutAPanel() async {
        let cache = makeCache(Loader())
        let icon = await cache.icon(for: "/a.app")
        XCTAssertNotNil(icon)
        XCTAssertEqual(cache.count, 0)
    }

    func testRealIconHasTheSizeOfTheLists() async throws {
        let cache = AppIconCache()
        cache.startDemand()
        let loaded = await cache.icon(for: "/System/Library/CoreServices/Finder.app")
        let icon = try XCTUnwrap(loaded)
        XCTAssertEqual(icon.width, AppIconCache.pixelSize)
        XCTAssertEqual(icon.height, AppIconCache.pixelSize)
        XCTAssertLessThanOrEqual(icon.bytesPerRow * icon.height * AppIconCache.defaultLimit, 3_000_000)
        cache.release()
    }
}
