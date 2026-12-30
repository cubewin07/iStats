import SwiftUI
import iStatsCore

// What every chart of the new interface shares. A chart is one small image in a Core Animation layer
// (`PictureLiveLayer`), because `Canvas` cost over 100 MB of memory when 10.2 measured it. The line and the dots of
// the pointer lie above it in views of their own, so moving the pointer never draws a chart again.

// MARK: - Colour

/// The colours a chart may use, by what they stand for.
enum ChartInk: Hashable {
    case accent
    /// The three largest apps, largest first.
    case tone(Int)
    case everythingElse
    case text
    /// The card behind the chart, for the edge of a dot.
    case card
    case upload
    /// A stretch that needs attention, such as tight memory.
    case warning
    case slowAnswer
    /// The second line of a chart with two that belong together.
    case second

    func color(for destination: PanelDestination, dark: Bool, isPaused: Bool = false) -> iStatsCore.RGBColor {
        let skin = CutawayPalette.Skin(for: destination, dark: dark)
        let color: iStatsCore.RGBColor
        switch self {
        case .accent: color = skin.accent
        case .tone(let index): color = skin.appTones[min(max(index, 0), skin.appTones.count - 1)]
        case .everythingElse: color = skin.quietTone
        case .text: color = skin.text
        case .card: color = skin.solidCard
        case .upload: color = CutawayPalette.uploadLine(dark: dark)
        case .warning: color = CutawayPalette.chartWarning(dark: dark)
        case .slowAnswer: color = CutawayPalette.slowAnswer(dark: dark)
        case .second: color = skin.appTones[1]
        }
        return isPaused ? color.saturated(by: CutawayPalette.pausedCardSaturation) : color
    }

    /// Follows light and dark mode.
    func color(for destination: PanelDestination, isPaused: Bool) -> Color {
        Cutaway.color(
            light: color(for: destination, dark: false, isPaused: isPaused), dark: color(for: destination, dark: true, isPaused: isPaused))
    }
}

extension EnvironmentValues {
    private struct IsChartPaused: EnvironmentKey { static let defaultValue = false }

    /// Old readings lose most of their colour. The card that is told the moment sets it for its charts.
    var isChartPaused: Bool {
        get { self[IsChartPaused.self] }
        set { self[IsChartPaused.self] = newValue }
    }
}

// MARK: - Scale

/// The time and the values that a chart covers, and where they lie in it.
struct ChartPlot: Hashable {
    var start: TimeInterval
    var end: TimeInterval
    var maximum: Double
    var minimum = 0.0
    /// Where the smallest and the largest value are, counted from the upper left corner of the chart.
    var rect: CGRect
    /// Below a middle line the values grow downwards.
    var isUpsideDown = false

    func x(_ time: TimeInterval) -> CGFloat {
        end > start ? rect.minX + (time - start) / (end - start) * rect.width : rect.maxX
    }

    /// Higher values than the scale has stay at its edge.
    func y(_ value: Double) -> CGFloat {
        let share = maximum > minimum ? min(1, max(0, (value - minimum) / (maximum - minimum))) : 0
        return isUpsideDown ? rect.minY + share * rect.height : rect.maxY - share * rect.height
    }

    func time(atX x: CGFloat) -> TimeInterval {
        rect.width > 0 ? start + min(1, max(0, (x - rect.minX) / rect.width)) * (end - start) : end
    }

    /// Where the smallest value is.
    var base: CGFloat { isUpsideDown ? rect.minY : rect.maxY }

    func contains(_ time: TimeInterval) -> Bool { time >= start && time <= end }

    func line(_ run: SmoothCurve.Run) -> CGPath {
        let path = CGMutablePath()
        guard let first = run.segments.first else { return path }
        func place(_ point: LiveChartMath.Point2D) -> CGPoint { CGPoint(x: x(point.x), y: y(point.y)) }
        path.move(to: place(first.start))
        for segment in run.segments {
            path.addCurve(to: place(segment.end), control1: place(segment.control1), control2: place(segment.control2))
        }
        return path
    }

    /// From the line down to the smallest value.
    func area(_ run: SmoothCurve.Run) -> CGPath {
        let path = CGMutablePath()
        guard let first = run.points.first, let last = run.points.last, !run.segments.isEmpty else { return path }
        path.addPath(line(run))
        path.addLine(to: CGPoint(x: x(last.timestamp), y: base))
        path.addLine(to: CGPoint(x: x(first.timestamp), y: base))
        path.closeSubpath()
        return path
    }
}

// MARK: - Drawing

