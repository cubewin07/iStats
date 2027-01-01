import CoreGraphics
import Foundation

/// A temperature reading at a place in the drawn Mac.
public struct HeatReading: Sendable, Equatable {
    public let point: CGPoint
    public let celsius: Double
    /// What this sensor read when the surroundings were drawn. They warm and cool along with it.
    public let reference: Double?

    public init(x: Double, y: Double, celsius: Double, reference: Double? = nil) {
        point = CGPoint(x: x, y: y)
        self.celsius = celsius
        self.reference = reference
    }
}

/// A closed line of equal temperature.
///
/// Rings around warmer areas and rings around cooler ones run in opposite directions, so a filled band
/// keeps its holes with the usual nonzero rule. Rings that reach the case close outside it: clip to the outline.
public struct HeatContour: Sendable, Equatable {
    public let celsius: Double
    /// Each ring is closed: its last point connects to its first, which is not repeated.
    public let rings: [[CGPoint]]
}

/// What the Mac picture draws under its parts.
public struct HeatContours: Sendable, Equatable {
    /// From cool to hot. Each covers everything warmer than its level, so later ones lie on top.
    public let bands: [HeatContour]
    /// The fine line every 5 degrees.
    public let lines: [HeatContour]
}

/// Smooth heat between the sensors: `field` and `contour` in the reference drawing's `art.js`.
///
/// It differs from the drawing where that broke the rules: it meets every reading, it is never hotter than
/// the hottest reading, and the surroundings follow the sensors near them instead of being fixed temperatures.
///
/// Field and contours of one Mac take 0.2 to 0.35 ms in a release build on an M4 Pro, 0.55 ms at 100 °C.
public struct HeatField: Sendable, Equatable {
    /// The case where nothing warms it.
    public static let edgeCelsius = 27.0
    static let firstBand = 28.0
    static let bandStep = 1.25
    static let firstLine = 33.0
    static let lineStep = 5.0
    /// A band is coloured slightly warmer than its lower limit.
    public static let bandColorOffset = 0.6
    /// The heat colours end here, so warmer bands would look the same.
    static let lastColorCelsius = 70.0
    /// Readings nearer than this cannot be told apart.
    private static let samePlace = 1.0

    public let size: CGSize
    public let hottest: Double
    public let coolest: Double
    private let bumps: [Bump]
    private let sensors: [CGPoint]

    /// A round rise or dip that fades out over `spread`.
    private struct Bump: Sendable, Equatable {
        var x, y, spread, weight: Double

        func along(_ distance: Double) -> Double { exp(-distance * distance / (2 * spread * spread)) }
        func value(x px: Double, y py: Double) -> Double { along(px - x) * along(py - y) }
    }

    /// - Parameters:
    ///   - readings: Sensors in case coordinates. Of two at the same place, the hotter counts.
    ///   - surroundings: Places without a sensor, with their temperature when every sensor is at its
    ///     `reference`. They need at least one reading with a reference, or they are left out.
    ///   - spread: How far a reading reaches, in points.
    /// - Returns: nil without readings. The case is then drawn in its coolest colour, without contours.
    public init?(
        readings: [HeatReading],
        surroundings: [HeatReading],
        size: CGSize,
        spread: Double
    ) {
        let readings = Self.distinct(readings)
        guard let hottest = readings.map(\.celsius).max(), let lowest = readings.map(\.celsius).min(),
              spread > 0, size.width > 0, size.height > 0 else { return nil }
        let coolest = min(Self.edgeCelsius, lowest)
        self.size = size
        sensors = readings.map(\.point)
        self.hottest = hottest
        self.coolest = coolest

        let corners = [(0, 0), (size.width, 0), (0, size.height), (size.width, size.height)]
            .map { HeatReading(x: $0.0, y: $0.1, celsius: coolest) }
        let around = surroundings.compactMap { place in
            Self.follow(place, readings: readings, coolest: coolest, hottest: hottest)
        }
        // The small damping keeps the field calm, but it then misses the readings by up to 1.2 degrees.
        let broad = Self.solve(
            Self.grouped(readings, within: spread / 4) + around + corners,
            spreads: nil, spread: spread, damping: 0.02
        ) { $0.celsius - coolest }

        // Narrow bumps close that gap without reaching the neighbouring readings.
        let spreads = readings.enumerated().map { index, reading in
            let nearest = readings.enumerated().filter { $0.offset != index }
                .map { Self.distance($0.element, reading) }.min() ?? .infinity
            return min(spread / 2, nearest / 3)
        }
        let narrow = Self.solve(readings, spreads: spreads, spread: spread, damping: 0) { reading in
            reading.celsius - coolest - Self.sum(broad, x: reading.point.x, y: reading.point.y)
        }
        bumps = broad + narrow
    }

