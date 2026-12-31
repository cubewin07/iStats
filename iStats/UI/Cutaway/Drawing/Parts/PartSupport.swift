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
        view.show(.init(reading: AnyHashable(reading), area: area, isDark: isDark, scale: context.environment.displayScale,
                        needs: context.environment.surfaceNeeds)) { painter in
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
        var needs = SurfaceNeeds()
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
        layer?.contents = Painter.image(size: next.area.size, scale: next.scale, isDark: next.isDark, isOpaque: false, needs: next.needs, draw: draw)
        CATransaction.commit()
    }
}

extension Painter {
    /// The numbers of `CoreMinutes.pausedStrength`, which belongs to a view and so to the main thread.
    static func pausedStrength(isDark: Bool) -> Double { isDark ? 0.36 : 0.34 }

    /// Old readings step back while iStats is paused, by the same amount in every picture.
    func dimmed(if isPaused: Bool, _ draw: () -> Void) {
        guard isPaused else { return draw() }
        context.saveGState()
        context.setAlpha(Self.pausedStrength(isDark: isDark))
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw()
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

// MARK: - Shared by Battery, Network and Disk

extension PictureStage {
    /// Whether there are readings to draw, old ones included.
    var showsReading: Bool { moment == .live || moment == .paused }
}

extension Cutaway.Typography.Style {
    /// Roughly how wide a text is, for the drawing around it.
    func width(of text: String) -> CGFloat {
        let weight: NSFont.Weight = self.weight == .regular ? .regular : self.weight == .medium ? .medium : .semibold
        var font = isTabular ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        if design == .rounded, let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: size) ?? font }
        return ((text as NSString).size(withAttributes: [.font: font]).width + tracking * CGFloat(text.count)).rounded(.up)
    }
}

/// The dot on a line at the moment pointed at.
struct ScrubDot: View {
    let color: Color
    let edge: Color
    let radius: CGFloat

    var body: some View {
        Circle().fill(color).overlay(Circle().stroke(edge, lineWidth: 2)).frame(width: 2 * radius, height: 2 * radius)
    }
}

/// The line icons of the boards (`lib.js`, `part4.js`), in a square of 24.
enum PartIcon {
    case plug, mac, down, up, cross
    // In `BoardIcons.swift`.
    case grid, cpu, memory, gpu, thermal, fan, network, disk, battery, bolt
    case pin, more, pause, play, gear, info, search, warn, check, unfold, macOS, everythingElse, copy, eject, folder
    case bell, menubar, plus

    func path(in rect: CGRect) -> CGPath {
        let path = CGMutablePath()
        func line(_ points: (CGFloat, CGFloat)...) { path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) }) }
        switch self {
        case .plug:
            line((9, 3), (9, 8))
            line((15, 3), (15, 8))
            path.move(to: CGPoint(x: 6.5, y: 11.5))
            path.addLine(to: CGPoint(x: 6.5, y: 8))
            path.addLine(to: CGPoint(x: 17.5, y: 8))
            path.addLine(to: CGPoint(x: 17.5, y: 11.5))
            path.addArc(center: CGPoint(x: 12, y: 11.5), radius: 5.5, startAngle: 0, endAngle: .pi, clockwise: false)
            path.closeSubpath()
            line((12, 17), (12, 21))
        case .mac:
            path.addPath(Painter.rounded(CGRect(x: 4.5, y: 5, width: 15, height: 10.5), 2))
            line((2.5, 18.8), (21.5, 18.8))
        case .down:
            line((12, 5), (12, 19))
            line((6, 13), (12, 19), (18, 13))
        case .up:
            line((12, 19), (12, 5))
            line((6, 11), (12, 5), (18, 11))
        case .cross:
            line((6.5, 6.5), (17.5, 17.5))
            line((17.5, 6.5), (6.5, 17.5))
        default:
            for mark in marks { path.addPath(mark.outline) }
        }
        var place = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 24, y: rect.height / 24)
        return path.copy(using: &place) ?? path
    }
}