extension Painter {
    /// One line over the soft area of its colour, which ends at `bottom` strength at the smallest value. A reading
    /// without neighbours is a dot, and where nothing was recorded nothing is drawn.
    func chart(
        _ curve: SmoothCurve, _ plot: ChartPlot, color: iStatsCore.RGBColor, width: CGFloat, fill: Double?, bottom: Double = 0,
        stroke: ((CGPath) -> Void)? = nil
    ) {
        // Readings from just before the start lead the line in from the edge.
        within(CGPath(rect: CGRect(x: plot.rect.minX, y: -100, width: plot.rect.width + 100, height: plot.rect.maxY + 200), transform: nil)) {
            if let fill {
                let all = CGMutablePath()
                curve.runs.forEach { all.addPath(plot.area($0)) }
                let box = all.boundingBoxOfPath
                if !box.isNull {
                    self.fill(
                        all, [(0, color.withAlpha(fill)), (1, color.withAlpha(bottom))],
                        from: CGPoint(x: 0, y: plot.isUpsideDown ? box.maxY : box.minY), to: CGPoint(x: 0, y: plot.base))
                }
            }
            for run in curve.runs {
                if run.segments.isEmpty {
                    guard let point = run.points.first, plot.contains(point.timestamp) else { continue }
                    dot(at: CGPoint(x: plot.x(point.timestamp), y: plot.y(point.value)), radius: width, color: color)
                } else if let stroke {
                    stroke(plot.line(run))
                } else {
                    self.stroke(plot.line(run), color, width: width, cap: .round)
                }
            }
        }
    }

    func dot(at center: CGPoint, radius: CGFloat, color: iStatsCore.RGBColor, edge: iStatsCore.RGBColor? = nil) {
        let circle = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
        fill(circle, color)
        if let edge { stroke(circle, edge, width: 2) }
    }
}

/// The image of a chart, a little larger than the chart, so that lines and dots at its edge are whole.
struct ChartImage<Reading: Hashable>: View {
    let reading: Reading
    let size: CGSize
    let draw: @MainActor (Reading, Painter) -> Void

    static var margin: CGFloat { 6 }

    var body: some View {
        let area = CGRect(origin: .zero, size: size).insetBy(dx: -Self.margin, dy: -Self.margin)
        PictureLiveLayer(reading: reading, area: area, draw: draw)
            .frame(width: area.width, height: area.height)
            .padding(-Self.margin)
            .accessibilityHidden(true)
    }
}

// MARK: - Pointing

/// The `ScrubModel` of a panel. Only the views that show the moment watch it: the pointer of each chart, and numbers.
/// Whoever creates it keeps it in a `State`, which does not watch.
@MainActor
final class ChartScrub: ObservableObject {
    @Published private(set) var model = ScrubModel()

    func change(_ change: (inout ScrubModel) -> Void) {
        var next = model
        change(&next)
        if next != model { model = next }
    }
}

/// The line and the dots at the moment on show, the pointer and the arrow keys, and what VoiceOver says.
struct ChartPointer: View {
    struct Dot {
        let y: CGFloat
        let ink: ChartInk
    }

    /// Names the chart within its panel.
    let chart: String
    let destination: PanelDestination
    let size: CGSize
    let plot: ChartPlot
    /// What the pointer snaps to, oldest first.
    let points: [ChartPoint]
    let longestGap: TimeInterval
    /// Such as "CPU over the last minute, from 12% to 40%".
    let summary: String
    /// The reading at a moment, or now.
    let spoken: (TimeInterval?) -> String
    var lineStrength = 0.5
    let dots: (TimeInterval) -> [Dot]
    @ObservedObject var scrub: ChartScrub
    @Environment(\.isChartPaused) private var isPaused

    private var reachable: [ChartPoint] { points.filter { plot.contains($0.timestamp) } }

    var body: some View {
        let moment = scrub.model.moment.flatMap { plot.contains($0) ? $0 : nil }
        ZStack(alignment: .topLeading) {
            if let moment {
                let x = plot.x(moment)
                Rectangle().fill(ChartInk.text.color(for: destination, isPaused: false).opacity(lineStrength))
                    .frame(width: 1, height: size.height).offset(x: x - 0.5)
                ForEach(Array(dots(moment).enumerated()), id: \.offset) { _, dot in
                    ScrubDot(
                        color: dot.ink.color(for: destination, isPaused: isPaused), edge: ChartInk.card.color(for: destination, isPaused: false),
                        radius: 4)
                        .position(x: x, y: dot.y)
                }
            }
            ChartPointerSurface(chart: chart, plot: plot, points: reachable, longestGap: longestGap, scrub: scrub)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityValue(spoken(moment))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: scrub.change { $0.step(by: 1, on: chart, points: reachable) }
            case .decrement: scrub.change { $0.step(by: -1, on: chart, points: reachable) }
            @unknown default: break
            }
        }
    }
}

