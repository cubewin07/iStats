import XCTest
import SwiftUI
import AppKit
@testable import iStatsCore
@testable import iStats

@MainActor
final class InstrumentKitTests: XCTestCase {

    // MARK: - 1. Secondary Series Hues

    func testSecondarySeriesColorsResolveInLightAndDark() {
        let seriesColors: [Color] = [
            CategoryPalette.Series.cpuUser,
            CategoryPalette.Series.cpuSystem,
            CategoryPalette.Series.cpuEfficiency,
            CategoryPalette.Series.memoryApp,
            CategoryPalette.Series.memoryWired,
            CategoryPalette.Series.memoryCompressed,
            CategoryPalette.Series.memoryCached,
            CategoryPalette.Series.networkDownload,
            CategoryPalette.Series.networkUpload,
            CategoryPalette.Series.diskRead,
            CategoryPalette.Series.diskWrite
        ]

        XCTAssertEqual(seriesColors.count, 11)
        for color in seriesColors {
            let nsColor = NSColor(color)
            XCTAssertNotNil(nsColor.usingColorSpace(.displayP3))
        }
    }

    func testCategoryPaletteUsesSRGBMatchingPaletteContrast() {
        let aqua = NSAppearance(named: .aqua)!
        let dark = NSAppearance(named: .darkAqua)!

        for category in MetricCategory.allCases {
            let hex = PaletteContrast.Hex.categoryTint(for: category)
            let dynamic = CategoryPalette.nsColor(for: category)

            var lightResolved: NSColor?
            aqua.performAsCurrentDrawingAppearance {
                lightResolved = dynamic.usingColorSpace(.sRGB)
            }
            let expectedLight = RGBColor(hex: hex.light)!
            XCTAssertEqual(Double(lightResolved!.redComponent), expectedLight.red, accuracy: 0.002)
            XCTAssertEqual(Double(lightResolved!.greenComponent), expectedLight.green, accuracy: 0.002)
            XCTAssertEqual(Double(lightResolved!.blueComponent), expectedLight.blue, accuracy: 0.002)

            var darkResolved: NSColor?
            dark.performAsCurrentDrawingAppearance {
                darkResolved = dynamic.usingColorSpace(.sRGB)
            }
            let expectedDark = RGBColor(hex: hex.dark)!
            XCTAssertEqual(Double(darkResolved!.redComponent), expectedDark.red, accuracy: 0.002)
            XCTAssertEqual(Double(darkResolved!.greenComponent), expectedDark.green, accuracy: 0.002)
            XCTAssertEqual(Double(darkResolved!.blueComponent), expectedDark.blue, accuracy: 0.002)
        }
    }

    // MARK: - 5. LiveNumber Cadence Gate (A12)

    // MARK: - 6. ProcessIconCache Negative Caching (B12)

    func testProcessIconCacheCachesMissesForNonAppProcesses() {
        var lookupCount = 0
        let sampleImage = NSImage(size: NSSize(width: 16, height: 16))
        let cache = ProcessIconCache(maxEntries: 4) { pid in
            lookupCount += 1
            return pid == 42 ? sampleImage : nil
        }

        // Non-app process miss: hits resolver once, subsequent calls return nil from negative cache
        XCTAssertNil(cache.icon(for: 999, bundleID: nil))
        XCTAssertEqual(lookupCount, 1)
        XCTAssertTrue(cache.hasCachedEntry(for: 999, bundleID: nil))

        XCTAssertNil(cache.icon(for: 999, bundleID: nil))
        XCTAssertNil(cache.icon(for: 999, bundleID: nil))
        XCTAssertEqual(lookupCount, 1, "B12: cached miss must not re-query resolver")

        // App process hit: hits resolver once, subsequent calls return cached NSImage
        XCTAssertNotNil(cache.icon(for: 42, bundleID: "com.example.App"))
        XCTAssertEqual(lookupCount, 2)
        XCTAssertNotNil(cache.icon(for: 42, bundleID: "com.example.App"))
        XCTAssertEqual(lookupCount, 2)
    }
}
