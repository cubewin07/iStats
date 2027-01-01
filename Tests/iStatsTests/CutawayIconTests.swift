import AppKit
import SwiftUI
import XCTest
@testable import iStats

/// The drawn icons beside the ones in the source of the boards, which macOS draws itself from their SVG.
@MainActor
final class CutawayIconTests: XCTestCase {
    /// The name of each icon in `lib.js`.
    private static let names: [(PartIcon, String)] = [
        (.grid, "grid"), (.cpu, "cpu"), (.memory, "memory"), (.gpu, "gpu"), (.thermal, "thermal"), (.fan, "fan"), (.network, "network"),
        (.disk, "disk"), (.battery, "power"), (.bolt, "bolt"), (.pin, "pin"), (.more, "more"), (.pause, "pause"), (.play, "play"),
        (.gear, "gear"), (.info, "info"), (.search, "search"), (.warn, "warn"), (.check, "check"), (.unfold, "down"), (.cross, "x"),
        (.bell, "bell"), (.menubar, "menubar"), (.plus, "plus"),
    ]

    private static let source: URL = {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("docs/phases/phase-10-cutaway/reference/source")
    }()

    func testEveryIconIsTheOneOfTheBoards() throws {
        let library = try String(contentsOf: Self.source.appendingPathComponent("lib.js"), encoding: .utf8)
        var shapes = Self.names.map { icon, name -> (PartIcon, String, String?) in
            let start = library.range(of: "(^|[,\\n{])\(name):'", options: .regularExpression)
            let end = start.flatMap { library.range(of: "'", range: $0.upperBound..<library.endIndex) }
            return (icon, name, start.flatMap { start in end.map { String(library[start.upperBound..<$0.lowerBound]) } })
        }
        let apps = try String(contentsOf: Self.source.appendingPathComponent("appdata.js"), encoding: .utf8)
        for (icon, name) in [(PartIcon.macOS, "macOS"), (.everythingElse, "rest")] {
            let line = apps.range(of: "\(name):\\['#[0-9A-F]+','#[0-9A-F]+','[^']+'", options: .regularExpression).map { String(apps[$0]) }
            shapes.append((icon, name, line?.split(separator: "'").last.map { "<path d=\"\($0)\"/>" }))
        }
        for (icon, name, shape) in shapes {
            let shape = try XCTUnwrap(shape, name)
            for width in [1.5, 2] as [CGFloat] {
                let svg = """
                    <svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 24 24" fill="none" stroke="#000000" \
                    stroke-width="\(width)" stroke-linecap="round" stroke-linejoin="round">\(shape.replacingOccurrences(of: "currentColor", with: "#000000"))</svg>
                    """
                let board = try Self.strengths(try XCTUnwrap(NSImage(data: Data(svg.utf8)), name))
                let renderer = ImageRenderer(content: icon.view(size: 96, lineWidth: width).foregroundStyle(Color.black))
                let own = try Self.strengths(try XCTUnwrap(renderer.nsImage, name))
                XCTAssertGreaterThan(board.reduce(0, +), 100, "\(name): nothing drawn")
                // Both soften their edges in their own way. A shape in another place would change whole pixels.
                let apart = zip(board, own).map { abs($0 - $1) }.max() ?? 1
                XCTAssertLessThan(apart, 0.5, "\(name) at \(width)")
            }
        }
    }

    /// How much of each point is covered.
    private static func strengths(_ image: NSImage) throws -> [Double] {
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: 96, height: 96))
        NSGraphicsContext.restoreGraphicsState()
        return (0..<96 * 96).map { Double(bitmap.colorAt(x: $0 % 96, y: $0 / 96)?.alphaComponent ?? 0) }
    }
}
