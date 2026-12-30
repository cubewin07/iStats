import SwiftUI
import iStatsCore

/// A reading drawn into one small image that a Core Animation layer shows (measured in 10.2, see `CoreMinutes`).
/// Equal readings draw nothing. Anything that changes the drawing, such as a pause or a low screen, belongs in `Reading`.
struct PictureLiveLayer<Reading: Hashable>: NSViewRepresentable {
    let reading: Reading
    /// The part of the picture that the image covers.
    let area: CGRect
    /// Draws with the picture's own coordinates.
    let draw: @MainActor (Reading, Painter) -> Void

    func makeNSView(context: Context) -> PictureLiveView { PictureLiveView() }

    func updateNSView(_ view: PictureLiveView, context: Context) {
        let isDark = context.environment.colorScheme == .dark
        view.show(.init(reading: AnyHashable(reading), area: area, isDark: isDark, scale: context.environment.displayScale)) { painter in
            painter.context.translateBy(x: -area.minX, y: -area.minY)
            draw(reading, painter)
        }
    }

}

final class PictureLiveView: NSView {
    struct Shown: Equatable {
        let reading: AnyHashable
        let area: CGRect
        let isDark: Bool
        let scale: CGFloat
    }

    private var shown: Shown?
    /// How often this layer changed. Tests watch it.
    private(set) var changeCount = 0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ next: Shown, draw: (Painter) -> Void) {
        guard next != shown else { return }
        shown = next
        changeCount += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contentsScale = next.scale
        layer?.contents = Painter.image(size: next.area.size, scale: next.scale, isDark: next.isDark, isOpaque: false, draw: draw)
        CATransaction.commit()
    }
}

extension Painter {
    /// Old readings step back while iStats is paused, by the same amount in every picture.
    func dimmed(if isPaused: Bool, _ draw: () -> Void) {
        guard isPaused else { return draw() }
        context.saveGState()
        context.setAlpha(CoreMinutes.pausedStrength(isDark: isDark))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

// MARK: - Gallery

#if DEBUG
extension PictureLiveView: CountedLiveLayer {}

extension GalleryText {
    /// The number and the sentences of `PictureHeadline`. The sentences begin where the number ends, so both are
    /// measured over the whole line.
    static func headline(hasReading: Bool) -> [GalleryText] {
        let sentences = CGRect(x: 82, y: 66, width: 318, height: 19)
        return [
            .init(name: "number", rect: CGRect(x: 20, y: 56, width: 190, height: 58), color: hasReading ? \.text : \.secondTextOnLight, isLarge: true),
            .init(name: "first sentence", rect: sentences, color: \.text),
            .init(name: "second sentence", rect: sentences.offsetBy(dx: 0, dy: 19), color: \.secondTextOnLight),
        ]
    }
}
#endif
