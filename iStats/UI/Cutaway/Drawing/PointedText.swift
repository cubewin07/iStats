import Combine
import SwiftUI
import iStatsCore

/// Texts of a picture that follow the pointer, each at its place on the board.
///
/// AppKit draws them for the reason given at `ChartNumbers`: each change of a SwiftUI view updates the whole panel.
/// VoiceOver does not find them, so the picture says the same.
struct PointedText: NSViewRepresentable {
    struct Item: Equatable {
        enum Side { case left, middle, right }

        let text: String
        let style: Cutaway.Typography.Style
        var isQuiet = false
        /// Its line is in the middle of this height.
        let place: CGRect
        var side = Side.left
        /// Stands on the line of another text.
        var baseline: CGFloat?
    }

    let destination: PanelDestination
    /// For the moment under the pointer, or nil without one.
    let items: (TimeInterval?) -> [Item]
    let scrub: ChartScrub

    func makeNSView(context: Context) -> PointedTextView { PointedTextView() }
    func updateNSView(_ view: PointedTextView, context: Context) {
        let skin = CutawayPalette.Skin(for: destination, dark: context.environment.colorScheme == .dark)
        view.follow(scrub, text: skin.text, quiet: skin.secondTextOnLight, items: items)
    }

    @MainActor static func width(_ text: String, _ style: Cutaway.Typography.Style) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: style.nsFont, .kern: style.tracking]).size().width
    }

    /// Where SwiftUI puts the line of a text that is centred in `place`.
    @MainActor static func baseline(of style: Cutaway.Typography.Style, in place: CGRect) -> CGFloat {
        let font = style.nsFont, height = (font.ascender - font.descender + font.leading).rounded(.up)
        return ((place.midY - height / 2 + font.ascender) * 2).rounded() / 2
    }
}

final class PointedTextView: NSView {
    private(set) var items: [PointedText.Item] = []
    private var makeItems: (TimeInterval?) -> [PointedText.Item] = { _ in [] }
    private var colors: [iStatsCore.RGBColor] = []
    private weak var scrub: ChartScrub?
    private var following: AnyCancellable?
    private static let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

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

    func follow(
        _ scrub: ChartScrub, text: iStatsCore.RGBColor, quiet: iStatsCore.RGBColor, items: @escaping (TimeInterval?) -> [PointedText.Item]
    ) {
        makeItems = items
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
        let next = makeItems(model.moment)
        guard next != items else { return }
        // Only where a text changed: the picture is large.
        for (old, new) in zip(items, next) where old != new {
            setNeedsDisplay(area(old))
            setNeedsDisplay(area(new))
        }
        if next.count != items.count { needsDisplay = true }
        items = next
    }

    /// The whole height of its line, and of its side as much as the text may take.
    private func area(_ item: PointedText.Item) -> CGRect {
        CGRect(x: 0, y: item.place.minY - 8, width: bounds.width, height: item.place.height + 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard colors.count == 2, let context = NSGraphicsContext.current?.cgContext else { return }
        for item in items where area(item).intersects(dirtyRect) {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: item.text, attributes: [
                .font: item.style.nsFont, .kern: item.style.tracking, Self.color: colors[item.isQuiet ? 1 : 0].cgColor,
            ]))
            let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            let x: CGFloat
            switch item.side {
            case .left: x = item.place.minX
            case .middle: x = item.place.midX - width / 2
            case .right: x = item.place.maxX - width
            }
            context.saveGState()
            context.translateBy(x: x, y: item.baseline ?? PointedText.baseline(of: item.style, in: item.place))
            context.scaleBy(x: 1, y: -1)
            context.textMatrix = .identity
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}
