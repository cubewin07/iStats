import SwiftUI

/// The icons of the boards that are not drawn step by step in `PartIcon`: their paths as they are written in
/// `lib.js` (`I`) and `appdata.js` (`ICO`), so that they can be compared with them. In a square of 24.
extension PartIcon {
    /// One shape of an icon.
    struct Mark {
        enum Shape {
            case path(String)
            case rect(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)
            case circle(CGFloat, CGFloat, CGFloat)
        }

        enum Finish: Equatable {
            /// As wide as the whole icon asks for.
            case line
            /// With a width of its own.
            case wide(CGFloat)
            case filled
            case filledLine
        }

        let shape: Shape
        var finish = Finish.line

        init(_ shape: Shape, _ finish: Finish = .line) {
            self.shape = shape
            self.finish = finish
        }

        var outline: CGPath {
            switch shape {
            case .path(let text): return SVGPath.path(text)
            case .rect(let x, let y, let width, let height, let radius):
                return Painter.rounded(CGRect(x: x, y: y, width: width, height: height), radius)
            case .circle(let x, let y, let radius):
                return CGPath(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius), transform: nil)
            }
        }

        func width(_ usual: CGFloat) -> CGFloat? {
            switch finish {
            case .line, .filledLine: return usual
            case .wide(let width): return width
            case .filled: return nil
            }
        }

