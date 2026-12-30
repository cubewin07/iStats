import SwiftUI
import iStatsCore

/// The heat inside the case, between the cold case and the parts.
struct HeatArt: Sendable, Equatable {
    /// With fewer readings a field would be made up. Only the parts that were measured get a colour then
    /// (`tasks/10.14-temperature-and-fans-panels.md`).
    static let fewestForAField = 3
    /// Bands close outside the case, and the softening needs what lies beyond its edge.
    private static let margin: CGFloat = 24

    let layout: MachineLayout
    let origin: CGPoint
    let scale: CGFloat
    /// One reading per part of this Mac.
    let celsius: [MetricSource: Double]

    init(_ machine: MachineDrawing, celsius: [MetricSource: Double]) {
        layout = machine.layout
        origin = machine.origin
        scale = machine.scale
        let parts = Set(machine.layout.parts.map(\.source))
        self.celsius = celsius.filter { parts.contains($0.key) && $0.value.isFinite }
    }

    /// The part of the picture that the image covers, in whole points.
    var area: CGRect {
        CGRect(x: origin.x, y: origin.y, width: layout.size.width * scale, height: layout.size.height * scale).integral
    }

    /// Transparent outside the case. Nil without a reading: the cold case below it is enough.
    func image(pixels: CGFloat, isDark: Bool) -> CGImage? {
        guard !celsius.isEmpty else { return nil }
        return Painter.image(size: area.size, scale: pixels, isDark: isDark, isOpaque: false) { painter in
            painter.context.translateBy(x: -area.minX, y: -area.minY)
            draw(painter)
        }
    }

    func draw(_ painter: Painter) {
        guard !celsius.isEmpty else { return }
        let size = layout.size, isDark = painter.isDark
        let contours = celsius.count < Self.fewestForAField ? nil : layout.heatField(celsius: celsius)?.contours()
        // One pixel per point is enough for something this soft.
        let wide = CGRect(origin: .zero, size: size).insetBy(dx: -Self.margin, dy: -Self.margin)
        let sharp = Painter.image(size: wide.size, scale: 1, isDark: isDark, isOpaque: true) { ground in
            ground.fill(CGPath(rect: CGRect(origin: .zero, size: wide.size), transform: nil), CutawayPalette.heat(celsius: 28, dark: isDark))
            ground.context.translateBy(x: -wide.minX, y: -wide.minY)
            if let contours {
                for band in contours.bands {
                    ground.fill(band.path, CutawayPalette.heat(celsius: band.celsius + HeatField.bandColorOffset, dark: isDark))
                }
            } else {
                for part in layout.parts {
                    guard let celsius = celsius[part.source] else { continue }
                    let panes = part.source == .battery && !layout.batteryCells.isEmpty ? layout.batteryCells : [part.pane]
                    for pane in panes {
                        ground.fill(Painter.rounded(pane.frame.insetBy(dx: -3, dy: -3), pane.radius + 3), CutawayPalette.heat(celsius: celsius, dark: isDark))
                    }
                }
            }
        }
        guard let sharp, let soft = Painter.softened(sharp) else { return }
        painter.context.saveGState()
        painter.context.translateBy(x: origin.x, y: origin.y)
        painter.context.scaleBy(x: scale, y: scale)
        painter.within(Painter.rounded(layout.outline.frame, layout.outline.radius)) {
            painter.draw(soft, in: wide)
            for line in contours?.lines ?? [] {
                painter.stroke(line.path, CutawayPalette.Machine(dark: isDark).heatLine, width: 0.6 / scale)
            }
        }
        painter.context.restoreGState()
    }
}

private extension HeatContour {
    var path: CGPath {
        let path = CGMutablePath()
        for ring in rings {
            path.addLines(between: ring)
            path.closeSubpath()
        }
        return path
    }
}

// MARK: - On screen

/// Shows the heat and calculates it off the main thread, only when a sensor moved enough to be seen.
struct HeatLayer: View {
    let art: HeatArt
    let isPaused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @StateObject private var keeper = HeatKeeper()

    var body: some View {
        let request = HeatKeeper.Request(art: art, isDark: colorScheme == .dark, pixels: displayScale)
        HeatImage(image: keeper.image, scale: displayScale, isWaiting: keeper.isWaiting(for: request))
            // Old readings step back over the cold case.
            .opacity(isPaused ? Painter.pausedStrength(isDark: colorScheme == .dark) : 1)
            .place(art.area)
            .onAppear { keeper.show(request) }
            .onChange(of: request) { keeper.show($0) }
            .accessibilityHidden(true)
    }
}

@MainActor
final class HeatKeeper: ObservableObject {
    struct Request: Equatable, Sendable {
        let art: HeatArt
        let isDark: Bool
        let pixels: CGFloat
    }

    /// `CGImage` cannot change once made, so it is safe to pass between threads.
    private struct Drawn: @unchecked Sendable { let image: CGImage? }

    @Published private(set) var image: CGImage?
    /// How often the heat was calculated. Tests watch it.
    private(set) var drawCount = 0
    /// The readings behind the picture on screen, or behind the one that is being drawn.
    private var drawn: Request?
    private var isDrawing = false
    private var drawing: Task<Void, Never>?

    func needsDrawing(_ next: Request) -> Bool {
        guard let drawn else { return true }
        let isSamePlace = drawn.isDark == next.isDark && drawn.pixels == next.pixels && drawn.art.layout.family == next.art.layout.family
            && drawn.art.origin == next.art.origin && drawn.art.scale == next.art.scale
        return !isSamePlace || HeatField.needsUpdate(drawn: drawn.art.celsius, now: next.art.celsius)
    }

    func isWaiting(for next: Request) -> Bool { isDrawing || needsDrawing(next) }

    func show(_ next: Request) {
        guard needsDrawing(next) else { return }
        drawing?.cancel()
        drawn = next
        drawCount += 1
        isDrawing = true
        drawing = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Drawn(image: next.art.image(pixels: next.pixels, isDark: next.isDark))
            }.value
            // A newer reading replaced this one.
            guard let self, !Task.isCancelled else { return }
            isDrawing = false
            image = result.image
            if image == nil { objectWillChange.send() }
        }
    }
}

/// Hands the finished image to the display system, which draws nothing until the next one.
struct HeatImage: NSViewRepresentable {
    let image: CGImage?
    let scale: CGFloat
    let isWaiting: Bool

    func makeNSView(context: Context) -> HeatImageView { HeatImageView() }
    func updateNSView(_ view: HeatImageView, context: Context) {
        view.isWaiting = isWaiting
        view.show(image, scale: scale)
    }
}

final class HeatImageView: NSView {
    private(set) var changeCount = 0
    var isWaiting = true
    private var image: CGImage?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Not used on screen, only for a view that is drawn into a bitmap.
    override func draw(_ dirtyRect: NSRect) {
        guard let image else { return }
        NSGraphicsContext.current?.cgContext.draw(image, in: bounds)
    }

    func show(_ next: CGImage?, scale: CGFloat) {
        guard next !== image else { return }
        image = next
        changeCount += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = next
        layer?.contentsScale = scale
        CATransaction.commit()
    }
}

#if DEBUG
extension HeatImageView: CountedLiveLayer {}
#endif
