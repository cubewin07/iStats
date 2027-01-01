import CoreGraphics
import Foundation

/// A rounded rectangle in a drawing.
public struct DrawingPane: Sendable, Equatable {
    public let frame: CGRect
    public let radius: Double

    init(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) {
        frame = CGRect(x: x, y: y, width: width, height: height)
        // The drawing's rounder values, such as 26 on a pane 50 high, are limited like this by the browser.
        self.radius = min(radius, width / 2, height / 2)
    }
}

/// A round fan. `blades` is 0 where the drawing leaves the number to the fan part.
public struct DrawingFan: Sendable, Equatable {
    public let center: CGPoint
    public let radius: Double
    public let blades: Int

    public init(_ x: Double, _ y: Double, _ radius: Double, blades: Int = 0) {
        center = CGPoint(x: x, y: y)
        self.radius = radius
        self.blades = blades
    }

    public var frame: CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
    }
}

/// An outline or a stroke as plain steps.
public struct DrawingPath: Sendable, Equatable {
    public enum Step: Sendable, Equatable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, control1: CGPoint, control2: CGPoint)
        case close
    }

    public private(set) var steps: [Step]
    private var last: CGPoint

    init(_ x: Double, _ y: Double) {
        last = CGPoint(x: x, y: y)
        steps = [.move(last)]
    }

    /// A second stroke of the same path.
    func move(_ x: Double, _ y: Double) -> DrawingPath {
        adding(.move(CGPoint(x: x, y: y)), end: CGPoint(x: x, y: y))
    }

    func line(_ x: Double, _ y: Double) -> DrawingPath {
        adding(.line(CGPoint(x: x, y: y)), end: CGPoint(x: x, y: y))
    }

    func curve(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x: Double, _ y: Double) -> DrawingPath {
        let end = CGPoint(x: x, y: y)
        return adding(.curve(end, control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2)), end: end)
    }

    /// A quarter turn to a point, rounding off the corner between them.
    func corner(_ cornerX: Double, _ cornerY: Double, _ x: Double, _ y: Double) -> DrawingPath {
        let reach = 0.5523
        return curve(
            last.x + (cornerX - last.x) * reach, last.y + (cornerY - last.y) * reach,
            x + (cornerX - x) * reach, y + (cornerY - y) * reach, x, y
        )
    }

    func closed() -> DrawingPath { adding(.close, end: last) }

    private func adding(_ step: Step, end: CGPoint) -> DrawingPath {
        var path = self
        path.steps.append(step)
        path.last = end
        return path
    }
}

/// A path with its width.
public struct DrawingStroke: Sendable, Equatable {
    public let path: DrawingPath
    public let width: Double

    init(_ path: DrawingPath, width: Double) {
        self.path = path
        self.width = width
    }

    static func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, width: Double) -> DrawingStroke {
        DrawingStroke(DrawingPath(x1, y1).line(x2, y2), width: width)
    }
}

/// The opened Mac of the Temperature panel: where every part, fan, port, speaker and battery cell sits.
///
/// Copied from `machine.js` in the approved drawings, in points from the upper left corner of the case.
/// Positions follow the real machine, shapes do not copy it. Do not move a part here: change the drawing first.
public struct MachineLayout: Sendable, Equatable {
    /// A part with its own name and temperature.
    public struct Part: Sendable, Equatable {
        public let source: MetricSource
        /// The pane that holds the name and the reading. The battery's covers its cells and has no pane.
        public let pane: DrawingPane
        public var center: CGPoint { CGPoint(x: pane.frame.midX, y: pane.frame.midY) }
    }

    /// The name of a part without a sensor. Each word has its own line, 12 points apart, centred on `center.x`.
    /// `center.y - 6` is the baseline of the first line.
    public struct Label: Sendable, Equatable {
        public let text: String
        public let center: CGPoint
    }

    /// The drawn family: never `macPro` or `unknown`.
    public let family: MachineFamily
    /// Where the case sits in the 420 point wide picture.
    public let origin: CGPoint
    public let size: CGSize
    public let cornerRadius: Double
    /// The small line above the picture, such as "Back". Laptops have none.
    public let caption: String?
    /// How the Mac is seen, for VoiceOver.
    public let view: String