    /// The temperature at a place in the case.
    public func celsius(at point: CGPoint) -> Double {
        limited(Self.sum(bumps, x: point.x, y: point.y))
    }

    /// - Parameter step: Grid size in points. The drawing uses 7.
    public func contours(step: Double = 7) -> HeatContours {
        let grid = Grid(field: self, step: max(1, step))
        var bands: [HeatContour] = [], lines: [HeatContour] = []
        var level = Self.firstBand
        while level < hottest {
            bands.append(HeatContour(celsius: level, rings: grid.rings(at: level)))
            if level + Self.bandColorOffset >= Self.lastColorCelsius { break }
            level += Self.bandStep
        }
        level = Self.firstLine
        while level <= hottest - 2 {
            // A line around a place without a sensor would show an edge that nobody measured.
            let rings = grid.rings(at: level).filter { ring in
                let xs = ring.map(\.x), ys = ring.map(\.y)
                guard let left = xs.min(), let right = xs.max(), let top = ys.min(), let bottom = ys.max() else { return false }
                return sensors.contains { left <= $0.x && $0.x <= right && top <= $0.y && $0.y <= bottom }
            }
            lines.append(HeatContour(celsius: level, rings: rings))
            level += Self.lineStep
        }
        return HeatContours(bands: bands, lines: lines)
    }

    /// Whether the contours need calculating again: a sensor moved by at least 1 °C, came or went.
    ///
    /// - Parameter drawn: The readings behind the contours on screen, **not** the previous readings.
    ///   Otherwise a slow rise would never be drawn.
    public static func needsUpdate<Key: Hashable>(drawn: [Key: Double], now: [Key: Double]) -> Bool {
        let drawn = drawn.filter { $0.value.isFinite }, now = now.filter { $0.value.isFinite }
        guard drawn.count == now.count else { return true }
        return now.contains { key, celsius in
            guard let old = drawn[key] else { return true }
            return abs(celsius - old) >= 1 - 1e-9
        }
    }

    // MARK: - Fitting

    private func limited(_ rise: Double) -> Double { min(hottest, max(coolest, coolest + rise)) }

    private static func sum(_ bumps: [Bump], x: Double, y: Double) -> Double {
        bumps.reduce(0) { $0 + $1.weight * $1.value(x: x, y: y) }
    }

    private static func distance(_ a: HeatReading, _ b: HeatReading) -> Double {
        hypot(a.point.x - b.point.x, a.point.y - b.point.y)
    }

    private static func distinct(_ readings: [HeatReading]) -> [HeatReading] {
        readings.filter { $0.celsius.isFinite && $0.point.x.isFinite && $0.point.y.isFinite }
            .sorted { $0.celsius > $1.celsius }
            .reduce(into: []) { kept, reading in
                if !kept.contains(where: { distance($0, reading) < samePlace }) { kept.append(reading) }
            }
    }

    /// A place without a sensor keeps its share of the warmth of the sensors around it, the nearest first.
    /// Following the hottest sensor instead would heat places next to a cool part.
    private static func follow(
        _ place: HeatReading, readings: [HeatReading], coolest: Double, hottest: Double
    ) -> HeatReading? {
        var weights = 0.0, now = 0.0, reference = 0.0
        for reading in readings {
            guard let drawn = reading.reference else { continue }
            let weight = 1 / max(1, pow(distance(reading, place), 2))
            weights += weight
            now += weight * (reading.celsius - coolest)
            reference += weight * (drawn - edgeCelsius)
        }
        guard weights > 0, reference > 0 else { return nil }
        let share = min(2, max(0, (place.celsius - edgeCelsius) * weights / reference))
        return HeatReading(
            x: place.point.x, y: place.point.y, celsius: min(hottest, coolest + share * now / weights)
        )
    }

    /// One average reading for sensors that sit close together. Fitted one by one, a small distance with a
    /// large difference would throw the field far up and down around them.
    private static func grouped(_ readings: [HeatReading], within limit: Double) -> [HeatReading] {
        var groups: [[HeatReading]] = []
        for reading in readings {
            if let index = groups.firstIndex(where: { distance($0[0], reading) < limit }) {
                groups[index].append(reading)
            } else {
                groups.append([reading])
            }
        }
        return groups.map { group in
            let count = Double(group.count)
            return HeatReading(
                x: group.map(\.point.x).reduce(0, +) / count,
                y: group.map(\.point.y).reduce(0, +) / count,
                celsius: group.map(\.celsius).reduce(0, +) / count
            )
        }
    }

