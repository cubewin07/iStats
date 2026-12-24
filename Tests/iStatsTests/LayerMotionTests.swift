import XCTest
import SwiftUI
import AppKit
@testable import iStats

/// Motion that Core Animation runs instead of SwiftUI (issue #27).
@MainActor
final class LayerMotionTests: XCTestCase {
    private func show(_ view: NSView, size: CGSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: -5_000, y: -5_000), size: size), styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.orderFrontRegardless()
        view.layoutSubtreeIfNeeded()
        // Core Animation animates changes only of layers it has already drawn.
        view.displayIfNeeded()
        CATransaction.flush()
        return window
    }

    func testBarStartsAtTheLeftOrTheBottomAndKeepsAMinimumLength() {
        let bar = BarLayerView()
        bar.frame = NSRect(x: 0, y: 0, width: 200, height: 8)
        bar.minimumLength = 8
        bar.show(0.5, duration: 0)
        XCTAssertEqual(bar.target, CGRect(x: 0, y: 0, width: 100, height: 8))
        bar.show(0.01, duration: 0)
        XCTAssertEqual(bar.target.width, 8)
        bar.show(0.001, duration: 0)
        XCTAssertEqual(bar.target.width, 0)
        bar.show(3, duration: 0)
        XCTAssertEqual(bar.target.width, 200)

        bar.axis = .vertical
        bar.frame = NSRect(x: 0, y: 0, width: 10, height: 40)
        bar.show(0.25, duration: 0)
        XCTAssertEqual(bar.target, CGRect(x: 0, y: 30, width: 10, height: 10)) // from the top, as in SwiftUI
    }

    func testBarGlidesOnlyAfterItsFirstValue() {
        let bar = BarLayerView()
        bar.show(0.2, duration: 0.6)
        let window = show(bar, size: CGSize(width: 200, height: 8))
        defer { window.close() }
        XCTAssertEqual(bar.bar.frame.width, 40)
        XCTAssertNil(bar.bar.animationKeys())
        bar.show(0.8, duration: 0.6)
        XCTAssertEqual(bar.bar.frame.width, 160)
        XCTAssertFalse((bar.bar.animationKeys() ?? []).isEmpty)
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let shown = bar.bar.presentation()?.frame.width ?? 0
        XCTAssertGreaterThan(shown, 40)
        XCTAssertLessThan(shown, 160)
    }

    func testTurbineSpinsAndIgnoresSmallChangesOfSpeed() throws {
        let view = SpinningLayerView()
        view.makePath = { TurbineShape().path(in: $0).cgPath }
        view.speed = 1
        let window = show(view, size: CGSize(width: 40, height: 40))
        defer { window.close() }
        let key = "transform.rotation.z"
        let animation = try XCTUnwrap(view.shapeLayer.animation(forKey: key) as? CABasicAnimation)
        XCTAssertEqual(animation.duration, 1, accuracy: 1e-9)
        XCTAssertGreaterThan(try XCTUnwrap(animation.toValue as? Double), try XCTUnwrap(animation.fromValue as? Double))
        XCTAssertTrue(view.layer?.isGeometryFlipped ?? false, "A positive angle must turn clockwise")

        view.speed = 1.02
        XCTAssertEqual(view.appliedSpeed, 1)
        view.speed = 1.5
        XCTAssertEqual(view.appliedSpeed, 1.5)
        view.speed = 0
        XCTAssertNil(view.shapeLayer.animation(forKey: key))
    }

    func testDashesMoveForwardOnePatternAtATime() throws {
        let view = DashLayerView()
        view.velocity = 24
        let window = show(view, size: CGSize(width: 100, height: 20))
        defer { window.close() }
        let animation = try XCTUnwrap(view.shapeLayer.animation(forKey: "lineDashPhase") as? CABasicAnimation)
        XCTAssertEqual(animation.duration, 0.5, accuracy: 1e-9) // 12 pt at 24 pt/s
        let from = try XCTUnwrap(animation.fromValue as? Double), to = try XCTUnwrap(animation.toValue as? Double)
        XCTAssertEqual(to - from, -12, accuracy: 1e-9)
        view.velocity = 0
        XCTAssertNil(view.shapeLayer.animation(forKey: "lineDashPhase"))
    }

    func testLayoutKeepsATurnedLayersShape() {
        let view = SpinningLayerView()
        view.frame = CGRect(x: 0, y: 0, width: 40, height: 40)
        view.shapeLayer.setValue(Double.pi / 4, forKeyPath: "transform.rotation.z")
        view.layout()
        XCTAssertEqual(view.shapeLayer.bounds, CGRect(x: 0, y: 0, width: 40, height: 40))
        XCTAssertEqual(view.shapeLayer.position, CGPoint(x: 20, y: 20))
    }
}