    public let parts: [Part]
    /// At the edge of the case, drawn before it, so half of each lies outside. Ends are round.
    public let ports: [CGRect]
    /// Fainter panes that carry other parts or have no reading.
    public let boards: [DrawingPane]
    public let memoryPackages: [DrawingPane]
    public let fans: [DrawingFan]
    /// Dotted speaker areas, one dot every 5 points.
    public let speakers: [CGRect]
    /// The iMac's closed speaker chambers.
    public let speakerChambers: [DrawingPane]
    public let batteryCells: [DrawingPane]
    public let trackpad: DrawingPane?
    public let powerSupply: DrawingPane?
    public let labels: [Label]
    public let heatPipes: [DrawingStroke]
    /// Fine lines: the hinge, air slots, the split in a memory package, the bright line on a battery cell.
    public let details: [DrawingStroke]
    /// The MacBook Pro's frame around the logic board and speakers.
    public let innerFrame: DrawingPath?
    /// The iMac's camera.
    public let camera: DrawingFan?
    /// The iMac's stand, drawn before the case.
    public let stand: DrawingPath?

    /// Places without a sensor, with their temperature in the approved drawing.
    let surroundings: [HeatReading]
    /// The readings in the approved drawing.
    let drawnCelsius: [MetricSource: Double]
    let heatSpread: Double

    public var outline: DrawingPane { DrawingPane(0, 0, size.width, size.height, cornerRadius) }

    public func part(_ source: MetricSource) -> Part? { parts.first { $0.source == source } }

    /// The Mac to draw. Every Mac gets one: a Mac Pro the Mac Studio, an unknown Mac what fits its battery.
    public static func of(_ family: MachineFamily, hasBattery: Bool) -> MachineLayout {
        switch family.drawn(hasBattery: hasBattery) {
        case .macBookPro, .unknown: return macBookPro
        case .macBookAir: return macBookAir
        case .iMac: return iMac
        case .macMini: return macMini
        case .macStudio, .macPro: return macStudio
        }
    }

    /// Heat through these readings, or nil when no part of this Mac has one.
    ///
    /// - Parameter celsius: One reading per part. Parts that this Mac does not show are ignored.
    public func heatField(celsius: [MetricSource: Double]) -> HeatField? {
        HeatField(
            readings: parts.compactMap { part in
                celsius[part.source].map {
                    HeatReading(
                        x: part.center.x, y: part.center.y, celsius: $0, reference: drawnCelsius[part.source]
                    )
                }
            },
            surroundings: surroundings,
            size: size,
            spread: heatSpread
        )
    }

    /// The fans to show. A Mac with more fans than its picture shows the fastest ones, in their usual order,
    /// so that a fan stays on its side.
    public func drawnFans(_ readings: [FanReading]) -> [FanReading] {
        guard readings.count > fans.count else { return readings }
        let fastest = readings.indices
            .sorted { (readings[$0].rpm, $1) > (readings[$1].rpm, $0) }
            .prefix(fans.count)
        return fastest.sorted().map { readings[$0] }
    }

