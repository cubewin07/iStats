#if DEBUG
import XCTest
import AppKit
import SwiftUI
@testable import iStatsCore
@testable import iStats

/// Checks on every part that is in the drawing gallery.
@MainActor
final class CutawayPartTests: XCTestCase {
}

// MARK: - On request

extension CutawayPartTests {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    func testWritesTheGallery() async throws {
        guard let folder = environment["ISTATS_GALLERY_DIR"] else { throw XCTSkip("Set ISTATS_GALLERY_DIR to a folder") }
        let only = environment["ISTATS_GALLERY_PARTS"]?.split(separator: ",").map(String.init)
        let parts = GalleryPart.all.filter { only?.contains($0.name) ?? true }
        let names = try await DrawingGallery.write(parts, to: URL(fileURLWithPath: folder))
        print("GALLERY \(names.count) pictures in \(folder)")
        XCTAssertFalse(names.isEmpty)
    }

    func testShowsTheGallery() throws {
        guard environment["ISTATS_GALLERY_WINDOW"] != nil else { throw XCTSkip("Set ISTATS_GALLERY_WINDOW=1") }
        NSApplication.shared.setActivationPolicy(.regular)
        let window = DrawingGalleryView.show()
        NSApp.activate(ignoringOtherApps: true)
        while window.isVisible {
            if let event = NSApp.nextEvent(matching: .any, until: Date().addingTimeInterval(0.1), inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
    }
}
#endif
