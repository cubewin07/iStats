import SwiftUI
import AppKit
import iStatsCore

// Endless motion as Core Animation layers. The system moves a layer by itself, while a SwiftUI `TimelineView`
// updates the whole panel for every frame: a fan panel took about 15% of a core that way (issue #27).

/// A shape that keeps turning clockwise.
struct SpinningShape<S: Shape>: NSViewRepresentable {
    let shape: S
    let color: Color
    /// Turns per second. Zero stops where it is.
    let speed: Double

    func makeNSView(context: Context) -> SpinningLayerView { SpinningLayerView() }

    func updateNSView(_ view: SpinningLayerView, context: Context) {
        view.makePath = { shape.path(in: $0).cgPath }
        view.color = NSColor(color)
        view.speed = speed
    }
}

/// Dashes that move along a path from its start to its end.
struct MovingDashes: NSViewRepresentable {
    static let pattern: [CGFloat] = [5.0, 7.0]

    let path: Path
    let color: Color
    let lineWidth: CGFloat
    /// Points per second.
    let velocity: Double

    func makeNSView(context: Context) -> DashLayerView { DashLayerView() }

    func updateNSView(_ view: DashLayerView, context: Context) {
        view.path = path.cgPath
        view.lineWidth = lineWidth
        view.color = NSColor(color)
        view.velocity = velocity
    }
}

/// One shape layer in SwiftUI's coordinates that follows light and dark mode and never takes clicks.
class MotionLayerView: NSView {
    let shapeLayer = CAShapeLayer()

    var color: NSColor = .clear { didSet { if color != oldValue { applyColor() } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        shapeLayer.actions = ["path": NSNull(), "position": NSNull(), "bounds": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull()]
        layer?.addSublayer(shapeLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { restart() }
    }

    override func layout() {
        super.layout()
        // Not `frame`: on a turned layer Core Animation works the bounds out from the turned box and distorts the shape.
        shapeLayer.bounds = CGRect(origin: .zero, size: bounds.size)
        shapeLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func applyColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance { setColor(color.cgColor) }
    }

    func setColor(_ color: CGColor) {}
    func restart() {}

    /// Adds an animation without an end. It survives the panel being hidden for a moment.
    func loop(_ keyPath: String, from: Double, to: Double, duration: Double, framesPerSecond: Float) {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: framesPerSecond, preferred: framesPerSecond)
        shapeLayer.add(animation, forKey: keyPath)
    }
}

final class SpinningLayerView: MotionLayerView {
    private static let key = "transform.rotation.z"

    var makePath: ((CGRect) -> CGPath)?
    var speed: Double = 0 {
        // Readings change a little all the time; only a visible change is worth a new animation.
        didSet {
            if abs(speed - appliedSpeed) > 0.05 * max(appliedSpeed, 0.1) || (speed == 0) != (appliedSpeed == 0) { restart() }
        }
    }
    private(set) var appliedSpeed: Double = 0

    override func layout() {
        super.layout()
        shapeLayer.path = makePath?(bounds)
    }

    override func setColor(_ color: CGColor) { shapeLayer.fillColor = color }

    override func restart() {
        let angle = (shapeLayer.presentation() ?? shapeLayer).value(forKeyPath: Self.key) as? Double ?? 0
        appliedSpeed = speed
        shapeLayer.removeAnimation(forKey: Self.key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shapeLayer.setValue(angle, forKeyPath: Self.key)
        CATransaction.commit()
        // At most 1.5 turns a second: 18 degrees per frame, a quarter of the way to the next blade.
        if speed > 0 { loop(Self.key, from: angle, to: angle + 2 * .pi, duration: 1 / speed, framesPerSecond: 30) }
    }
}

final class DashLayerView: MotionLayerView {
    var path: CGPath? { didSet { shapeLayer.path = path } }
    var lineWidth: CGFloat = 1 { didSet { shapeLayer.lineWidth = lineWidth } }
    var velocity: Double = 0 {
        didSet { if abs(velocity - appliedVelocity) > 0.05 * max(appliedVelocity, 1) { restart() } }
    }
    private(set) var appliedVelocity: Double = 0

    override init() {
        super.init()
        shapeLayer.fillColor = nil
        shapeLayer.lineCap = .round
        shapeLayer.lineDashPattern = MovingDashes.pattern.map { NSNumber(value: Double($0)) }
    }

    override func setColor(_ color: CGColor) { shapeLayer.strokeColor = color }