    init(
        family: MachineFamily, x: Double, width: Double, height: Double, radius: Double,
        caption: String? = nil, view: String = "seen from above with the lid off",
        parts: [(MetricSource, Double, Double, Double, Double)], ports: [CGRect],
        boards: [DrawingPane], memoryPackages: [DrawingPane] = [], fans: [DrawingFan] = [],
        speakers: [CGRect] = [], speakerChambers: [DrawingPane] = [],
        batteryCells: [DrawingPane] = [], trackpad: DrawingPane? = nil, powerSupply: DrawingPane? = nil,
        labels: [(String, Double, Double)] = [], heatPipes: [DrawingStroke] = [], details: [DrawingStroke] = [],
        innerFrame: DrawingPath? = nil, camera: DrawingFan? = nil, stand: DrawingPath? = nil,
        surroundings: [(Double, Double, Double)], drawnCelsius: [MetricSource: Double], heatSpread: Double
    ) {
        self.family = family
        origin = CGPoint(x: x, y: 46)
        size = CGSize(width: width, height: height)
        cornerRadius = radius
        self.caption = caption
        self.view = view
        self.parts = parts.map { source, x, y, width, height in
            // `tag` in part2.js
            let radius = source == .battery ? 12 : height > 50 ? 13 : min(14, height / 2)
            return Part(source: source, pane: DrawingPane(x, y, width, height, radius))
        }
        self.ports = ports
        self.boards = boards
        self.memoryPackages = memoryPackages
        self.fans = fans
        self.speakers = speakers
        self.speakerChambers = speakerChambers
        self.batteryCells = batteryCells
        self.trackpad = trackpad
        self.powerSupply = powerSupply
        self.labels = labels.map { Label(text: $0.0, center: CGPoint(x: $0.1, y: $0.2)) }
        self.heatPipes = heatPipes
        self.details = details
        self.innerFrame = innerFrame
        self.camera = camera
        self.stand = stand
        self.surroundings = surroundings.map { HeatReading(x: $0.0, y: $0.1, celsius: $0.2) }
        self.drawnCelsius = drawnCelsius
        self.heatSpread = heatSpread
    }
}

// MARK: - The Macs

private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
    CGRect(x: x, y: y, width: width, height: height)
}

extension MachineLayout {
    /// Hinge at the top, fans in the upper corners, the chip between them, six battery cells and the
    /// trackpad below, speakers down both sides.
    static let macBookPro: MachineLayout = {
        let cells = (0..<6).map { (40 + Double($0) * 52.7).roundedToTenths }
        let slots = (0..<13).flatMap { index -> [DrawingStroke] in
            [30, 302].map { start in
                let x = start + Double(index) * 5
                return .line(x, 17.5, x, 21.5, width: 1)
            }
        }
        return MachineLayout(
            family: .macBookPro, x: 14, width: 392, height: 277, radius: 25,
            parts: [
                (.cpu, 138, 26, 64, 68), (.gpu, 206, 26, 48, 68), (.memory, 98, 101, 95, 25),
                (.ssd, 199, 101, 95, 25), (.battery, 40, 138, 312, 126)
            ],
            ports: [
                box(-1, 20, 4, 24), box(-1, 54, 4, 14), box(-1, 74, 4, 14), box(-1, 96, 4, 8),
                box(389, 22, 4, 22), box(389, 56, 4, 14), box(389, 80, 4, 28)
            ],
            boards: [
                DrawingPane(24, 14, 72, 11, 5), DrawingPane(296, 14, 72, 11, 5), DrawingPane(100, 20, 192, 78, 15)
            ],
            memoryPackages: [DrawingPane(106, 26, 28, 68, 8), DrawingPane(258, 26, 28, 68, 8)],
            fans: [DrawingFan(60, 66, 37, blades: 17), DrawingFan(332, 66, 37, blades: 17)],
            speakers: [box(13, 140, 20, 122), box(359, 140, 20, 122)],
            batteryCells: cells.map { DrawingPane($0, 138, 48.6, 126, 12) },
            trackpad: DrawingPane(125, 186, 142, 78, 11),
            heatPipes: [
                DrawingStroke(DrawingPath(60, 21).curve(84, 14, 108, 17, 138, 34), width: 9),
                DrawingStroke(DrawingPath(332, 21).curve(308, 14, 284, 17, 254, 34), width: 9)
            ],
            details: [.line(70, 1.5, 322, 1.5, width: 3)] + slots + [
                .line(106, 60, 134, 60, width: 0.8), .line(258, 60, 286, 60, width: 0.8)
            ] + (0..<6).map { index in
                let x = (40 + Double(index) * 52.7 + 17).roundedToTenths
                return .line(x, 145, x + 14.6, 145, width: 2)
            },
            innerFrame: DrawingPath(10, 34).corner(10, 27, 17, 27).line(19, 27).line(19, 102)
                .corner(19, 126, 43, 126).line(349, 126).corner(373, 126, 373, 102).line(373, 27).line(375, 27)
                .corner(382, 27, 382, 34).line(382, 116).corner(382, 130, 368, 130).line(24, 130)
                .corner(10, 130, 10, 116).closed(),
            surroundings: [
                (60, 64, 38), (332, 64, 37), (10, 110, 31), (382, 110, 31), (20, 220, 29), (372, 220, 29),
                (196, 268, 29), (120, 60, 47), (272, 60, 46), (90, 200, 31), (300, 200, 31), (196, 4, 36)
            ],
            drawnCelsius: [.cpu: 58, .gpu: 51, .memory: 44, .ssd: 41, .battery: 30], heatSpread: 60
        )
    }()

