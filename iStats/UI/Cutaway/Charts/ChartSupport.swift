import Combine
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
    /// A drive that is nearly full.
    case nearlyFull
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
        case .nearlyFull: color = CutawayPalette.nearlyFullBar(dark: dark)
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
                        // Below a middle line it is strongest at that line, as on the boards.
                        from: CGPoint(x: 0, y: box.minY), to: CGPoint(x: 0, y: plot.isUpsideDown ? box.maxY : plot.base))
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
    /// What the pointer snaps to, oldest first: the readings on the chart.
    private let reachable: [ChartPoint]
    let longestGap: TimeInterval
    /// Such as "CPU over the last minute, from 12% to 40%".
    let summary: String
    /// The reading at a moment, or now.
    let spoken: (TimeInterval?) -> String
    let lineStrength: Double
    /// The moment to show without a pointer. Left out, there is then no line.
    let resting: TimeInterval?
    let dots: (TimeInterval) -> [Dot]
    /// Not observed: only the `ChartPointerView` follows it.
    let scrub: ChartScrub
    @Environment(\.isChartPaused) private var isPaused
    @Environment(\.colorScheme) private var colorScheme

    init(
        chart: String, destination: PanelDestination, size: CGSize, plot: ChartPlot, points: [ChartPoint], longestGap: TimeInterval, summary: String,
        spoken: @escaping (TimeInterval?) -> String, lineStrength: Double = 0.5, resting: TimeInterval? = nil,
        dots: @escaping (TimeInterval) -> [Dot], scrub: ChartScrub
    ) {
        self.chart = chart
        self.destination = destination
        self.size = size
        self.plot = plot
        // Here and not in `body`, which runs at every move of the pointer.
        reachable = points.filter { plot.contains($0.timestamp) && $0.value.isFinite }
        self.longestGap = longestGap
        self.summary = summary
        self.spoken = spoken
        self.lineStrength = lineStrength
        self.resting = resting
        self.dots = dots
        self.scrub = scrub
    }

    var body: some View {
        ChartPointerSurface(target: .init(
            chart: chart, plot: plot, points: reachable, longestGap: longestGap, resting: resting, scrub: scrub, destination: destination,
            isPaused: isPaused, isDark: colorScheme == .dark, lineStrength: lineStrength, dots: dots, summary: summary, spoken: spoken))
            .frame(width: size.width, height: size.height)
    }
}

struct ChartPointerSurface: NSViewRepresentable {
    let target: ChartPointerView.Target

    func makeNSView(context: Context) -> ChartPointerView { ChartPointerView() }
    func updateNSView(_ view: ChartPointerView, context: Context) { view.target = target }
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
        var resting: TimeInterval?
        let scrub: ChartScrub
        var destination = PanelDestination.overview
        var isPaused = false
        var isDark = false
        var lineStrength = 0.5
        var lineWidth: CGFloat = 1
        var dots: (TimeInterval) -> [ChartPointer.Dot] = { _ in [] }
        var summary = ""
        var spoken: (TimeInterval?) -> String = { _ in "" }
        /// How many points VoiceOver moves at a time.
        var spokenStep = 1

        /// The moment to show, if it is on this chart.
        func moment(_ model: ScrubModel) -> TimeInterval? { (model.moment ?? resting).flatMap { plot.contains($0) ? $0 : nil } }