    /// Weights so that the bumps add up to `value` at every point (Gauss-Jordan with pivoting).
    private static func solve(
        _ points: [HeatReading], spreads: [Double]?, spread: Double, damping: Double,
        value: (HeatReading) -> Double
    ) -> [Bump] {
        var bumps = points.indices.map {
            Bump(x: points[$0].point.x, y: points[$0].point.y, spread: spreads?[$0] ?? spread, weight: 0)
        }
        let count = points.count
        var rows = points.indices.map { row in
            bumps.indices.map { column in
                bumps[column].value(x: bumps[row].x, y: bumps[row].y) + (row == column ? damping : 0)
            } + [value(points[row])]
        }
        for column in 0..<count {
            let pivot = (column..<count).max { abs(rows[$0][column]) < abs(rows[$1][column]) } ?? column
            rows.swapAt(column, pivot)
            guard abs(rows[column][column]) > 1e-12 else { continue }
            for row in 0..<count where row != column {
                let factor = rows[row][column] / rows[column][column]
                guard factor != 0 else { continue }
                for index in column...count { rows[row][index] -= factor * rows[column][index] }
            }
        }
        for index in 0..<count where abs(rows[index][index]) > 1e-12 {
            bumps[index].weight = rows[index][count] / rows[index][index]
        }
        return bumps
    }

    // MARK: - Contours

    /// The field on a grid that reaches one step past the case, inside a cold rim that closes every ring.
    private struct Grid {
        let step: Double
        let columns: Int
        let rows: Int
        let values: [Double]

        init(field: HeatField, step: Double) {
            self.step = step
            columns = Int((field.size.width / step).rounded(.up)) + 5
            rows = Int((field.size.height / step).rounded(.up)) + 5
            // A bump is a product of one factor per axis, so the slow part is only needed per row and column.
            var rises = [Double](repeating: 0, count: columns * rows)
            for bump in field.bumps {
                let across = (0..<columns).map { bump.along(Double($0 - 2) * step - bump.x) }
                for row in 0..<rows {
                    let factor = bump.weight * bump.along(Double(row - 2) * step - bump.y)
                    for column in 0..<columns { rises[row * columns + column] += factor * across[column] }
                }
            }
            values = rises.map(field.limited)
        }

        func isRim(_ column: Int, _ row: Int) -> Bool {
            column == 0 || row == 0 || column == columns - 1 || row == rows - 1
        }

        func value(_ column: Int, _ row: Int, level: Double) -> Double {
            isRim(column, row) ? level - 6 : values[row * columns + column]
        }

        /// Marching squares. An edge of the grid is numbered `2 * node`, plus 1 when it runs downwards.
        func rings(at level: Double) -> [[CGPoint]] {
            var next = [Int](repeating: -1, count: 2 * columns * rows)
            var starts: [Int] = []
            func link(_ from: Int, _ to: Int) {
                next[from] = to
                starts.append(from)
            }
            for row in 0..<(rows - 1) {
                for column in 0..<(columns - 1) {
                    let node = row * columns + column
                    let hot = (value(column, row, level: level) > level ? 8 : 0)
                        | (value(column + 1, row, level: level) > level ? 4 : 0)
                        | (value(column + 1, row + 1, level: level) > level ? 2 : 0)
                        | (value(column, row + 1, level: level) > level ? 1 : 0)
                    let top = 2 * node, bottom = 2 * (node + columns), left = 2 * node + 1, right = 2 * (node + 1) + 1
                    switch hot {
                    case 1: link(left, bottom)
                    case 2: link(bottom, right)
                    case 3: link(left, right)
                    case 4: link(right, top)
                    case 5: link(left, top); link(right, bottom)
                    case 6: link(bottom, top)
                    case 7: link(left, top)
                    case 8: link(top, left)
                    case 9: link(top, bottom)
                    case 10: link(top, right); link(bottom, left)
                    case 11: link(top, right)
                    case 12: link(right, left)
                    case 13: link(right, bottom)
                    case 14: link(bottom, left)
                    default: break
                    }
                }
            }
            var rings: [[CGPoint]] = []
            for start in starts where next[start] >= 0 {
                var ring: [CGPoint] = [], edge = start
                while next[edge] >= 0 {
                    ring.append(crossing(edge, level: level))
                    let following = next[edge]
                    next[edge] = -1
                    edge = following
                }
                rings.append(ring)
            }
            return rings
        }

        private func crossing(_ edge: Int, level: Double) -> CGPoint {
            let node = edge / 2, down = edge % 2 == 1
            let column = node % columns, row = node / columns
            let from = value(column, row, level: level)
            let to = down ? value(column, row + 1, level: level) : value(column + 1, row, level: level)
            let share = (level - from) / (to - from)
            return CGPoint(
                x: (Double(column - 2) + (down ? 0 : share)) * step,
                y: (Double(row - 2) + (down ? share : 0)) * step
            )
        }
    }
}