    /// No fans. The logic board is a strip under the hinge, two wide battery cells below it and two more
    /// beside the trackpad. The speakers sit at the hinge.
    static let macBookAir = MachineLayout(
        family: .macBookAir, x: 14, width: 392, height: 277, radius: 27,
        parts: [
            (.memory, 30, 30, 78, 66), (.cpu, 114, 30, 88, 66), (.gpu, 206, 30, 72, 66),
            (.ssd, 284, 30, 78, 66), (.battery, 20, 118, 352, 60)
        ],
        ports: [box(-1, 20, 4, 24), box(-1, 54, 4, 14), box(-1, 74, 4, 14), box(389, 24, 4, 8)],
        boards: [DrawingPane(22, 22, 348, 84, 18)],
        speakers: [box(34, 8, 112, 7), box(246, 8, 112, 7)],
        batteryCells: [
            DrawingPane(20, 118, 174, 60, 13), DrawingPane(198, 118, 174, 60, 13),
            DrawingPane(20, 184, 94, 78, 13), DrawingPane(278, 184, 94, 78, 13)
        ],
        trackpad: DrawingPane(122, 186, 148, 76, 11),
        details: [.line(70, 1.5, 322, 1.5, width: 3)],
        surroundings: [
            (60, 110, 34), (332, 110, 32), (196, 108, 42), (196, 6, 35), (20, 200, 28), (372, 200, 28),
            (196, 240, 28), (110, 160, 31), (282, 160, 31), (8, 60, 30), (384, 60, 29)
        ],
        drawnCelsius: [.cpu: 52, .gpu: 47, .memory: 42, .ssd: 38, .battery: 31], heatSpread: 60
    )

    /// From the front without its screen: speaker chambers above, the small logic board in the chin with a
    /// fan at each end.
    static let iMac = MachineLayout(
        family: .iMac, x: 24, width: 372, height: 252, radius: 18,
        caption: "Front, without the screen", view: "seen from the front without its screen",
        parts: [
            (.cpu, 88, 144, 98, 60), (.gpu, 190, 144, 94, 60), (.memory, 88, 208, 96, 25), (.ssd, 188, 208, 96, 25)
        ],
        ports: [],
        boards: [DrawingPane(152, 28, 68, 62, 14), DrawingPane(80, 136, 212, 105, 18)],
        fans: [DrawingFan(45, 190, 28, blades: 15), DrawingFan(327, 190, 28, blades: 15)],
        speakers: [box(18, 232, 55, 8), box(300, 232, 55, 8)],
        speakerChambers: [DrawingPane(16, 16, 122, 108, 16), DrawingPane(234, 16, 122, 108, 16)],
        labels: [("Left speaker", 77, 70), ("Right speaker", 295, 70)],
        camera: DrawingFan(186, 10, 2.4),
        stand: DrawingPath(142, 246).line(230, 246).line(236, 268).corner(236, 273, 232, 273).line(140, 273)
            .corner(136, 273, 136, 268).closed(),
        surroundings: [
            (45, 190, 35), (327, 190, 35), (76, 66, 28), (296, 66, 28), (186, 50, 28.5), (186, 118, 36),
            (110, 120, 31), (262, 120, 31), (186, 246, 33)
        ],
        drawnCelsius: [.cpu: 49, .gpu: 45, .memory: 41, .ssd: 38], heatSpread: 50
    )