private struct ChartPointerSurface: NSViewRepresentable {
    let chart: String
    let plot: ChartPlot
    let points: [ChartPoint]
    let longestGap: TimeInterval
    let scrub: ChartScrub

    func makeNSView(context: Context) -> ChartPointerView { ChartPointerView() }
    func updateNSView(_ view: ChartPointerView, context: Context) {
        view.target = .init(chart: chart, plot: plot, points: points, longestGap: longestGap, scrub: scrub)
    }
    static func dismantleNSView(_ view: ChartPointerView, coordinator: ()) { view.leave() }
}

/// Takes the pointer over a chart. After a click, or with the Tab key, the arrow keys go from reading to reading;
/// until then they belong to the panel, which changes tabs with them.
final class ChartPointerView: NSView {
    struct Target {
        let chart: String
        let plot: ChartPlot
        let points: [ChartPoint]
        let longestGap: TimeInterval
        let scrub: ChartScrub
    }

    var target: Target?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func isAccessibilityElement() -> Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { point(at: event) }
    override func mouseMoved(with event: NSEvent) { point(at: event) }
    override func mouseDragged(with event: NSEvent) { point(at: event) }
    override func mouseExited(with event: NSEvent) { leave() }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        point(at: event)
    }

    private func point(at event: NSEvent) { point(atX: convert(event.locationInWindow, from: nil).x) }

    func point(atX x: CGFloat) {
        guard let target else { return }
        target.scrub.change {
            $0.point(at: target.plot.time(atX: x), on: target.chart, points: target.points, longestGap: target.longestGap)
        }
    }

    func leave() {
        guard let target else { return }
        // The view may be leaving during an update of its panel, which must not change what others show.
        DispatchQueue.main.async { MainActor.assumeIsolated { target.scrub.change { $0.leave(target.chart) } } }
    }

    override func keyDown(with event: NSEvent) {
        let steps: Int
        switch event.keyCode {
        case PanelKeyMap.leftArrowKeyCode: steps = -1
        case PanelKeyMap.rightArrowKeyCode: steps = 1
        default: return super.keyDown(with: event)
        }
        guard let target, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) else { return super.keyDown(with: event) }
        target.scrub.change { $0.step(by: steps, on: target.chart, points: target.points) }
    }

    override func resignFirstResponder() -> Bool {
        leave()
        return super.resignFirstResponder()
    }

    // The ring shows where the arrow keys go.
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill() }
}

/// The time at both ends of a chart. The right one is that of the pointer while it is on the chart.
struct ChartCaption: View {
    let destination: PanelDestination
    let start: String
    let plot: ChartPlot
    /// The right one in the colour of the text, where it belongs to numbers below.
    var isStrong = false
    var now = "Now"
    /// Charts whose number line says the moment keep their caption as it is.
    var followsPointer = true
    @ObservedObject var scrub: ChartScrub

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        let moment = followsPointer ? scrub.model.moment.flatMap { plot.contains($0) ? $0 : nil } : nil
        HStack(spacing: 0) {
            Text(start).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
            Spacer(minLength: 8)
            Text(moment.map { ChartText.ago(plot.end - $0) } ?? now)
                .cutaway(isStrong ? Cutaway.Typography.smallNumberMedium : Cutaway.Typography.smallNumber)
                .foregroundStyle(isStrong ? colors.text : colors.secondTextOnCard)
        }
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}

// MARK: - Words

enum ChartText {
    /// "35 s ago", "4 min ago", "3 h 10 min ago".
    static func ago(_ seconds: TimeInterval) -> String {
        let seconds = Int(max(0, seconds).rounded())
        if seconds < 60 { return "\(seconds) s ago" }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min ago" }
        return minutes % 60 == 0 ? "\(minutes / 60) h ago" : "\(minutes / 60) h \(minutes % 60) min ago"
    }

    /// The whole chart in one sentence.
    static func summary(_ name: String, _ span: String, _ values: [Double], format: (Double) -> String) -> String {
        guard let low = values.min(), let high = values.max() else { return "\(name) over the last \(span), nothing recorded" }
        return "\(name) over the last \(span), from \(format(low)) to \(format(high))"
    }

    /// The stored reading at a moment, or the last one.
    static func reading(
        at moment: TimeInterval?, in points: [ChartPoint], longestGap: TimeInterval, end: TimeInterval, format: (Double) -> String
    ) -> String {
        var model = ScrubModel()
        if let moment { model.point(at: moment, on: "", points: points, longestGap: longestGap) }
        let value = model.reading(in: points, longestGap: longestGap).map { format($0.value) } ?? "nothing recorded"
        return moment.map { "\(ago(end - $0)), \(value)" } ?? "now \(value)"
    }
}