        var isFilled: Bool { finish == .filled || finish == .filledLine }
    }

    var marks: [Mark] {
        switch self {
        case .plug, .mac, .down, .up, .cross: return []
        case .grid:
            return [
                .init(.rect(4, 4, 7, 7, 1.5)), .init(.rect(13, 4, 7, 7, 1.5)), .init(.rect(4, 13, 7, 7, 1.5)), .init(.rect(13, 13, 7, 7, 1.5)),
            ]
        case .cpu:
            return [
                .init(.rect(6, 6, 12, 12, 2)), .init(.rect(10, 10, 4, 4, 0.6)),
                .init(.path("M9 3v3M15 3v3M9 18v3M15 18v3M3 9h3M3 15h3M18 9h3M18 15h3")),
            ]
        case .memory:
            return [
                .init(.path("M3 8a1.5 1.5 0 0 1 1.5-1.5h15A1.5 1.5 0 0 1 21 8v8H3z")),
                .init(.path("M7 10v3M12 10v3M17 10v3M6 16v2.5M10 16v2.5M14 16v2.5M18 16v2.5")),
            ]
        case .gpu:
            return [.init(.path("M12 3l8 4.5v9L12 21l-8-4.5v-9z")), .init(.path("M12 12l8-4.5M12 12v9M12 12L4 7.5"))]
        case .thermal:
            return [.init(.path("M14 14.2V5a2 2 0 1 0-4 0v9.2a4 4 0 1 0 4 0z")), .init(.path("M12 9v8"))]
        case .fan:
            return [
                .init(.circle(12, 12, 1.8)),
                .init(.path("""
                    M12 10.2C11 7 12.5 3.5 15.5 3.8c2.6.3 2.300 4.600-2 6.900M13.700 12.600c3.200-.9 6.500.8 6.100 3.800-.4 2.600-4.700 2-6.800-2.300\
                    M11.400 13.700c.8 3.200-1 6.500-4 6-2.600-.5-1.900-4.800 2.500-6.700M10.300 11.400C7.100 12.200 3.900 10.300 4.400 7.300c.5-2.500 4.800-1.700 6.600 2.700
                    """)),
            ]
        case .network:
            return [
                .init(.path("M3.500 9.500a12 12 0 0 1 17 0M6.500 12.800a7.800 7.800 0 0 1 11 0M9.500 16a3.600 3.600 0 0 1 5 0")),
                .init(.circle(12, 19, 0.8), .filledLine),
            ]
        case .disk:
            return [
                .init(.rect(3.5, 13, 17, 7, 2)), .init(.path("M4 14l2.600-8.200A2 2 0 0 1 8.500 4.500h7a2 2 0 0 1 1.900 1.300L20 14")),
                .init(.path("M16.500 16.500h.01M13.500 16.500h.01"), .wide(2.2)),
            ]
        case .battery:
            return [.init(.rect(2.5, 7.5, 16.5, 9, 2.5)), .init(.path("M21.500 10.500v3")), .init(.rect(5, 10, 8.5, 4, 1), .filled)]
        case .bolt: return [.init(.path("M13 3L5.500 13.500H12L11 21l7.500-10.500H12z"), .filledLine)]
        case .pin: return [.init(.path("M9 4h6l-.8 6 2.800 3H7l2.800-3zM12 13v7"))]
        case .more: return [.init(.path("M6 12h.01M12 12h.01M18 12h.01"), .wide(2.6))]
        case .pause: return [.init(.path("M9 6v12M15 6v12"), .wide(2.4))]
        case .play: return [.init(.path("M8 5.500l10 6.500-10 6.500z"), .filledLine)]
        case .gear:
            return [
                .init(.circle(12, 12, 3)),
                .init(.path("M12 3.500v2.300M12 18.200v2.300M3.500 12h2.300M18.200 12h2.300M6 6l1.600 1.600M16.400 16.400L18 18M6 18l1.600-1.600M16.400 7.600L18 6")),
            ]
        case .info: return [.init(.circle(12, 12, 8.5)), .init(.path("M12 11v5M12 8h.01"))]
        case .search: return [.init(.circle(11, 11, 6)), .init(.path("M15.500 15.500L20 20"))]
        case .warn: return [.init(.path("M12 4.500l8.500 15h-17zM12 10v4.500M12 17h.01"))]
        case .check: return [.init(.path("M5 12.500l4.500 4.500L19 7.500"))]
        case .plus: return [.init(.path("M12 5v14M5 12h14"))]
        case .unfold: return [.init(.path("M6 9l6 6 6-6"))]
        case .macOS: return [.init(.path("M6 6h12v9H6zM4 18h16"))]
        case .copy: return [.init(.rect(8.5, 8.5, 11, 11, 2)), .init(.path("M15 5.500H6.500A2 2 0 0 0 4.500 7.500V15"))]
        case .bell:
            return [.init(.path("M6 16.500h12l-1.500-2.500v-3.500a4.500 4.500 0 0 0-9 0V14zM10.300 19.500a2 2 0 0 0 3.400 0"))]
        case .menubar: return [.init(.rect(3, 5, 18, 14, 2)), .init(.path("M3 9h18M14 7h.01M17 7h.01"))]
        case .eject: return [.init(.path("M12 5.500l6.500 7.500h-13zM5.500 17.500h13"))]
        case .folder:
            return [.init(.path("M3.500 7a1.500 1.500 0 0 1 1.500-1.500h4l2 2.500h8a1.500 1.500 0 0 1 1.500 1.500V17a1.500 1.500 0 0 1-1.500 1.500H5A1.500 1.500 0 0 1 3.500 17z"))]
        case .everythingElse: return [.init(.path("M5 5h5v5H5zM14 5h5v5h-5zM5 14h5v5H5zM14 14h5v5h-5z"))]
        }
    }

    /// Drawn in the colour of the text around it.
    func view(_ style: Cutaway.Icon) -> some View { view(size: style.size, lineWidth: style.lineWidth) }

    @ViewBuilder
    func view(size: CGFloat, lineWidth: CGFloat) -> some View {
        let shapes = marks.isEmpty ? [(path(in: CGRect(x: 0, y: 0, width: 24, height: 24)), Optional(lineWidth), false)]
            : marks.map { ($0.outline, $0.width(lineWidth), $0.isFilled) }
        let place = CGAffineTransform(scaleX: size / 24, y: size / 24)
        ZStack {
            ForEach(Array(shapes.enumerated()), id: \.offset) { _, shape in
                let path = Path(shape.0).applying(place)
                if shape.2 { path.fill() }
                if let width = shape.1 { path.stroke(style: StrokeStyle(lineWidth: width * size / 24, lineCap: .round, lineJoin: .round)) }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The path language of SVG, as far as the boards use it: M, L, H, V, C, A with equal radii, and Z.
enum SVGPath {
    static func path(_ text: String) -> CGPath {
        var reader = Reader(text)
        let path = CGMutablePath()
        var command: Character = "M"
        var last = CGPoint.zero
        while let next = reader.next(after: command) {
            command = next
            let isRelative = command.isLowercase
            let origin = isRelative ? last : .zero
            func point() -> CGPoint? {
                guard let x = reader.number(), let y = reader.number() else { return nil }
                return CGPoint(x: origin.x + x, y: origin.y + y)
            }
            switch command.uppercased() {
            case "M":
                guard let end = point() else { return path }
                path.move(to: end)
                last = end
                // More points after the first are lines.
                command = isRelative ? "l" : "L"
            case "L":
                guard let end = point() else { return path }
                path.addLine(to: end)
                last = end
            case "H":
                guard let x = reader.number() else { return path }
                last.x = origin.x + x
                path.addLine(to: last)
            case "V":
                guard let y = reader.number() else { return path }
                last.y = origin.y + y
                path.addLine(to: last)
            case "C":
                guard let control1 = point(), let control2 = point(), let end = point() else { return path }
                path.addCurve(to: end, control1: control1, control2: control2)
                last = end
            case "A":
                guard let radius = reader.number(), reader.number() != nil, reader.number() != nil,
                      let isLarge = reader.number(), let isClockwise = reader.number(), let end = point() else { return path }
                arc(path, from: last, to: end, radius: radius, isLarge: isLarge != 0, isClockwise: isClockwise != 0)
                last = end
            case "Z":
                path.closeSubpath()
                last = path.currentPoint
            default: return path
            }
        }
        return path
    }

    private static func arc(_ path: CGMutablePath, from start: CGPoint, to end: CGPoint, radius: CGFloat, isLarge: Bool, isClockwise: Bool) {
        let across = CGVector(dx: end.x - start.x, dy: end.y - start.y), distance = hypot(across.dx, across.dy)
        guard distance > 0, radius > 0 else { return path.addLine(to: end) }
        // Too small to reach both ends: just large enough.
        let radius = max(radius, distance / 2)
        let height = max(0, radius * radius - distance * distance / 4).squareRoot() * (isLarge == isClockwise ? -1 : 1)
        let center = CGPoint(
            x: (start.x + end.x) / 2 - across.dy / distance * height, y: (start.y + end.y) / 2 + across.dx / distance * height)
        // The y axis points down here, so what looks clockwise counts up.
        path.addArc(
            center: center, radius: radius, startAngle: atan2(start.y - center.y, start.x - center.x),
            endAngle: atan2(end.y - center.y, end.x - center.x), clockwise: !isClockwise)
    }

    private struct Reader {
        private let text: [Character]
        private var index = 0

        init(_ text: String) { self.text = Array(text) }

        private mutating func skipSpaces() {
            while index < text.count, text[index] == " " || text[index] == "," || text[index] == "\n" { index += 1 }
        }

        /// The next command, or the same one again if numbers follow.
        mutating func next(after command: Character) -> Character? {
            skipSpaces()
            guard index < text.count else { return nil }
            guard text[index].isLetter else { return command.uppercased() == "Z" ? nil : command }
            defer { index += 1 }
            return text[index]
        }

        mutating func number() -> CGFloat? {
            skipSpaces()
            let start = index
            var hasPoint = false
            while index < text.count {
                let character = text[index]
                if character == "-" { if index > start { break } } else if character == "." {
                    if hasPoint { break }
                    hasPoint = true
                } else if !character.isNumber { break }
                index += 1
            }
            return Double(String(text[start..<index])).map { CGFloat($0) }
        }
    }
}