    /// The power supply spans the case, the fan lies in its own layer over it, the chip in front, storage
    /// on the right.
    static let macMini = MachineLayout(
        family: .macMini, x: 72, width: 276, height: 276, radius: 58, caption: "Back",
        parts: [
            (.cpu, 84, 152, 58, 66), (.gpu, 146, 152, 50, 66), (.memory, 84, 226, 112, 25), (.ssd, 210, 66, 54, 92)
        ],
        ports: [
            box(64, -1, 22, 4), box(96, -1, 18, 4), box(122, -1, 20, 4), box(152, -1, 13, 4), box(171, -1, 13, 4),
            box(190, -1, 13, 4), box(92, 273, 13, 4), box(112, 273, 13, 4), box(170, 273, 7, 4)
        ],
        boards: [DrawingPane(56, 144, 148, 82, 18)],
        memoryPackages: [DrawingPane(62, 152, 18, 66, 7)],
        fans: [DrawingFan(138, 78, 56, blades: 21)],
        powerSupply: DrawingPane(20, 17, 236, 41, 19),
        labels: [("Power supply", 54, 40)],
        heatPipes: [
            DrawingStroke(
                DrawingPath(112, 140).curve(112, 128, 118, 122, 138, 122).curve(158, 122, 164, 128, 164, 140), width: 10
            )
        ],
        details: (0..<8).map { .line(205 + Double($0) * 5, 30, 205 + Double($0) * 5, 45, width: 1.2) },
        surroundings: [
            (138, 80, 33), (36, 110, 34), (36, 210, 28), (240, 220, 29), (138, 10, 28), (138, 262, 29),
            (20, 30, 27), (256, 30, 27), (72, 186, 35), (214, 190, 33)
        ],
        drawnCelsius: [.cpu: 46, .gpu: 41, .memory: 39, .ssd: 37], heatSpread: 50
    )

    /// Two large fans across the back, one wide chip with memory at its sides, storage in the front corners.
    static let macStudio = MachineLayout(
        family: .macStudio, x: 72, width: 276, height: 276, radius: 42, caption: "Back",
        parts: [
            (.cpu, 70, 140, 54, 72), (.gpu, 128, 140, 78, 72), (.memory, 90, 227, 96, 25), (.ssd, 14, 226, 68, 40)
        ],
        ports: [52, 70, 88, 106].map { box($0, -1, 12, 4) } + [
            box(126, -1, 16, 4), box(150, -1, 20, 4), box(178, -1, 11, 4), box(195, -1, 11, 4), box(212, -1, 16, 4),
            box(84, 273, 13, 4), box(104, 273, 13, 4), box(160, 273, 30, 4)
        ],
        boards: [DrawingPane(34, 132, 208, 88, 18), DrawingPane(194, 226, 68, 40, 14)],
        memoryPackages: [
            DrawingPane(41, 140, 24, 34, 7), DrawingPane(211, 140, 24, 34, 7),
            DrawingPane(41, 178, 24, 34, 7), DrawingPane(211, 178, 24, 34, 7)
        ],
        fans: [DrawingFan(72, 68, 54, blades: 23), DrawingFan(204, 68, 54, blades: 23)],
        heatPipes: [72, 104, 138, 172, 204].map { .line($0, 116, $0, 132, width: 9) },
        surroundings: [
            (72, 70, 34), (204, 70, 34), (138, 14, 29), (16, 16, 27), (260, 16, 27), (16, 150, 31),
            (260, 150, 32), (240, 240, 30), (138, 266, 31), (138, 110, 44)
        ],
        drawnCelsius: [.cpu: 52, .gpu: 57, .memory: 47, .ssd: 40], heatSpread: 50
    )
}

private extension Double {
    /// The drawing rounds the battery cells this way.
    var roundedToTenths: Double { (self * 10).rounded() / 10 }
}

// MARK: - Overview and the Settings map