    override func restart() {
        let period = Double(MovingDashes.pattern.reduce(0, +))
        let phase = (shapeLayer.presentation()?.lineDashPhase).map(Double.init) ?? 0
        appliedVelocity = velocity
        shapeLayer.removeAnimation(forKey: "lineDashPhase")
        if velocity > 0 {
            loop("lineDashPhase", from: phase, to: phase - period, duration: period / velocity, framesPerSecond: 24)
        }
    }
}

// MARK: - Bars and rings

/// A filled bar that glides to a new length.
struct GlidingBar: NSViewRepresentable {
    enum Axis { case horizontal, vertical }

    /// 0 to 1 of the space it gets.
    let progress: Double
    var axis: Axis = .horizontal
    var minimumLength: CGFloat = 0
    /// From start to end, for a gradient.
    let colors: [Color]
    let cornerRadius: CGFloat
    var interval: Double = 1.0

    func makeNSView(context: Context) -> BarLayerView { BarLayerView() }

    func updateNSView(_ view: BarLayerView, context: Context) {
        view.axis = axis
        view.minimumLength = minimumLength
        view.cornerRadius = cornerRadius
        view.colors = colors.map { NSColor($0) }
        view.show(progress, duration: context.environment.motionPolicy.allowsEasing ? MotionMath.valueDuration(interval: interval) : 0)
    }
}

/// A round line along a circle, clockwise from the top, that glides to a new length.
struct GlidingRing: NSViewRepresentable {
    let fraction: Double
    let color: Color
    let lineWidth: CGFloat

    func makeNSView(context: Context) -> RingLayerView { RingLayerView() }

    func updateNSView(_ view: RingLayerView, context: Context) {
        view.shapeLayer.lineWidth = lineWidth
        view.color = NSColor(color)
        view.show(fraction, duration: context.environment.motionPolicy.allowsEasing ? MotionMath.valueDuration(interval: 1) : 0)
    }
}

final class BarLayerView: NSView {
    let bar = CAGradientLayer()

    var axis: GlidingBar.Axis = .horizontal
    var minimumLength: CGFloat = 0
    var cornerRadius: CGFloat = 0 { didSet { bar.cornerRadius = cornerRadius } }
    var colors: [NSColor] = [] { didSet { if colors != oldValue { applyColors() } } }
    private var progress: Double?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        bar.cornerCurve = .continuous
        bar.startPoint = CGPoint(x: 0, y: 0.5)
        bar.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(bar)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func layout() {
        super.layout()
        place(duration: 0)
    }

    /// The first value and a new size appear at once.
    func show(_ newProgress: Double, duration: Double) {
        guard newProgress != progress else { return }
        let glides = progress != nil && window != nil
        progress = newProgress
        place(duration: glides ? duration : 0)
    }

    /// The bar's rectangle. It starts at the left or at the bottom.
    var target: CGRect {
        let progress = progress ?? 0
        // Below half a percent there is nothing to show.
        guard progress > 0.005 else {
            return axis == .horizontal
                ? CGRect(x: 0, y: 0, width: 0, height: bounds.height)
                : CGRect(x: 0, y: bounds.height, width: bounds.width, height: 0)
        }
        let full = axis == .horizontal ? bounds.width : bounds.height
        let length = min(full, max(minimumLength, full * CGFloat(progress)))
        return axis == .horizontal
            ? CGRect(x: 0, y: 0, width: length, height: bounds.height)
            : CGRect(x: 0, y: bounds.height - length, width: bounds.width, height: length)
    }

    private func place(duration: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(duration <= 0)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        bar.frame = target
        CATransaction.commit()
    }

    private func applyColors() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let resolved = colors.map(\.cgColor)
            bar.colors = resolved.count == 1 ? resolved + resolved : resolved
        }
        CATransaction.commit()
    }
}

final class RingLayerView: MotionLayerView {
    private var fraction: Double?

    override init() {
        super.init()
        shapeLayer.fillColor = nil
        shapeLayer.lineCap = .round
        shapeLayer.strokeEnd = 0
    }

    override func setColor(_ color: CGColor) { shapeLayer.strokeColor = color }

    override func layout() {
        super.layout()
        let path = CGMutablePath()
        path.addArc(
            center: CGPoint(x: bounds.midX, y: bounds.midY), radius: min(bounds.width, bounds.height) / 2,
            startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: false
        )
        shapeLayer.path = path
    }

    func show(_ newFraction: Double, duration: Double) {
        guard newFraction != fraction else { return }
        let glides = fraction != nil && window != nil && duration > 0
        fraction = newFraction
        CATransaction.begin()
        CATransaction.setDisableActions(!glides)
        CATransaction.setAnimationDuration(duration)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        shapeLayer.strokeEnd = min(1, max(0, newFraction))
        CATransaction.commit()
    }
}