        /// Goes on from the moment on show.
        @MainActor
        func step(by count: Int) {
            scrub.change {
                if $0.isNow, let resting { $0.point(at: resting, on: chart, points: points, longestGap: longestGap) }
                $0.step(by: count, on: chart, points: points)
            }
        }
    }

    var target: Target? {
        didSet {
            if target?.scrub !== oldValue?.scrub {
                following = target?.scrub.$model.dropFirst().sink { [weak self] model in
                    MainActor.assumeIsolated { self?.place(model) }
                }
            }
            if let target { place(target.scrub.model) }
        }
    }
    private var following: AnyCancellable?
    private let line = CALayer()
    private var dots: [CALayer] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: Line and dots

    // Layers, placed at once: SwiftUI, and a call for `layout`, would measure the whole panel again at every move.
    override func layout() {
        super.layout()
        if let target { place(target.scrub.model) }
    }

    /// - Parameter model: The new one, which is announced before it is stored.
    private func place(_ model: ScrubModel) {
        guard let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let moment = target?.moment(model), shown = target.flatMap { target in moment.map(target.dots) } ?? []
        while dots.count < shown.count {
            let dot = CALayer()
            layer.addSublayer(dot)
            dots.append(dot)
        }
        for (index, dot) in dots.enumerated() { dot.isHidden = index >= shown.count }
        line.isHidden = moment == nil
        guard let target, let moment else { return }
        if line.superlayer == nil { layer.insertSublayer(line, at: 0) }
        func color(_ ink: ChartInk, isPaused: Bool = false) -> CGColor { ink.color(for: target.destination, dark: target.isDark, isPaused: isPaused).cgColor }
        let x = target.plot.x(moment)
        line.frame = CGRect(x: x - target.lineWidth / 2, y: 0, width: target.lineWidth, height: bounds.height)
        line.backgroundColor = color(.text).copy(alpha: target.lineStrength)
        for (dot, value) in zip(dots, shown) {
            // As `ScrubDot`: the edge lies half outside.
            dot.bounds = CGRect(x: 0, y: 0, width: 10, height: 10)
            dot.position = CGPoint(x: x, y: value.y)
            dot.cornerRadius = 5
            dot.borderWidth = 2
            dot.borderColor = color(.card)
            dot.backgroundColor = color(value.ink, isPaused: target.isPaused)
        }
    }

    // MARK: VoiceOver

    // Asked only when something reads the screen, so a move of the pointer writes no sentence.
    override func isAccessibilityElement() -> Bool { target?.summary.isEmpty == false }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityLabel() -> String? { target?.summary }
    override func accessibilityValue() -> Any? { target.map { $0.spoken($0.moment($0.scrub.model)) } }
    override func accessibilityPerformIncrement() -> Bool { speakAfterStep(target?.spokenStep ?? 1) }
    override func accessibilityPerformDecrement() -> Bool { speakAfterStep(-(target?.spokenStep ?? 1)) }

    private func speakAfterStep(_ count: Int) -> Bool {
        guard let target else { return false }
        target.step(by: count)
        NSAccessibility.post(element: self, notification: .valueChanged)
        return true
    }

    // MARK: Pointer and keys

    /// The chart listens as soon as it is in a window, and not only after AppKit asks for its areas.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, trackingAreas.isEmpty { updateTrackingAreas() }
    }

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
        let time = target.plot.time(atX: x), near = HistorySeries.near(time, in: target.points)
        target.scrub.change { $0.point(at: time, on: target.chart, points: near, longestGap: target.longestGap) }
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
        target.step(by: steps)
        NSAccessibility.post(element: self, notification: .valueChanged)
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
    let scrub: ChartScrub

    var body: some View {
        let colors = Cutaway.colors(for: destination)
        let style = isStrong ? Cutaway.Typography.smallNumberMedium : Cutaway.Typography.smallNumber
        HStack(spacing: 0) {
            Text(start).cutaway(Cutaway.Typography.small).foregroundStyle(colors.secondTextOnCard)
            Spacer(minLength: 8)
            if !followsPointer { Text(now).cutaway(style).offset(y: -0.5).foregroundStyle(isStrong ? colors.text : colors.secondTextOnCard) }
        }
        .lineLimit(1)
        .overlay {
            // Drawn by AppKit: a SwiftUI text would update the whole panel at every move.
            if followsPointer {
                ChartNumbers(
                    destination: destination, spacing: 0,
                    parts: { moment in
                        let shown = moment.flatMap { plot.contains($0) ? $0 : nil }
                        return [.init(text: shown.map { ChartText.ago(plot.end - $0) } ?? now, style: style, isQuiet: !isStrong)]
                    }, scrub: scrub, isTrailing: true)
                    .offset(y: -1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Numbers that follow the pointer, side by side on one baseline.
///
/// AppKit draws them, because each change of a SwiftUI view updates the whole panel: with 60 moves a second that alone took more than 10% of a core.
/// VoiceOver does not find them, so their chart must say the same.
struct ChartNumbers: NSViewRepresentable {
    struct Part: Equatable {
        let text: String
        let style: Cutaway.Typography.Style
        let isQuiet: Bool

        static func == (one: Part, other: Part) -> Bool {
            one.text == other.text && one.isQuiet == other.isQuiet && one.style.size == other.style.size && one.style.weight == other.style.weight
        }
    }

    let destination: PanelDestination
    let spacing: CGFloat
    /// For the moment under the pointer, or nil without one.
    let parts: (TimeInterval?) -> [Part]
    let scrub: ChartScrub
    /// At the right edge, like the values of rows.
    var isTrailing = false
    /// On the light of the panel instead of a card.
    var isOnLight = false

    func makeNSView(context: Context) -> ChartNumbersView { ChartNumbersView() }
    func updateNSView(_ view: ChartNumbersView, context: Context) {
        let skin = CutawayPalette.Skin(for: destination, dark: context.environment.colorScheme == .dark)
        view.isTrailing = isTrailing
        view.follow(scrub, spacing: spacing, text: skin.text, quiet: isOnLight ? skin.secondTextOnLight : skin.secondTextOnCard, parts: parts)
    }
}

final class ChartNumbersView: NSView {
    private var parts: [ChartNumbers.Part] = []
    private var makeParts: (TimeInterval?) -> [ChartNumbers.Part] = { _ in [] }
    private var fonts: [NSFont] = []
    private var colors: [iStatsCore.RGBColor] = []
    private static let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
    private var spacing: CGFloat = 0
    var isTrailing = false
    /// How much the texts were made smaller the last time. Tests watch it.
    private(set) var shrink: CGFloat = 1
    private weak var scrub: ChartScrub?
    private var following: AnyCancellable?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    var text: String { parts.map(\.text).joined(separator: " ") }

    func follow(
        _ scrub: ChartScrub, spacing: CGFloat, text: iStatsCore.RGBColor, quiet: iStatsCore.RGBColor, parts: @escaping (TimeInterval?) -> [ChartNumbers.Part]
    ) {
        makeParts = parts
        self.spacing = spacing
        if colors != [text, quiet] {
            colors = [text, quiet]
            needsDisplay = true
        }
        if scrub !== self.scrub {
            self.scrub = scrub
            following = scrub.$model.dropFirst().sink { [weak self] model in MainActor.assumeIsolated { self?.show(model) } }
        }
        show(scrub.model)
    }

    private func show(_ model: ScrubModel) {
        let next = makeParts(model.moment)
        guard next != parts else { return }
        // The sizes stay the same while the pointer moves, and making a font takes longer than drawing with it.
        if next.map(\.style.size) != parts.map(\.style.size) || next.map(\.style.weight) != parts.map(\.style.weight) { fonts = next.map(\.style.nsFont) }
        parts = next
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard colors.count == 2, let context = NSGraphicsContext.current?.cgContext else { return }
        // Each text is laid out once, and once drawn it is only the glyphs.
        let words = zip(parts, fonts).map { part, font in
            CTLineCreateWithAttributedString(NSAttributedString(string: part.text, attributes: [
                .font: font, .kern: part.style.tracking, Self.color: colors[part.isQuiet ? 1 : 0].cgColor,
            ]))
        }
        let widths = words.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }
        let width = widths.reduce(0, +) + spacing * CGFloat(max(0, words.count - 1))
        // Long readings shrink together.
        let scale = width > bounds.width ? bounds.width / width : 1
        shrink = scale
        let ascent = (fonts.first?.ascender ?? 0) + (fonts.first?.descender ?? 0)
        context.saveGState()
        context.translateBy(x: 0, y: bounds.height / 2 + ascent * scale / 2)
        context.scaleBy(x: scale, y: -scale)
        context.textMatrix = .identity
        var x = isTrailing ? max(0, bounds.width - width) : 0
        for (word, width) in zip(words, widths) {
            context.textPosition = CGPoint(x: x, y: 0)
            CTLineDraw(word, context)
            x += width + spacing
        }
        context.restoreGState()
    }
}

// MARK: - Words

enum ChartText {
    /// "35 s ago", "4 min ago", "3 h 10 m ago".
    static func ago(_ seconds: TimeInterval) -> String {
        let seconds = Int(max(0, seconds).rounded())
        if seconds < 60 { return "\(seconds) s ago" }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min ago" }
        return minutes % 60 == 0 ? "\(minutes / 60) h ago" : "\(minutes / 60) h \(minutes % 60) m ago"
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

extension Cutaway.Typography.Style {
    /// The same font for text that AppKit draws.
    var nsFont: NSFont {
        let weight: NSFont.Weight = self.weight == .regular ? .regular : self.weight == .medium ? .medium : .semibold
        let font = isTabular ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        guard design == .rounded, let rounded = font.fontDescriptor.withDesign(.rounded) else { return font }
        return NSFont(descriptor: rounded, size: size) ?? font
    }
}
