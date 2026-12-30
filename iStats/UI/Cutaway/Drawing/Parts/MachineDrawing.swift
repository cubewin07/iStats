import CoreGraphics
import iStatsCore

/// The Mac itself, from `machine.js`: case, parts, ports, battery cells and fans, without heat, names or numbers.
/// It draws in the coordinates of `MachineLayout`, moved and scaled as a whole, so nothing is ever squeezed.
///
/// The elements are functions of `Painter` below. Overview, Fans and the Settings map have placements of their own
/// (`MachineMap`) and can use them there.
struct MachineDrawing: Sendable {
    let layout: MachineLayout
    /// The fans this Mac has, if known. Places without one stay empty.
    var fanCount: Int?
    /// Upper left corner of the case.
    var origin: CGPoint
    var scale: CGFloat = 1

    init(_ layout: MachineLayout, fanCount: Int? = nil, origin: CGPoint? = nil, scale: CGFloat = 1) {
        self.layout = layout
        self.fanCount = fanCount
        self.origin = origin ?? layout.origin
        self.scale = scale
    }

    var id: String { "\(layout.family.rawValue)-\(fanCount.map(String.init) ?? "all")-\(origin.x)-\(origin.y)-\(scale)" }

    /// The case in the picture.
    var frame: CGRect { rect(CGRect(origin: .zero, size: layout.size)) }

    /// A place on the Mac in the picture.
    func rect(_ place: CGRect) -> CGRect {
        CGRect(x: origin.x + place.minX * scale, y: origin.y + place.minY * scale, width: place.width * scale, height: place.height * scale)
    }

    var fans: [DrawingFan] { Array(layout.fans.prefix(max(0, fanCount ?? layout.fans.count))) }

    // MARK: - From back to front

    /// Everything below the heat: shadow, what stands out of the case, and the cold case.
    func drawBehind(_ painter: Painter) {
        let finish = CutawayPalette.Machine(dark: painter.isDark)
        placed(painter) {
            let size = layout.size
            painter.softShape(
                Painter.rounded(CGRect(x: 12, y: 26, width: size.width - 24, height: size.height - 14), layout.cornerRadius),
                color: finish.shadow, sigma: 14)
            if let stand = layout.stand?.cgPath {
                painter.fill(stand, finish.stand)
                painter.stroke(stand, finish.standEdge, width: 0.8)
            }
            for port in layout.ports { painter.port(port) }
            painter.fill(outline, finish.ground)
        }
    }

    /// Everything over the heat, up to the edge of the case.
    func drawParts(_ painter: Painter) {
        let finish = CutawayPalette.Machine(dark: painter.isDark)
        placed(painter) {
            painter.within(outline) { drawInside(painter, finish) }
            let edge = CGRect(origin: .zero, size: layout.size).insetBy(dx: 1, dy: 1)
            let line = Painter.rounded(edge, layout.cornerRadius - 1)
                .copy(strokingWithWidth: 2.5, lineCap: .butt, lineJoin: .miter, miterLimit: 4)
            painter.fill(line, finish.rim, across: edge, from: .zero, to: CGPoint(x: 0.7, y: 1))
        }
    }

    /// White over white gives the same picture in any order. Only what is not white has to keep its place: the shadow
    /// of the mini's fan lies over the power supply and below the logic board.
    private func drawInside(_ painter: Painter, _ finish: CutawayPalette.Machine) {
        if let supply = layout.powerSupply { painter.part(supply, finish.batteryCell) }
        for pipe in layout.heatPipes { painter.heatPipe(pipe) }
        if let frame = layout.innerFrame?.cgPath {
            painter.fill(frame, finish.innerFrame)
            painter.stroke(frame, finish.innerFrameEdge, width: 0.8)
        }
        for fan in fans {
            if let supply = layout.powerSupply, supply.frame.intersects(fan.frame) {
                let shadow = fan.frame.insetBy(dx: -4, dy: -4).offsetBy(dx: 0, dy: 3)
                painter.softShape(CGPath(ellipseIn: shadow, transform: nil), color: finish.fanShadow, sigma: 6)
            }
            painter.fan(fan)
        }
        for board in layout.boards + layout.speakerChambers { painter.part(board, finish.quietPart) }
        for package in layout.memoryPackages { painter.part(package, finish.part) }
        for cell in layout.batteryCells { painter.part(cell, finish.batteryCell) }
        for detail in layout.details { painter.stroke(detail.path.cgPath, color(of: detail, finish), width: detail.width, cap: .round) }
        if let trackpad = layout.trackpad {
            painter.stroke(Painter.rounded(trackpad.frame, trackpad.radius), finish.trackpad, width: 1, dash: [1, 4], cap: .round)
        }
        for speaker in layout.speakers { painter.speaker(speaker) }
        if let camera = layout.camera { painter.fill(CGPath(ellipseIn: camera.frame, transform: nil), finish.camera) }
    }

