import AppKit
import SwiftUI
import iStatsCore

/// The move between Overview and a panel (design.md §2): the part that was clicked grows into the panel, and going
/// back lets the panel shrink into its part. It takes 0.35 s, once.
///
/// Core Animation moves pictures that exist already: the panel that leaves as one still image, the one that comes as
/// the layer it has anyway. Nothing is drawn while they move.
@MainActor
final class PanelMove {
    /// A part of the opened Mac, counted from the upper left corner of the panel.
    struct Part: Equatable {
        let rect: CGRect
        let radius: CGFloat
    }

    enum Way: Equatable {
        case into(Part)
        case backTo(Part)

        var part: Part {
            switch self {
            case .into(let part), .backTo(let part): return part
            }
        }
    }

    static let seconds = 0.35
    private static let key = "panelMove"

    /// The panel that leaves. Never more than one, whatever is clicked meanwhile.
    private(set) var still: KeptImageView?
    private let content: NSView
    private var count = 0

    /// - Parameter content: The view that shows the panels, one after the other.
    init(content: NSView) { self.content = content }

    /// Call it before the content changes: it keeps a picture of the panel that leaves.
    /// - Returns: False if there is nothing to move. Then the change is plain.
    func begin(_ way: Way) -> Bool {
        end()
        let bounds = content.bounds
        guard let parent = content.superview, content.wantsLayer, bounds.width > 0, way.part.rect.width > 0, way.part.rect.height > 0,
              let bitmap = content.bitmapImageRepForCachingDisplay(in: bounds) else { return false }
        content.cacheDisplay(in: bounds, to: bitmap)
        guard let image = bitmap.cgImage else { return false }
        let still = KeptImageView()
        still.frame = content.frame
        still.autoresizingMask = [.width, .minYMargin]
        still.setAccessibilityElement(false)
        still.show(image, scale: CGFloat(bitmap.pixelsWide) / bounds.width)
        still.layer?.contentsGravity = .topLeft
        if case .into = way { parent.addSubview(still, positioned: .below, relativeTo: content) } else { parent.addSubview(still, positioned: .above, relativeTo: content) }
        self.still = still
        count += 1
        let current = count
        let moving: NSView = if case .into = way { content } else { still }
        guard let layer = moving.layer else { end(); return false }

        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.count == current { self.end() }
            }
        }
        let isBack = if case .backTo = way { true } else { false }
        let small = Self.transform(into: way.part.rect, size: bounds.size, isParentFlipped: parent.isFlipped)
        let move = Self.animation("transform", from: small, to: CATransform3DIdentity, isBack: isBack)
        layer.add(move, forKey: Self.key)

        let mask = CAShapeLayer()
        mask.frame = CGRect(origin: .zero, size: bounds.size)
        let paths = Self.masks(of: way.part, size: bounds.size, isFlipped: moving.isFlipped)
        mask.path = paths.large
        mask.add(Self.animation("path", from: paths.small, to: paths.large, isBack: isBack), forKey: Self.key)
        layer.mask = mask

        // The part and the panel do not look alike, so one shows through the other at the small end.
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = isBack ? [1, 1, 0] : [0, 1, 1]
        fade.keyTimes = isBack ? [0, 0.45, 1] : [0, 0.4, 1]
        fade.duration = Self.seconds
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = !isBack
        layer.add(fade, forKey: Self.key + "Fade")
        CATransaction.commit()
        return true
    }

    /// Also in the middle of a move: then the new panel is there at once.
    func end() {
        count += 1
        still?.removeFromSuperview()
        still = nil
        for key in [Self.key, Self.key + "Fade"] { content.layer?.removeAnimation(forKey: key) }
        if content.layer?.mask != nil { content.layer?.mask = nil }
    }

    var contentForTesting: NSView { content }

    // MARK: - Geometry

    /// The panel at the size of the part: as wide, with its own proportions. A layer is moved in the measures of its
    /// parent, and masked in its own: each may count from the top or from the bottom.
    static func transform(into part: CGRect, size: CGSize, isParentFlipped: Bool) -> CATransform3D {
        let scale = part.width / size.width
        let y = isParentFlipped ? part.minY : size.height - part.minY - size.height * scale
        return CATransform3DScale(CATransform3DMakeTranslation(part.minX, y, 0), scale, scale, 1)
    }

    /// What can be seen of the panel, in its own measures: only as much as the part shows, and then all of it.
    static func masks(of part: Part, size: CGSize, isFlipped: Bool) -> (small: CGPath, large: CGPath) {
        let scale = part.rect.width / size.width, height = min(size.height, part.rect.height / scale)
        func path(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
            let radius = min(radius, rect.width / 2, rect.height / 2)
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        return (
            path(CGRect(x: 0, y: isFlipped ? 0 : size.height - height, width: size.width, height: height), part.radius / scale),
            path(CGRect(origin: .zero, size: size), Cutaway.Radius.panel))
    }

    private static func animation(_ path: String, from small: Any, to large: Any, isBack: Bool) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: path)
        animation.fromValue = isBack ? large : small
        animation.toValue = isBack ? small : large
        animation.duration = seconds
        animation.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1)
        // The picture that shrinks is taken away at the end. Until then it must not jump back.
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = !isBack
        return animation
    }
}
