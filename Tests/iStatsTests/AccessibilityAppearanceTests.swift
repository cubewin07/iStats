import XCTest
import SwiftUI
import AppKit
@testable import iStatsCore
@testable import iStats

@MainActor
final class AccessibilityAppearanceTests: XCTestCase {

    private func makeContext() -> (UserDefaults, PreferencesStore, MetricsCoordinator, String) {
        let suiteName = "test.istats.accessibility.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let prefs = PreferencesStore(userDefaults: defaults)
        let coord = MetricsCoordinator(preferencesStore: prefs)
        return (defaults, prefs, coord, suiteName)
    }

    private func cleanup(defaults: UserDefaults, suiteName: String) {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - 1. Appearance Matrix: Light & Dark Modes Across All 8 Panels

    // MARK: - 2. Reduce Motion Policy

    func testReduceMotionPolicyFallbacks() {
        // Glide fraction returns 0.0 when elapsed is 0 or interval <= 0
        XCTAssertEqual(LiveChartMath.glideOffset(elapsed: 0.5, interval: 0.0), 0.0)

        // Motion policy reduced enum behavior
        let full = MotionPolicy.full
        let reduced = MotionPolicy.reduced
        let frozen = MotionPolicy.frozen

        XCTAssertTrue(full.allowsContinuousAnimation)
        XCTAssertTrue(full.allowsEasing)

        XCTAssertFalse(reduced.allowsContinuousAnimation)
        XCTAssertTrue(reduced.allowsEasing)

        XCTAssertFalse(frozen.allowsContinuousAnimation)
        XCTAssertFalse(frozen.allowsEasing)
    }

    // MARK: - 3. Differentiate Without Colour

    func testDifferentiateWithoutColourSymbols() {
        // Each StatusLevel has a distinct, unambiguous SF Symbol name
        let levels: [StatusLevel] = StatusLevel.allCases
        var symbolSet = Set<String>()

        for level in levels {
            let symbol = level.symbolName
            XCTAssertFalse(symbol.isEmpty, "StatusLevel.\(level) must have non-empty symbolName")
            symbolSet.insert(symbol)
        }

        XCTAssertEqual(symbolSet.count, levels.count, "Each StatusLevel must have a unique SF symbol for colorblind accessibility")
    }
}