    /// In the drawing the hinge is the only line of 3 pt, and the light on a battery cell the only one of 2.
    private func color(of detail: DrawingStroke, _ finish: CutawayPalette.Machine) -> iStatsCore.RGBColor {
        detail.width >= 3 ? finish.hinge : detail.width >= 2 ? finish.batteryLight : finish.line
    }

    // MARK: - Helpers

    private var outline: CGPath { Painter.rounded(layout.outline.frame, layout.outline.radius) }

    /// Runs `draw` with the coordinates of the Mac.
    func placed(_ painter: Painter, _ draw: () -> Void) {
        painter.context.saveGState()
        painter.context.translateBy(x: origin.x, y: origin.y)
        painter.context.scaleBy(x: scale, y: scale)
        draw()
        painter.context.restoreGState()
    }
}

extension DrawingPath {
    var cgPath: CGPath {
        let path = CGMutablePath()
        for step in steps {
            switch step {
            case .move(let point): path.move(to: point)
            case .line(let point): path.addLine(to: point)
            case .curve(let point, let control1, let control2): path.addCurve(to: point, control1: control1, control2: control2)
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

// MARK: - Elements

extension Painter {
    private var machine: CutawayPalette.Machine { CutawayPalette.Machine(dark: isDark) }

    func part(_ pane: DrawingPane, _ color: iStatsCore.RGBColor) {
        self.pane(pane.frame, radius: pane.radius, fill: color, edge: machine.partEdge)
    }

    func port(_ rect: CGRect) {
        fill(Self.rounded(rect, min(rect.width, rect.height) / 2), machine.port)
    }

    func heatPipe(_ pipe: DrawingStroke) {
        let path = pipe.path.cgPath
        stroke(path, machine.heatPipe, width: pipe.width, cap: .round)
        var up = CGAffineTransform(translationX: 0, y: -pipe.width * 0.24)
        stroke(path.copy(using: &up) ?? path, machine.heatPipeLight, width: 1, cap: .round)
    }

    /// One dot every 5 points.
    func speaker(_ rect: CGRect) {
        let dots = CGMutablePath()
        for y in stride(from: rect.minY + 2.5, to: rect.maxY, by: 5) {
            for x in stride(from: rect.minX + 2.5, to: rect.maxX, by: 5) {
                dots.addEllipse(in: CGRect(x: x - 0.85, y: y - 0.85, width: 1.7, height: 1.7))
            }
        }
        fill(dots, machine.speaker)
    }

    /// A soft well, swept blades of light and a clear hub. The blades stand still.
    /// - Parameters:
    ///   - hubRadius: Overview has a larger hub that holds the speed.
    ///   - ring: The colours of a fan on its own card, whose blades reach further out (`fan` in `art.js`).
    func fan(_ fan: DrawingFan, hubRadius: CGFloat? = nil, ring: CutawayPalette.FanRing? = nil) {
        let radius = fan.radius, hub = hubRadius ?? radius * 0.3, count = max(1, fan.blades)
        func circle(_ radius: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius), transform: nil)
        }
        context.saveGState()
        context.translateBy(x: fan.center.x, y: fan.center.y)
        fill(circle(radius), ring?.well ?? machine.fanWell)
        let blade = Self.blade(radius: radius, count: count, rim: ring == nil ? 3 : 1.5)
        for _ in 0..<count {
            fill(blade, ring?.blade ?? machine.blade, across: blade.boundingBoxOfPath, from: .zero, to: CGPoint(x: 1, y: 1))
            context.rotate(by: 2 * .pi / CGFloat(count))
        }
        if ring == nil { stroke(circle(radius - 0.5), machine.fanEdge, width: 1) }
        fill(circle(hub), ring?.hub ?? machine.hub)
        stroke(circle(hub - 0.4), ring?.hubEdge ?? machine.hubEdge, width: 0.8)
        context.restoreGState()
    }

    /// `fan` in `machine.js`: from the hub outwards along one curve and back along another.
    /// - Parameter rim: From the tips to the edge of the well.
    static func blade(radius: CGFloat, count: Int, rim: CGFloat = 3) -> CGPath {
        let hub = radius * 0.3
        var front: [CGPoint] = [], back: [CGPoint] = []
        for step in 0...14 {
            let share = CGFloat(step) / 14, distance = hub + (radius - rim - hub) * share
            let angle = 1.05 * pow(share, 1.15) - .pi / 2
            let width = 2 * .pi / CGFloat(count) * 0.8 * (1 - 0.25 * share)
            front.append(CGPoint(x: distance * cos(angle), y: distance * sin(angle)))
            back.append(CGPoint(x: distance * cos(angle + width), y: distance * sin(angle + width)))
        }
        let path = CGMutablePath()
        path.addLines(between: front + back.reversed())
        path.closeSubpath()
        return path
    }
}
