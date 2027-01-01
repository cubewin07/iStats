import Accelerate
import AppKit
import SwiftUI
import iStatsCore

/// Light, frosted cards, tinted parts, grain and glow in one place (design.md §1 and §4). The only file in the
/// drawing folder that makes gradients and shadows. Everything here is drawn once into a kept image; at run time
/// there is no blur and no shadow.
struct Painter {
    let context: CGContext
    let size: CGSize
    let scale: CGFloat
    let isDark: Bool
    var needs = SurfaceNeeds()

    /// Draws into a new image. The origin is the top left and one unit is one point.
    static func image(
        size: CGSize, scale: CGFloat, isDark: Bool, isOpaque: Bool, needs: SurfaceNeeds = SurfaceNeeds(), draw: (Painter) -> Void
    ) -> CGImage? {
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        let alpha: CGImageAlphaInfo = isOpaque ? .noneSkipFirst : .premultipliedFirst
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        draw(Painter(context: context, size: size, scale: scale, isDark: isDark, needs: needs))
        return context.makeImage()
    }

    // MARK: - Light

    /// The soft light of a category over the whole picture, with a grain that hides the steps of 8-bit colour.
    func light(of destination: PanelDestination, height: CGFloat? = nil) {
        let area = CGSize(width: size.width, height: height ?? size.height)
        context.setFillColor(CutawayPalette.light(for: destination, dark: isDark).base.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        for glow in CutawayPalette.glows(for: destination, dark: isDark).reversed() {
            guard let gradient = Self.gradient([(0, glow.color), (1, glow.color.withAlpha(0))]) else { continue }
            context.saveGState()
            context.translateBy(x: area.width * glow.centerX, y: area.height * glow.centerY)
            context.scaleBy(x: area.width * glow.radiusX, y: area.height * glow.radiusY)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            context.restoreGState()
        }
        grain()
    }

    private func grain() {
        guard let tile = Self.grainTile else { return }
        context.saveGState()
        context.interpolationQuality = .none
        let side = CGFloat(tile.width) / scale
        context.draw(tile, in: CGRect(x: 0, y: 0, width: side, height: side), byTiling: true)
        context.restoreGState()
    }

    /// Black and white specks of at most 2% strength, the same in every picture.
    private static let grainTile: CGImage? = {
        let side = 128
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for index in 0..<(side * side) {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            let alpha = UInt8(state >> 32 & 0xFF) % 5
            let value = state >> 60 & 1 == 1 ? alpha : 0 // premultiplied
            for channel in 0..<3 { pixels[index * 4 + channel] = value }
            pixels[index * 4 + 3] = alpha
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }()

    // MARK: - Materials

    /// A frosted card: a translucent fill with a lit edge, and a soft shadow in light mode.
    func card(_ rect: CGRect, radius: CGFloat, of destination: PanelDestination) {
        let skin = CutawayPalette.Skin(for: destination, dark: isDark)
        shadow(under: rect, radius: radius, drop: 14, blur: 34, inset: 18, color: skin.cardShadow)
        context.addPath(Self.rounded(rect, radius))
        context.setFillColor(cardFill(skin).cgColor)
        context.fillPath()
        edge(rect, radius: radius, top: skin.cardEdgeTop, ring: cardRing(skin))
    }

    private func cardFill(_ skin: CutawayPalette.Skin) -> iStatsCore.RGBColor { needs.isSolid ? skin.solidCard : skin.card }
    private func cardRing(_ skin: CutawayPalette.Skin) -> iStatsCore.RGBColor { needs.hasStrongEdges ? skin.secondTextOnLight : skin.cardEdgeRing }

    /// A part in its own colour, lit from the upper left.
    func tintedPart(_ rect: CGRect, radius: CGFloat, tint: CutawayPalette.PartTint) {
        shadow(under: rect, radius: radius, drop: 12, blur: 24, inset: 16, color: tint.shadow)
        // These parts lie on the opened Mac, whose card is that of Overview.
        let skin = CutawayPalette.Skin(for: .overview, dark: isDark)
        if needs.isSolid { fill(Self.rounded(rect, radius), skin.solidCard) }
        context.saveGState()
        context.addPath(Self.rounded(rect, radius))
        context.clip()
        if let gradient = Self.gradient([(0, tint.from), (1, tint.to)]) {
            // 162 degrees, as in `glass` of `fin.js`.
            let direction = CGVector(dx: sin(162 * CGFloat.pi / 180), dy: -cos(162 * CGFloat.pi / 180))
            let half = (abs(rect.width * direction.dx) + abs(rect.height * direction.dy)) / 2
            context.drawLinearGradient(
                gradient,
                start: CGPoint(x: rect.midX - direction.dx * half, y: rect.midY - direction.dy * half),
                end: CGPoint(x: rect.midX + direction.dx * half, y: rect.midY + direction.dy * half),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }
        context.restoreGState()
        edge(rect, radius: radius, top: tint.edgeTop, ring: needs.hasStrongEdges ? skin.secondTextOnLight : tint.edgeRing)
    }

    /// A clear cell inside a card.
    func cell(_ rect: CGRect, radius: CGFloat, color: iStatsCore.RGBColor) {
        context.addPath(Self.rounded(rect, radius))
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    /// The light an edge catches: a 1 pt line along the top inside a 1 pt ring.
    private func edge(_ rect: CGRect, radius: CGFloat, top: iStatsCore.RGBColor, ring: iStatsCore.RGBColor) {
        let outline = Self.rounded(rect, radius)
        if ring.alpha > 0 {
            context.addPath(outline)
            context.addPath(Self.rounded(rect.insetBy(dx: 1, dy: 1), radius - 1))
            context.setFillColor(ring.cgColor)
            context.fillPath(using: .evenOdd)
        }
        if top.alpha > 0 {
            context.saveGState()
            context.addPath(outline)
            context.clip()
            context.addRect(rect.insetBy(dx: -2, dy: -2))
            context.addPath(Self.rounded(rect.offsetBy(dx: 0, dy: 1), radius))
            context.setFillColor(top.cgColor)
            context.fillPath(using: .evenOdd)
            context.restoreGState()
        }
    }

    /// Only outside the card, so that it does not darken the translucent fill.
    private func shadow(under rect: CGRect, radius: CGFloat, drop: CGFloat, blur: CGFloat, inset: CGFloat, color: iStatsCore.RGBColor) {
        // Like in the boards, a shadow that would shrink to nothing is left out.
        guard color.alpha > 0, min(rect.width, rect.height) > 2 * inset else { return }
        context.saveGState()
        context.addRect(rect.insetBy(dx: -100, dy: -100))
        context.addPath(Self.rounded(rect, radius))
        context.clip(using: .evenOdd)
        // The shape itself is drawn far outside the picture. Shadow offsets are in pixels and point up.
        let away = size.width + rect.width + 200
        context.setShadow(
            offset: CGSize(width: away * scale, height: -drop * scale), blur: blur * scale, color: color.cgColor)
        context.addPath(Self.rounded(rect.insetBy(dx: inset, dy: inset).offsetBy(dx: -away, dy: 0), max(0, radius - inset)))
        context.setFillColor(color.withAlpha(1).cgColor)
        context.fillPath()
        context.restoreGState()
    }

    // MARK: - Lines

    /// A line with its own light: nine wider, fainter strokes below it (`glow` in `fin.js`).
    func glowingLine(_ path: CGPath, color: iStatsCore.RGBColor, width: CGFloat = 2, spread: CGFloat = 7, strength: CGFloat = 0.2) {
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for stroke in Finish.glowStrokes(width: width, spread: spread, strength: strength) {
            context.addPath(path)
            context.setStrokeColor(color.withAlpha(stroke.opacity).cgColor)
            context.setLineWidth(stroke.width)
            context.strokePath()
        }
        context.addPath(path)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.strokePath()
        context.restoreGState()
    }

    /// A line that takes the colour of the temperature below it. `celsius` runs from the left to the right of `xRange`.
    func heatLine(_ path: CGPath, width: CGFloat, celsius: ClosedRange<Double>, xRange: ClosedRange<CGFloat>, glow: Bool = false) {
        let span = celsius.upperBound - celsius.lowerBound
        guard span > 0 else { return }
        let inside = CutawayPalette.heatStops(dark: isDark).filter { celsius.contains($0.celsius) }
            .map { (($0.celsius - celsius.lowerBound) / span, $0.color) }
        let ends = [celsius.lowerBound, celsius.upperBound].map { CutawayPalette.heat(celsius: $0, dark: isDark) }
        let stops = [(0, ends[0])] + inside + [(1, ends[1])]
        let strokes = (glow ? Finish.glowStrokes(width: width) : []) + [Finish.Stroke(width: width, opacity: 1)]
        for stroke in strokes {
            guard let gradient = Self.gradient(stops.map { ($0.0, $0.1.withAlpha(stroke.opacity)) }) else { return }
            context.saveGState()
            context.addPath(path.copy(strokingWithWidth: stroke.width, lineCap: .round, lineJoin: .round, miterLimit: 10))
            context.clip()
            context.drawLinearGradient(
                gradient, start: CGPoint(x: xRange.lowerBound, y: 0), end: CGPoint(x: xRange.upperBound, y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
            context.restoreGState()
        }
    }

    // MARK: - Helpers

    static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        let radius = max(0, min(radius, rect.width / 2, rect.height / 2))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    static func gradient(_ stops: [(Double, iStatsCore.RGBColor)]) -> CGGradient? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGGradient(colorsSpace: space, colors: stops.map(\.1.cgColor) as CFArray, locations: stops.map { CGFloat($0.0) })
    }
}

// MARK: - Battery, Network and Disk pictures (10.3c)

extension Painter {
    typealias Stop = CutawayPalette.Stop

    /// A card that may be too low for the shadow. Like in the boards, a shadow that would shrink to nothing is left out.
    func frosted(_ rect: CGRect, radius: CGFloat, of destination: PanelDestination) {
        guard min(rect.width, rect.height) <= 36 else { return card(rect, radius: radius, of: destination) }
        let skin = CutawayPalette.Skin(for: destination, dark: isDark)
        fill(Self.rounded(rect, radius), cardFill(skin))
        edge(rect, radius: radius, top: skin.cardEdgeTop, ring: cardRing(skin))
    }

    func fill(_ path: CGPath, _ color: iStatsCore.RGBColor) {
        context.addPath(path)
        context.setFillColor(color.cgColor)
        context.fillPath()
    }

    /// Filled from `start` to `end`, and beyond them with the first and last colour.
    func fill(_ path: CGPath, _ stops: [Stop], from start: CGPoint, to end: CGPoint) {
        guard let gradient = Self.gradient(stops.map { ($0.position, $0.color) }) else { return }
        within(path) {
            context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    /// From the top of the shape to its bottom (`vg` in `fin.js`).
    func fillDown(_ path: CGPath, _ stops: [Stop]) {
        let box = path.boundingBoxOfPath
        guard !box.isNull, box.height > 0 else { return }
        fill(path, stops, from: CGPoint(x: 0, y: box.minY), to: CGPoint(x: 0, y: box.maxY))
    }

    /// An angle as in the boards: 0 points up, 90 to the right.
    func fill(_ path: CGPath, _ stops: [Stop], in rect: CGRect, degrees: CGFloat) {
        let direction = CGVector(dx: sin(degrees * .pi / 180), dy: -cos(degrees * .pi / 180))
        let half = (abs(rect.width * direction.dx) + abs(rect.height * direction.dy)) / 2
        fill(path, stops,
             from: CGPoint(x: rect.midX - direction.dx * half, y: rect.midY - direction.dy * half),
             to: CGPoint(x: rect.midX + direction.dx * half, y: rect.midY + direction.dy * half))
    }

    func fill(_ path: CGPath, _ stops: [Stop], center: CGPoint, radius: CGFloat) {
        guard let gradient = Self.gradient(stops.map { ($0.position, $0.color) }) else { return }
        within(path) {
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [.drawsAfterEndLocation])
        }
    }

    /// Draws nothing inside an empty shape. Clipping to one would not limit a gradient at all.
    func within(_ path: CGPath, draw: () -> Void) {
        guard !path.isEmpty, !path.boundingBoxOfPath.isEmpty else { return }
        context.saveGState()
        context.addPath(path)
        context.clip()
        draw()
        context.restoreGState()
    }

    func stroke(_ path: CGPath, _ color: iStatsCore.RGBColor, width: CGFloat, dash: [CGFloat] = [], cap: CGLineCap = .butt) {
        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(cap)
        context.setLineJoin(.round)
        if !dash.isEmpty { context.setLineDash(phase: 0, lengths: dash) }
        context.strokePath()
        context.restoreGState()
    }

    /// A line whose light has another colour than the line (`top` of `glow` in `fin.js`).
    func glowingLine(_ path: CGPath, color: iStatsCore.RGBColor, glow: iStatsCore.RGBColor, width: CGFloat, spread: CGFloat, strength: CGFloat) {
        for stroke in Finish.glowStrokes(width: width, spread: spread, strength: strength) {
            self.stroke(path, glow.withAlpha(stroke.opacity), width: stroke.width, cap: .round)
        }
        stroke(path, color, width: width, cap: .round)
    }

    /// Diagonal stripes, 2 of every 6 points (`repeating-linear-gradient(135deg, …)` in `part3.js`).
    func stripes(_ rect: CGRect, radius: CGFloat, color: iStatsCore.RGBColor) {
        // Counted along the diagonal from the upper left corner of the square around the centre line.
        let step = 6 * 2.0.squareRoot(), reach = (rect.width + rect.height) / 2
        let lines = CGMutablePath()
        var sum = rect.midX + rect.midY - reach + 2.0.squareRoot()
        while sum < rect.midX + rect.midY + reach + step {
            lines.move(to: CGPoint(x: sum - rect.minY + 4, y: rect.minY - 4))
            lines.addLine(to: CGPoint(x: sum - rect.maxY - 4, y: rect.maxY + 4))
            sum += step
        }
        within(Self.rounded(rect, radius)) { stroke(lines, color, width: 2) }
    }

    /// The outline of a part in one colour, 1 pt inside its edge.
    func ring(_ outline: CGPath, inside inner: CGPath, color: iStatsCore.RGBColor) {
        context.addPath(outline)
        context.addPath(inner)
        context.setFillColor(color.cgColor)
        context.fillPath(using: .evenOdd)
    }

    /// Takes everything drawn so far away at `x` and lets it come back towards `end` (`mask-image` in `part3.js`).
    func fadeIn(from x: CGFloat, to end: CGFloat) {
        let black = PaletteContrast.black
        guard let gradient = Self.gradient([(0, black.withAlpha(0)), (1, black)]) else { return }
        context.saveGState()
        context.setBlendMode(.destinationIn)
        context.drawLinearGradient(gradient, start: CGPoint(x: x, y: 0), end: CGPoint(x: end, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    /// A rectangle with its own radius at each corner.
    static func rounded(_ rect: CGRect, topLeft: CGFloat, topRight: CGFloat, bottomRight: CGFloat, bottomLeft: CGFloat) -> CGPath {
        let most = min(rect.width, rect.height) / 2
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.midX, y: rect.minY), radius: min(topLeft, most))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.midY), radius: min(topRight, most))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: min(bottomRight, most))
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.midY), radius: min(bottomLeft, most))
        path.closeSubpath()
        return path
    }
}

/// The parts of the finish that the live layer needs too.
enum Finish {
    struct Stroke: Equatable, Sendable {
        let width: CGFloat
        let opacity: Double
    }

    /// Widest and faintest first.
    static func glowStrokes(width: CGFloat = 2, spread: CGFloat = 7, strength: CGFloat = 0.2, count: Int = 9) -> [Stroke] {
        (1...max(1, count)).map { step in
            let share = CGFloat(step) / CGFloat(count)
            return Stroke(
                width: width + spread * 0.9 * 2.3 * (1 - share) + 0.6,
                // The light adds up over the strokes, so fewer of them are each stronger.
                opacity: strength * 0.8 * 0.2 * share * 9 / CGFloat(count)
            )
        }
    }

    /// Stronger for a busier core (`opacity` in `part1.js`).
    static func coreStrength(percent: Double) -> Double { 0.35 + min(1, max(0, percent) / 55) * 0.6 }

    /// What must lie on `below` so that both together look like `target`. Both are white with some alpha.
    static func whiteOver(_ below: iStatsCore.RGBColor, toLookLike target: iStatsCore.RGBColor) -> iStatsCore.RGBColor {
        target.withAlpha(below.alpha < 1 ? 1 - (1 - target.alpha) / (1 - below.alpha) : 0)
    }
}

extension iStatsCore.RGBColor {
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
}

extension Color {
    init(_ color: iStatsCore.RGBColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

// MARK: - Helpers for the parts (task 10.3)

extension Painter {
    /// Many cells in one colour that changes from `top` to `bottom`, both counted from the top of the picture.
    func cells(_ path: CGPath, stops: [(position: Double, color: iStatsCore.RGBColor)], top: CGFloat, bottom: CGFloat) {
        guard !path.isEmpty, let gradient = Self.gradient(stops.map { ($0.position, $0.color) }) else { return }
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }

    /// Edges on whole pixels of this display.
    func snapped(_ rect: CGRect) -> CGRect {
        func snap(_ value: CGFloat) -> CGFloat { (value * scale + 1e-6).rounded() / scale }
        let x = snap(rect.minX), y = snap(rect.minY)
        return CGRect(x: x, y: y, width: snap(rect.maxX) - x, height: snap(rect.maxY) - y)
    }
}

// MARK: - The opened Mac (10.3d)

extension Painter {
    /// A blurred shape in one colour (`feGaussianBlur` in `machine.js`). `sigma` is in the units of the shape.
    func softShape(_ path: CGPath, color: iStatsCore.RGBColor, sigma: CGFloat) {
        let box = path.boundingBoxOfPath
        guard !box.isNull, color.alpha > 0 else { return }
        // Only the shadow is seen: the shape itself lies far outside. Shadows ignore the scale of the context.
        let pixels = abs(context.ctm.a), away = size.width * scale / pixels + box.width + 200
        context.saveGState()
        context.setShadow(offset: CGSize(width: away * pixels, height: 0), blur: 2 * sigma * pixels, color: color.cgColor)
        var place = CGAffineTransform(translationX: -away, y: 0)
        context.addPath(path.copy(using: &place) ?? path)
        context.setFillColor(color.withAlpha(1).cgColor)
        context.fillPath()
        context.restoreGState()
    }

    /// A gradient whose ends are shares of the shape's own box, stretched with it as in SVG.
    func fill(_ path: CGPath, _ stops: [Stop], across box: CGRect, from start: CGPoint, to end: CGPoint) {
        guard !box.isEmpty, let gradient = Self.gradient(stops.map { ($0.position, $0.color) }) else { return }
        within(path) {
            context.translateBy(x: box.minX, y: box.minY)
            context.scaleBy(x: box.width, y: box.height)
            context.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    /// A pane with a fine line on its inner edge.
    func pane(_ rect: CGRect, radius: CGFloat, fill color: iStatsCore.RGBColor, edge: iStatsCore.RGBColor, edgeWidth: CGFloat = 0.8) {
        let outline = Self.rounded(rect, radius)
        fill(outline, color)
        ring(outline, inside: Self.rounded(rect.insetBy(dx: edgeWidth, dy: edgeWidth), radius - edgeWidth), color: edge)
    }

    /// The selected part, raised above the others.
    func raisedPane(_ rect: CGRect, radius: CGFloat, fill color: iStatsCore.RGBColor, shadow: iStatsCore.RGBColor) {
        self.shadow(under: rect, radius: radius, drop: 8, blur: 20, inset: 8, color: shadow)
        fill(Self.rounded(rect, radius), color)
    }

    /// The marker on the temperature scale.
    func marker(at center: CGPoint, radius: CGFloat) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        shadow(under: rect, radius: radius, drop: 3, blur: 8, inset: 0, color: CutawayPalette.heatMarkerShadow)
        ring(Self.rounded(rect.insetBy(dx: -0.5, dy: -0.5), radius + 0.5), inside: Self.rounded(rect, radius), color: CutawayPalette.heatMarkerEdge)
        fill(Self.rounded(rect, radius), CutawayPalette.heatMarker)
    }

    /// Softens an opaque picture of one pixel per point by 6 points, like the drawing. Three passes of a moving
    /// average come close to a Gaussian. It runs once per change of the heat and never on the main thread.
    static func softened(_ image: CGImage) -> CGImage? {
        guard let space = image.colorSpace, let data = image.dataProvider?.data as Data? else { return nil }
        let height = image.height, rowBytes = image.bytesPerRow
        var source = [UInt8](data), target = [UInt8](repeating: 0, count: source.count)
        for width in [13, 13, 9] as [UInt32] {
            let error = source.withUnsafeMutableBytes { from in
                target.withUnsafeMutableBytes { to in
                    var input = vImage_Buffer(data: from.baseAddress, height: UInt(height), width: UInt(image.width), rowBytes: rowBytes)
                    var output = vImage_Buffer(data: to.baseAddress, height: UInt(height), width: UInt(image.width), rowBytes: rowBytes)
                    return vImageBoxConvolve_ARGB8888(&input, &output, nil, 0, 0, width, width, nil, vImage_Flags(kvImageEdgeExtend))
                }
            }
            guard error == kvImageNoError else { return nil }
            swap(&source, &target)
        }
        guard let provider = CGDataProvider(data: Data(source) as CFData) else { return nil }
        return CGImage(
            width: image.width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: space,
            bitmapInfo: image.bitmapInfo, provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// An image the right way up in a picture that is drawn from the top.
    func draw(_ image: CGImage, in rect: CGRect) {
        context.saveGState()
        context.interpolationQuality = .high
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }
}

// MARK: - App card (task 10.11)

extension Painter {
    /// The shadow above a card that slides over the panel (`inspector` in `part0.js`). Nothing inside `rect`.
    func sheetShadow(above rect: CGRect, radius: CGFloat) {
        shadow(under: rect, radius: radius, drop: -12, blur: 40, inset: 0, color: CutawayPalette.sheetShadow)
    }
}

// MARK: - The fan curve (10.3e)

extension Painter {
    /// A line whose colour changes from left to right over `x`. With `glow` it gets its own light.
    func line(_ path: CGPath, _ stops: [Stop], x: ClosedRange<CGFloat>, width: CGFloat, opacity: Double = 1, dash: [CGFloat] = [], glow: (spread: CGFloat, strength: CGFloat)? = nil) {
        let light = glow.map { Finish.glowStrokes(width: width, spread: $0.spread, strength: $0.strength) } ?? []
        let path = dash.isEmpty ? path : path.copy(dashingWithPhase: 0, lengths: dash)
        for stroke in light + [Finish.Stroke(width: width, opacity: opacity)] {
            fill(path.copy(strokingWithWidth: stroke.width, lineCap: .round, lineJoin: .round, miterLimit: 10),
                 stops.map { ($0.position, $0.color.withAlpha(stroke.opacity)) }, from: CGPoint(x: x.lowerBound, y: 0), to: CGPoint(x: x.upperBound, y: 0))
        }
    }

    /// An area whose colour changes from left to right and whose strength changes from `y` to `y`.
    /// - Parameter ends: Where the area begins and stops within the picture. It fades out there instead of being cut off.
    func area(_ path: CGPath, _ stops: [Stop], x: ClosedRange<CGFloat>, strength: [Stop], y: ClosedRange<CGFloat>, ends: (left: CGFloat?, right: CGFloat?)) {
        guard let gradient = Self.gradient(strength.map { ($0.position, $0.color) }) else { return }
        context.saveGState()
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        fill(path, stops, from: CGPoint(x: x.lowerBound, y: 0), to: CGPoint(x: x.upperBound, y: 0))
        context.setBlendMode(.destinationIn)
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: y.lowerBound), end: CGPoint(x: 0, y: y.upperBound), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        if let left = ends.left { fadeIn(from: left, to: left + 70) }
        if let right = ends.right { fadeIn(from: right, to: right - 70) }
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

// MARK: - Overview and the Settings map (10.3f)

extension Painter {
    /// The number of a fan, and the marker of the hottest part.
    func raisedDisc(
        at center: CGPoint, radius: CGFloat, color: iStatsCore.RGBColor, shadow: iStatsCore.RGBColor, drop: CGFloat, blur: CGFloat, inset: CGFloat
    ) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        self.shadow(under: rect, radius: radius, drop: drop, blur: blur, inset: inset, color: shadow)
        fill(CGPath(ellipseIn: rect, transform: nil), color)
    }

    /// The light of the Settings window with its sidebar. `size` is that of the window.
    func settingsLight(window size: CGSize, sidebarWidth: CGFloat) {
        wideLight(of: .overview, size: size)
        cell(CGRect(x: 0, y: 0, width: sidebarWidth, height: size.height), radius: 0, color: CutawayPalette.sidebar(dark: isDark))
        cell(CGRect(x: sidebarWidth - 1, y: 0, width: 1, height: size.height), radius: 0, color: CutawayPalette.sidebarEdge(dark: isDark))
    }

    /// The light of something wider than high: the Settings window, and the card at the top of a category page.
    func wideLight(of destination: PanelDestination, size: CGSize) {
        context.setFillColor(CutawayPalette.light(for: destination, dark: isDark).base.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        for glow in CutawayPalette.glows(for: destination, dark: isDark, wide: true).reversed() {
            guard let gradient = Self.gradient([(0, glow.color), (1, glow.color.withAlpha(0))]) else { continue }
            context.saveGState()
            context.translateBy(x: size.width * glow.centerX, y: size.height * glow.centerY)
            context.scaleBy(x: size.width * glow.radiusX, y: size.height * glow.radiusY)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
            context.restoreGState()
        }
        grain()
    }
}

// MARK: - Settings window (task 10.18)

/// A gradient at an angle as in the boards (0 points up, 90 to the right), whatever the size of the shape.
struct SlantedFill: View {
    let colors: [iStatsCore.RGBColor]
    let degrees: CGFloat
    let radius: CGFloat
    /// Where each colour lies, from 0 to 1. Evenly spread without it.
    var places: [Double]?

    private var stops: [Gradient.Stop] {
        colors.enumerated().map { index, color in
            Gradient.Stop(color: Color(color), location: places?[index] ?? Double(index) / Double(max(1, colors.count - 1)))
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size, x = sin(degrees * .pi / 180), y = -cos(degrees * .pi / 180)
            let half = (abs(size.width * x) + abs(size.height * y)) / 2
            let step = CGPoint(x: x * half / max(1, size.width), y: y * half / max(1, size.height))
            RoundedRectangle(cornerRadius: radius, style: .circular).fill(LinearGradient(
                stops: stops, startPoint: UnitPoint(x: 0.5 - step.x, y: 0.5 - step.y),
                endPoint: UnitPoint(x: 0.5 + step.x, y: 0.5 + step.y)))
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Below the knob of a switch.
    func knobShadow() -> some View { shadow(color: Color(CutawayPalette.switchKnobShadow), radius: 1.5, y: 1) }
}