/// The smaller Mac whose parts are the categories. It has its own placement, not a scaled copy of the
/// Temperature picture: larger cells, and network, heat and power as parts.
///
/// Overview is copied from `GEO` in `part5.js`, the Settings map from `nset.js`.
public struct MachineMap: Sendable, Equatable {
    public struct Part: Sendable, Equatable {
        /// `power` is the battery, or watts by part on a Mac without one.
        public let category: MetricCategory
        public let pane: DrawingPane
    }

    /// The area the coordinates belong to.
    public let size: CGSize
    public let outline: DrawingPane
    /// Everything except the fans.
    public let parts: [Part]
    public let fans: [DrawingFan]
    /// At the upper edge, outside the outline. Ends are round.
    public let ports: [CGRect]
    /// On laptops, inside the upper edge.
    public let hinge: CGRect?
    /// Dotted, one dot every 6 points.
    public let speakers: [CGRect]
    /// Runs behind the fans and parts.
    public let heatPipe: DrawingStroke?
    /// The iMac's stand, drawn before the case, and its camera.
    public internal(set) var stand: DrawingPath?
    public internal(set) var camera: CGRect?

    public func part(_ category: MetricCategory) -> Part? { parts.first { $0.category == category } }

    /// Where the heat pipe may be drawn. With fewer fans than in the picture it ends behind the GPU
    /// instead of leading to an empty place. Nil without a fan.
    public func heatPipeArea(fanCount: Int?) -> CGRect? {
        let all = CGRect(origin: .zero, size: size)
        guard let fanCount, fanCount < fans.count else { return all }
        guard fanCount > 0 else { return nil }
        return all.divided(atDistance: part(.gpu)?.pane.frame.midX ?? outline.frame.midX, from: .minXEdge).slice
    }

    /// The Mac in the Overview picture. Every Mac gets one, the same as `MachineLayout.of`.
    public static func overview(_ family: MachineFamily, hasBattery: Bool) -> MachineMap {
        switch family.drawn(hasBattery: hasBattery) {
        case .macBookPro, .unknown: return overviewMacBookPro
        case .macBookAir: return overviewMacBookAir
        case .macMini: return overviewMacMini
        case .macStudio, .macPro: return overviewMacStudio
        case .iMac: return overviewIMac
        }
    }

    /// The Mac in the Settings sidebar.
    public static func settings(_ family: MachineFamily, hasBattery: Bool) -> MachineMap {
        switch family.drawn(hasBattery: hasBattery) {
        case .macBookPro, .unknown: return settingsMacBookPro
        case .macBookAir: return settingsMacBookAir
        case .macMini: return settingsMacMini
        case .macStudio, .macPro: return settingsMacStudio
        case .iMac: return settingsIMac
        }
    }

    private static func parts(
        _ frames: [(MetricCategory, Double, Double, Double, Double)], radius: (CGRect) -> Double,
        power: DrawingPane
    ) -> [Part] {
        frames.map { category, x, y, width, height in
            Part(category: category, pane: DrawingPane(x, y, width, height, radius(box(x, y, width, height))))
        } + [Part(category: .power, pane: power)]
    }

    private static func overview(
        radius: Double, _ frames: [(MetricCategory, Double, Double, Double, Double)], power: DrawingPane,
        fans: [DrawingFan] = [], ports: [(Double, Double)] = [], isLaptop: Bool = false, speakers: [CGRect] = [],
        pipe: DrawingPath? = nil, height: Double = 392
    ) -> MachineMap {
        MachineMap(
            size: CGSize(width: 420, height: 446),
            outline: DrawingPane(14, 46, 392, height, radius),
            parts: parts(frames, radius: { $0.height < 45 ? 15 : 18 }, power: power),
            fans: fans,
            ports: ports.map { box($0.0, 42, $0.1, 5) },
            hinge: isLaptop ? box(90, 47, 240, 4) : nil,
            speakers: speakers,
            heatPipe: pipe.map { DrawingStroke($0, width: 9) }
        )
    }