extension CGMutablePath {
    /// The one curve of every chart, through points whose x rises.
    func addCurve(through points: [CGPoint]) {
        guard let first = points.first else { return }
        move(to: first)
        for segment in SmoothCurve.segments(points.map { .init(x: $0.x, y: $0.y) }) {
            addCurve(
                to: CGPoint(x: segment.end.x, y: segment.end.y), control1: CGPoint(x: segment.control1.x, y: segment.control1.y),
                control2: CGPoint(x: segment.control2.x, y: segment.control2.y))
        }
    }
}

// MARK: - Gallery

#if DEBUG
extension PictureLiveView: CountedLiveLayer {}

extension PictureStage {
    func with(_ moment: Moment) -> PictureStage {
        var stage = self
        stage.moment = moment
        return stage
    }

    /// As on a low screen, where the height is a whole number too.
    func low(_ scale: CGFloat) -> PictureStage {
        let low = (headline + (height - headline) * scale).rounded()
        return PictureStage(destination: destination, height: low, headline: headline, scale: (low - headline) / (height - headline))
    }
}

extension View {
    /// A low picture ends above the end of its board. The light of the panel goes on below it, as in the frame.
    func onPanelLight(_ stage: PictureStage, _ cache: PictureCache) -> some View {
        ZStack(alignment: .topLeading) {
            if stage.scale < 1 {
                LayeredPicture(art: PanelLightArt(destination: stage.destination), size: PanelLightArt.size, ground: .clear, cache: cache) { EmptyView() }
            }
            self
        }
    }
}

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

// Shared by Battery, Network and Disk

extension GalleryText {
    /// A text where the picture puts it, as wide as it is.
    static func written(
        _ name: String, _ text: String?, _ style: Cutaway.Typography.Style, in rect: CGRect, _ alignment: HorizontalAlignment = .leading,
        color: KeyPath<CutawayPalette.Skin, iStatsCore.RGBColor> = \.text, isLarge: Bool = false
    ) -> GalleryText? {
        guard let text, !text.isEmpty else { return nil }
        let width = min(rect.width, style.width(of: text) + 3)
        let x = alignment == .leading ? rect.minX - 1 : alignment == .trailing ? rect.maxX - width + 1 : rect.midX - width / 2
        return GalleryText(name: name, rect: CGRect(x: x, y: rect.minY, width: width, height: rect.height), color: color, isLarge: isLarge)
    }
}

extension View {
    /// Behind a low picture, which does not fill the gallery. In the panel the frame draws this light.
    @ViewBuilder
    func onPanelLight(_ stage: PictureStage, cache: PictureCache) -> some View {
        if stage.scale < 1 {
            LayeredPicture(art: PanelLightArt(destination: stage.destination), size: PanelLightArt.size, ground: .clear, cache: cache) {
                self.frame(width: PanelLightArt.size.width, height: PanelLightArt.size.height, alignment: .topLeading)
            }
        } else { self }
    }
}

/// The readings of the boards, at 14:32. All of them are invented.
enum BoardMoment {
    static let zone = TimeZone(secondsFromGMT: 0) ?? .current
    static let now = Date(timeIntervalSince1970: 1_798_588_800 + 14 * 3600 + 32 * 60)
    static func hour(_ hour: Double) -> Date { now.addingTimeInterval((hour - 14 - 32.0 / 60) * 3600) }

    /// A half screen, as low as the frame makes a picture.
    @MainActor static func low(_ destination: PanelDestination, scale: CGFloat = StageLayout.smallScale) -> PictureStage {
        let full = PictureStage.full(destination)
        return PictureStage(
            destination: destination, height: (full.headline + (full.height - full.headline) * scale).rounded(), headline: full.headline, scale: scale)
    }
}
#endif

extension Sequence {
    /// The parts of a Mac in the order of the eye: row by row from the top, each from the left. VoiceOver reads them in the order
    /// in which SwiftUI gets them.
    func inReadingOrder(_ rect: (Element) -> CGRect) -> [Element] {
        var rows: [[Element]] = [], top = -CGFloat.infinity
        for part in sorted(by: { (rect($0).minY, rect($0).minX) < (rect($1).minY, rect($1).minX) }) {
            // Parts beside each other seldom begin at exactly the same height.
            if rect(part).minY - top <= 16 { rows[rows.count - 1].append(part) } else {
                rows.append([part])
                top = rect(part).minY
            }
        }
        return rows.flatMap { $0.sorted { rect($0).minX < rect($1).minX } }
    }
}
