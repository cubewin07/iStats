import Foundation

/// Where each core sits in the CPU picture, for any number of cores. An illustration, not the real chip.
/// The measures are those of the boards `A-CPU` (12 cores) and `A-CPU-Many` (24 cores).
public struct CoreArrangement: Equatable, Hashable, Sendable {
    public enum Group: String, Sendable, Hashable { case efficiency, performance, all }

    public struct Cluster: Equatable, Hashable, Sendable {
        public let group: Group
        /// Index of its first core in `CPUSample.perCore`.
        public let firstCore: Int
        public let coreCount: Int
        public let grid: CellGrid

        public var left: Double { grid.originX }
        public var right: Double { grid.cell(grid.columns - 1).maxX }
    }

    public static let paneWidth = 392.0
    public static let paneHeight = 216.0
    /// Above this, cells are too small for a name and a number.
    public static let labelledCores = 16

    public let clusters: [Cluster]
    public let showsLabels: Bool
    private let paneHeight: Double

    public var coreCount: Int { clusters.reduce(0) { $0 + $1.coreCount } }

    /// Without both kinds of core, or if their numbers do not add up, all cores form one group.
    /// - Parameter paneHeight: Less than on the board where the screen is low. The cells get lower, not narrower.
    public init(coreCount: Int, efficiencyCores: Int? = nil, performanceCores: Int? = nil, paneHeight: Double = Self.paneHeight) {
        self.paneHeight = paneHeight
        let loss = Self.paneHeight - paneHeight
        let hasLabels = coreCount <= Self.labelledCores
        let labelled = Self.clusters(coreCount, efficiencyCores, performanceCores, (hasLabels ? Style.labelled : .small).lower(by: loss))
        // In a low pane many cores are too narrow for a name and a number.
        showsLabels = hasLabels && !(loss > 0 && labelled.contains { $0.grid.cell(0).width < Style.lowestWidth })
        clusters = showsLabels == hasLabels ? labelled : Self.clusters(coreCount, efficiencyCores, performanceCores, Style.small.lower(by: loss))
    }

    private static func clusters(_ coreCount: Int, _ efficiencyCores: Int?, _ performanceCores: Int?, _ style: Style) -> [Cluster] {
        guard coreCount > 0 else { return [] }
        if let small = efficiencyCores, let large = performanceCores, small > 0, large > 0, small + large == coreCount {
            let choice = Self.bestColumns(small: small, large: large, style)
            let width = style.smallWidth(choice.small, choice.large)
            let smallWidth = (Double(choice.small) * (width + 0.01).rounded(.down) + Double(choice.small - 1) * style.gap)
            let start = style.left + smallWidth + style.clusterGap
            return [
                Self.cluster(.efficiency, 0, small, choice.small, style.left, smallWidth, style),
                Self.cluster(.performance, small, large, choice.large, start, style.left + style.width - start, style),
            ]
        } else {
            let columns = (1...coreCount).min {
                style.cost(of: coreCount, columns: $0, width: style.singleWidth($0), like: style.largeShape)
                    < style.cost(of: coreCount, columns: $1, width: style.singleWidth($1), like: style.largeShape)
            } ?? 1
            return [Self.cluster(.all, 0, coreCount, columns, style.left, style.width, style)]
        }
    }

    /// The same cores in a pane of another height.
    public func fitting(paneHeight: Double) -> CoreArrangement {
        guard paneHeight != self.paneHeight else { return self }
        func count(_ group: Group) -> Int? { clusters.first { $0.group == group }?.coreCount }
        return CoreArrangement(
            coreCount: coreCount, efficiencyCores: count(.efficiency), performanceCores: count(.performance), paneHeight: paneHeight)
    }

    public func cell(ofCore index: Int) -> CellGrid.Cell? {
        guard let cluster = clusters.first(where: { index >= $0.firstCore && index < $0.firstCore + $0.coreCount }) else { return nil }
        return cluster.grid.cell(index - cluster.firstCore)
    }

    public func group(ofCore index: Int) -> Group? {
        clusters.first { index >= $0.firstCore && index < $0.firstCore + $0.coreCount }?.group
    }

    public enum Direction: Sendable, CaseIterable { case left, right, up, down }

    /// The core beside another one, also across the gap between the groups. Nil at the edge.
    public func neighbor(ofCore index: Int, toward direction: Direction) -> Int? {
        guard let from = cell(ofCore: index) else { return nil }
        let isSideways = direction == .left || direction == .right
        let sign = direction == .left || direction == .up ? -1.0 : 1.0
        func distance(_ other: CellGrid.Cell) -> (along: Double, across: Double) {
            let x = other.x + other.width / 2 - from.x - from.width / 2, y = other.y + other.height / 2 - from.y - from.height / 2
            return isSideways ? (x * sign, abs(y)) : (y * sign, abs(x))
        }
        return (0..<coreCount).compactMap { core -> (core: Int, along: Double, across: Double)? in
            guard core != index, let other = cell(ofCore: core) else { return nil }
            let overlaps = isSideways ? other.y < from.maxY && from.y < other.maxY : other.x < from.maxX && from.x < other.maxX
            let distance = distance(other)
            return overlaps && distance.along > 0.5 ? (core, distance.along, distance.across) : nil
        }
        .min { ($0.along, $0.across, $0.core) < ($1.along, $1.across, $1.core) }?.core
    }

    // MARK: - Choosing rows and columns

    private struct Style {
        let left: Double, top: Double, width: Double, height: Double
        let gap: Double, clusterGap: Double, radius: Double
        /// Width of a performance cell compared with an efficiency cell.
        let ratio: Double
        /// Height by width of the cells on the board.
        let smallShape: Double, largeShape: Double
        /// "P12" and "100" need this much room side by side.
        let minimumWidth: Double
        /// "Efficiency" and "100%" need this much room side by side.
        static let titleWidth = 86.0
        /// Lower cells leave the curve no room below the number.
        static let curveHeight = 44.0