    private static func settings(
        height: Double, radius: Double, _ frames: [(MetricCategory, Double, Double, Double, Double)],
        power: DrawingPane, fans: [DrawingFan] = [], ports: [(Double, Double)] = [], hinge: CGRect? = nil,
        pipe: DrawingPath? = nil, standHeight: Double = 0
    ) -> MachineMap {
        MachineMap(
            size: CGSize(width: 276, height: height + standHeight),
            outline: DrawingPane(0, 0, 276, height, radius),
            parts: parts(frames, radius: { _ in 16 }, power: power),
            fans: fans,
            ports: ports.map { box($0.0, -3, $0.1, 4) },
            hinge: hinge,
            speakers: [],
            heatPipe: pipe.map { DrawingStroke($0, width: 7) }
        )
    }

    static let overviewMacBookPro = overview(
        radius: 32,
        [
            (.network, 129, 60, 162, 60), (.cpu, 129, 127, 90, 100), (.gpu, 226, 127, 65, 100),
            (.memory, 27, 174, 95, 96), (.thermal, 129, 234, 162, 37), (.disk, 298, 174, 95, 96)
        ],
        power: DrawingPane(47, 280, 326, 144, 26),
        fans: [DrawingFan(74, 114, 48), DrawingFan(346, 114, 48)],
        isLaptop: true,
        speakers: [box(27, 284, 12, 130), box(381, 284, 12, 130)],
        pipe: DrawingPath(76, 118).curve(96, 172, 112, 176, 134, 176).line(286, 176).curve(308, 176, 324, 172, 344, 118)
    )

    static let overviewMacBookAir = overview(
        radius: 32,
        [
            (.network, 27, 60, 180, 60), (.thermal, 213, 60, 180, 60), (.memory, 27, 128, 95, 142),
            (.cpu, 129, 128, 95, 142), (.gpu, 231, 128, 60, 142), (.disk, 298, 128, 95, 142)
        ],
        power: DrawingPane(27, 280, 366, 144, 26),
        isLaptop: true
    )

    static let overviewMacMini = overview(
        radius: 84,
        [
            (.network, 34, 92, 112, 76), (.thermal, 274, 92, 112, 76), (.memory, 28, 182, 95, 100),
            (.cpu, 129, 182, 90, 100), (.gpu, 226, 182, 65, 100), (.disk, 297, 182, 95, 100)
        ],
        power: DrawingPane(46, 290, 328, 134, 46),
        fans: [DrawingFan(210, 118, 56)],
        ports: [(106, 32), (150, 26), (188, 28), (232, 18), (260, 18), (288, 18)],
        pipe: DrawingPath(210, 160).line(210, 196)
    )

    static let overviewMacStudio = overview(
        radius: 60,
        [
            (.network, 158, 66, 104, 82), (.memory, 28, 184, 84, 92), (.cpu, 118, 184, 72, 92),
            (.gpu, 196, 184, 104, 92), (.disk, 306, 184, 86, 92), (.thermal, 84, 284, 252, 37)
        ],
        power: DrawingPane(36, 330, 348, 94, 40),
        fans: [DrawingFan(93, 117, 55), DrawingFan(327, 117, 55)],
        ports: [(88, 17), (114, 17), (140, 17), (166, 17), (194, 23), (228, 28), (268, 16), (292, 16), (316, 23)],
        pipe: DrawingPath(94, 150).curve(100, 190, 116, 196, 136, 196).line(284, 196).curve(304, 196, 320, 190, 326, 150)
    )

    /// From the front: the board in the chin between the two fans, the stand below.
    static let overviewIMac: MachineMap = {
        var map = overview(
            radius: 28,
            [
                (.network, 27, 62, 180, 58), (.thermal, 213, 62, 180, 58), (.memory, 27, 230, 90, 80),
                (.cpu, 125, 230, 98, 174), (.gpu, 231, 230, 64, 174), (.disk, 303, 230, 90, 80)
            ],
            power: DrawingPane(27, 128, 366, 94, 26),
            fans: [DrawingFan(72, 360, 44), DrawingFan(348, 360, 44)],
            pipe: DrawingPath(72, 360).line(132, 360).move(288, 360).line(348, 360),
            height: 366
        )
        map.stand = DrawingPath(163, 411).line(257, 411).line(263, 433).corner(264, 438, 259, 438)
            .line(161, 438).corner(156, 438, 157, 433).closed()
        map.camera = box(208, 52, 5, 5)
        return map
    }()

