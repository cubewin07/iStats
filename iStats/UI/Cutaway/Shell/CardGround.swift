import SwiftUI
import iStatsCore

/// The frosted card behind the parts of the frame: fill, lit edge, and in light mode the soft shadow. It is one small
/// image that Core Animation stretches between the corners, so no shadow is worked out while the panel is open.
struct CardGround: View {
    let destination: PanelDestination
    let radius: CGFloat

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        StretchedCard(destination: destination, radius: radius)
            .padding(-CardImage.margin)
            .overlay {
                // Increase Contrast: a card must not depend on its faint edge.
                if contrast == .increased {
                    RoundedRectangle(cornerRadius: radius, style: .circular)
                        .strokeBorder(Cutaway.colors(for: destination).secondTextOnLight, lineWidth: 1)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Selected segments and other raised shapes: a fill with the lit edge, and no shadow.
struct LitShape<Outline: InsettableShape>: View {
    let outline: Outline
    let fill: Color
    let top: Color
    let ring: Color

    var body: some View {
        outline.fill(fill)
            .overlay(outline.strokeBorder(ring, lineWidth: 1))
            .overlay(TopEdge(outline: outline).fill(top))
    }

    private struct TopEdge: Shape {
        let outline: Outline
        func path(in rect: CGRect) -> Path {
            let path = outline.path(in: rect).cgPath
            return Path(path.subtracting(outline.path(in: rect.offsetBy(dx: 0, dy: 1)).cgPath))
        }
    }
}

/// The images of `CardGround`. One stays as long as a card on screen uses it.
@MainActor
final class CardImage {
    /// Around the card, for the shadow.
    static let margin: CGFloat = 50
    /// From the edge of the card to where nothing changes any more.
    private static let corner: CGFloat = 56

    struct Key: Hashable {
        let destination: PanelDestination
        let radius: CGFloat
        /// Nil for a card that is high enough to be stretched in height too.
        let height: CGFloat?
        let isDark: Bool
        let scale: CGFloat
    }

    private struct Weak { weak var image: CardImage? }
    private static var kept: [Key: Weak] = [:]

    let image: CGImage?
    /// The part to stretch, as shares of the image.
    let center: CGRect

    static func image(_ key: Key) -> CardImage {
        if let image = kept[key]?.image { return image }
        let image = CardImage(key)
        kept = kept.filter { $0.value.image != nil }
        kept[key] = Weak(image: image)
        return image
    }

    static func fixedHeight(_ height: CGFloat) -> CGFloat? { height < corner * 2 + 2 ? height : nil }

    private init(_ key: Key) {
        let card = CGSize(width: Self.corner * 2 + 2, height: key.height ?? Self.corner * 2 + 2)
        let size = CGSize(width: card.width + Self.margin * 2, height: card.height + Self.margin * 2)
        image = Self.draw(key, size: size)
        let edge = Self.margin + Self.corner
        center = key.height == nil
            ? CGRect(x: edge / size.width, y: edge / size.height, width: 2 / size.width, height: 2 / size.height)
            : CGRect(x: edge / size.width, y: 0, width: 2 / size.width, height: 1)
    }

    static func draw(_ key: Key, size: CGSize) -> CGImage? {
        Painter.image(size: size, scale: key.scale, isDark: key.isDark, isOpaque: false) {
            $0.card(CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin), radius: key.radius, of: key.destination)
        }
    }
}

private struct StretchedCard: NSViewRepresentable {
    let destination: PanelDestination
    let radius: CGFloat

    func makeNSView(context: Context) -> CardView { CardView() }
    func updateNSView(_ view: CardView, context: Context) {
        view.show(destination, radius: radius, isDark: context.environment.colorScheme == .dark, scale: context.environment.displayScale)
    }

    final class CardView: NSView {
        private var wanted: (destination: PanelDestination, radius: CGFloat, isDark: Bool, scale: CGFloat)?
        private var key: CardImage.Key?
        private var kept: CardImage?

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); refresh() }

        func show(_ destination: PanelDestination, radius: CGFloat, isDark: Bool, scale: CGFloat) {
            wanted = (destination, radius, isDark, scale)
            refresh()
        }

        private func refresh() {
            let height = bounds.height - CardImage.margin * 2
            guard let wanted, height > 0 else { return }
            let next = CardImage.Key(
                destination: wanted.destination, radius: wanted.radius, height: CardImage.fixedHeight(height), isDark: wanted.isDark,
                scale: wanted.scale)
            guard next != key else { return }
            key = next
            let card = CardImage.image(next)
            kept = card
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer?.contentsScale = next.scale
            layer?.contentsCenter = card.center
            layer?.contents = card.image
            CATransaction.commit()
        }

        /// Not used on screen, where the layer holds the image. Only for a view that is drawn into a bitmap.
        override func draw(_ dirtyRect: NSRect) {
            guard let key, let image = CardImage.draw(key, size: bounds.size) else { return }
            NSGraphicsContext.current?.cgContext.draw(image, in: bounds)
        }
    }
}