        static let labelled = Style(
            left: 14, top: 42, width: 360, height: 159, gap: 6, clusterGap: 14, radius: 13,
            ratio: 67.2 / 63, smallShape: 49 / 63, largeShape: 77 / 67.2, minimumWidth: 60)
        static let small = Style(
            left: 14, top: 42, width: 367.2, height: 164, gap: 4, clusterGap: 12, radius: 11,
            ratio: 63.3 / 43, smallShape: 38 / 43, largeShape: 38 / 63.3, minimumWidth: 10)

        /// "P9" and "44" still fit side by side.
        static let lowestWidth = 46.0

        /// Lower cells may be narrower too, so that they fit into fewer rows.
        func lower(by loss: Double) -> Style {
            guard loss > 0 else { return self }
            return Style(
                left: left, top: top, width: width, height: max(1, height - loss), gap: gap, clusterGap: clusterGap, radius: radius,
                ratio: ratio, smallShape: smallShape, largeShape: largeShape, minimumWidth: min(minimumWidth, 50))
        }

        func smallWidth(_ small: Int, _ large: Int) -> Double {
            (width - clusterGap - Double(small + large - 2) * gap) / (Double(small) + Double(large) * ratio)
        }

        func singleWidth(_ columns: Int) -> Double { (width - Double(columns - 1) * gap) / Double(columns) }

        /// How far the cells are from the shape on the board. Empty places and names that do not fit count too.
        func cost(of cores: Int, columns: Int, width: Double, like shape: Double) -> Double {
            guard width > 1 else { return .infinity }
            let rows = (cores + columns - 1) / columns
            let cellHeight = (height - Double(rows - 1) * gap) / Double(rows)
            // A name and a number are 21 pt high, and the line below them needs some room.
            guard cellHeight >= (minimumWidth > 20 ? 34 : 6) else { return 1_000 + Double(rows) }
            let empty = Double(rows * columns - cores)
            let cluster = Double(columns) * width + Double(columns - 1) * gap
            return abs(log(cellHeight / width / shape)) + empty * 0.5
                + (width < minimumWidth ? 100 + minimumWidth - width : 0)
                + (cluster < Self.titleWidth ? 5 : 0)
                + (minimumWidth > 20 ? max(0, Self.curveHeight - cellHeight) * 0.2 : 0)
        }
    }

    private static func bestColumns(small: Int, large: Int, _ style: Style) -> (small: Int, large: Int) {
        var best = (small: 1, large: 1), lowest = Double.infinity
        for a in 1...small {
            for b in 1...large {
                let width = style.smallWidth(a, b)
                let cost = style.cost(of: small, columns: a, width: width, like: style.smallShape)
                    + style.cost(of: large, columns: b, width: width * style.ratio, like: style.largeShape)
                if cost < lowest { lowest = cost; best = (a, b) }
            }
        }
        return best
    }

    private static func cluster(
        _ group: Group, _ first: Int, _ count: Int, _ columns: Int, _ x: Double, _ width: Double, _ style: Style
    ) -> Cluster {
        let rows = (count + columns - 1) / columns
        // The boards use a gap of 6 or 5, whichever gives whole cells.
        let gap = [style.gap, style.gap - 1].first {
            (style.height - Double(rows - 1) * $0).truncatingRemainder(dividingBy: Double(rows)) == 0
        } ?? style.gap
        return Cluster(group: group, firstCore: first, coreCount: count, grid: CellGrid(
            x: x, y: style.top, width: width, height: style.height,
            columns: columns, rows: rows, gapX: style.gap, gapY: gap, cornerRadius: style.radius
        ))
    }
}

/// The last minute of a reading as a calm line for a small cell.
public enum MinuteCurve {
    public static let seconds = 60.0
    public static let pointCount = 24

    /// One point of the line: `x` from 0 (a minute ago) to 1 (now).
    public struct Point: Equatable, Sendable {
        public let x: Double
        public let value: Double

        public init(x: Double, value: Double) {
            self.x = x
            self.value = value
        }
    }

    /// Averages neighbouring seconds like the drawings do, and ends exactly at the last reading.
    /// Starts where the readings start: time without readings stays empty.
    public static func points(_ readings: [(secondsAgo: Double, value: Double)]) -> [Point] {
        let known = readings.filter { $0.value.isFinite && $0.secondsAgo >= 0 && $0.secondsAgo <= seconds }
        guard let last = known.min(by: { $0.secondsAgo < $1.secondsAgo }),
              let oldest = known.map(\.secondsAgo).max(), oldest > last.secondsAgo else { return [] }
        let step = seconds / Double(pointCount - 1)
        let spread = 1.7 * step
        var points: [Point] = []
        for index in 0..<pointCount {
            let secondsAgo = seconds - Double(index) * step
            // The readings rarely start on a point, so the first one may lie just before them.
            guard secondsAgo < oldest + step else { continue }
            if index == pointCount - 1 {
                points.append(Point(x: 1, value: last.value))
                continue
            }
            var sum = 0.0, weights = 0.0
            for reading in known {
                let distance = (reading.secondsAgo - secondsAgo) / spread
                guard abs(distance) < 3 else { continue }
                let weight = exp(-distance * distance / 2)
                sum += reading.value * weight
                weights += weight
            }
            // A pause longer than the averaging leaves no weight: keep the line where it was.
            points.append(Point(x: Double(index) / Double(pointCount - 1), value: weights > 0 ? sum / weights : points.last?.value ?? last.value))
        }
        return points
    }
}