    static let settingsMacBookPro = settings(
        height: 290, radius: 30,
        [
            (.network, 88, 14, 100, 46), (.cpu, 88, 68, 47, 80), (.gpu, 141, 68, 47, 80),
            (.memory, 14, 92, 66, 78), (.disk, 196, 92, 66, 78), (.thermal, 88, 156, 100, 38)
        ],
        power: DrawingPane(14, 204, 248, 72, 20),
        fans: [DrawingFan(47, 47, 33), DrawingFan(229, 47, 33)],
        hinge: box(62, 1, 152, 3),
        pipe: DrawingPath(48, 66).curve(62, 104, 76, 108, 94, 108).line(184, 108).curve(202, 108, 216, 104, 228, 66)
    )

    static let settingsMacMini = settings(
        height: 276, radius: 60,
        [
            (.network, 22, 42, 68, 52), (.thermal, 186, 42, 68, 52), (.cpu, 88, 106, 47, 76),
            (.gpu, 141, 106, 47, 76), (.memory, 14, 106, 68, 76), (.disk, 194, 106, 68, 76)
        ],
        power: DrawingPane(30, 190, 216, 70, 32),
        fans: [DrawingFan(138, 56, 40)],
        ports: [(64, 22), (96, 18), (122, 20), (152, 13), (171, 13), (190, 13)],
        pipe: DrawingPath(138, 84).line(138, 126)
    )

    static let settingsMacStudio = settings(
        height: 276, radius: 44,
        [
            (.network, 98, 16, 80, 60), (.memory, 12, 98, 64, 72), (.cpu, 82, 98, 48, 72),
            (.gpu, 136, 98, 64, 72), (.disk, 206, 98, 58, 72), (.thermal, 62, 176, 152, 30)
        ],
        power: DrawingPane(22, 212, 232, 50, 26),
        fans: [DrawingFan(55, 51, 37), DrawingFan(221, 51, 37)],
        ports: [(52, 12), (70, 12), (88, 12), (106, 12), (126, 16), (150, 20), (178, 11), (195, 11), (212, 16)],
        pipe: DrawingPath(55, 72).curve(60, 100, 76, 104, 94, 104).line(182, 104).curve(200, 104, 216, 100, 221, 72)
    )

    static let settingsMacBookAir = settings(
        height: 290, radius: 30,
        [
            (.network, 14, 14, 121, 46), (.thermal, 141, 14, 121, 46), (.memory, 14, 66, 64, 132),
            (.cpu, 84, 66, 60, 132), (.gpu, 150, 66, 48, 132), (.disk, 204, 66, 58, 132)
        ],
        power: DrawingPane(14, 204, 248, 72, 20),
        hinge: box(62, 1, 152, 3)
    )

    static let settingsIMac: MachineMap = {
        var map = settings(
            height: 267, radius: 24,
            [
                (.network, 14, 16, 121, 40), (.thermal, 141, 16, 121, 40), (.memory, 14, 122, 66, 60),
                (.disk, 196, 122, 66, 60), (.cpu, 86, 122, 49, 131), (.gpu, 141, 122, 49, 131)
            ],
            power: DrawingPane(14, 62, 248, 54, 20),
            fans: [DrawingFan(47, 223, 30), DrawingFan(229, 223, 30)],
            pipe: DrawingPath(47, 224).line(92, 224).move(184, 224).line(229, 224),
            standHeight: 23
        )
        map.stand = DrawingPath(99, 266).line(177, 266).line(182, 283).corner(183, 288, 178, 288)
            .line(98, 288).corner(93, 288, 94, 283).closed()
        map.camera = box(136, 6, 4, 4)
        return map
    }()
}
