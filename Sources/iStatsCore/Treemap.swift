import CoreGraphics
import Foundation

/// Blocks whose areas stand for amounts, as close to squares as possible.
public enum Treemap {
    /// The smallest block that still holds an icon and a short name.
    public static let smallestSize = CGSize(width: 64, height: 30)

    public struct Item: Sendable, Equatable {
        public let id: String
        public let value: Double

        public init(id: String, value: Double) {
            self.id = id
            self.value = value
        }
    }

    public struct Block: Sendable, Equatable {
        /// Nil for the block that holds everything else.
        public let id: String?
        public let value: Double
        public let frame: CGRect
        /// False if a block had to be drawn larger than its share to be readable at all.
        public let isToScale: Bool
    }

    /// Fills `rect` exactly, largest first and everything else last. Items too small for a block of their own join
    /// everything else.
    /// - Parameters:
    ///   - other: An amount that belongs to no item, such as what iStats may not read.
    ///   - preferred: A small block grows to this size, as on the boards, where its neighbours can give the room.
    ///   - gap: The part of every block that stays empty at its right and lower edge, so that a full row is as wide as drawn.
    public static func blocks(
        items: [Item], other: Double = 0, in rect: CGRect, smallest: CGSize = smallestSize, preferred: CGSize = .zero, gap: CGFloat = 0
    ) -> [Block] {
        guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { return [] }
        let items = items.filter { $0.value.isFinite && $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.id < $1.id }
        let other = other.isFinite ? max(0, other) : 0
        let total = items.reduce(other) { $0 + $1.value }
        guard total > 0, total.isFinite else { return [] }
        guard let largest = items.first else {
            return [Block(id: nil, value: total, frame: rect, isToScale: true)]
        }
        if items.count == 1, other == 0 {
            return [Block(id: largest.id, value: largest.value, frame: rect, isToScale: true)]
        }

        // More blocks than this cannot fit, whatever their shape.
        let most = Double(rect.width * rect.height) / max(1, Double(smallest.width * smallest.height))
        var count = min(items.count, max(1, Int(min(most, 1_000))))
        while count > 0 {
            let rest = items.dropFirst(count).reduce(other) { $0 + $1.value }
            let values = items.prefix(count).map(\.value) + (rest > 0 ? [rest] : [])
            func isReadable(_ frames: [CGRect]) -> Bool {
                frames.allSatisfy { $0.width >= smallest.width && $0.height >= smallest.height }
            }
            var frames = squarify(values, in: rect, smallest: smallest), isToScale = true
            if preferred != .zero || gap > 0 {
                let roomy = squarify(values, in: rect, smallest: smallest, preferred: preferred, gap: gap)
                if isReadable(roomy) {
                    isToScale = zip(frames, roomy).allSatisfy { abs($0.width - $1.width) <= gap + 0.5 && abs($0.height - $1.height) <= gap + 0.5 }
                    frames = roomy
                }
            }
            if isReadable(frames) {
                if count < fewestNames, let column = columnBesideRest(items, other: other, in: rect, smallest: smallest), column.count > count + 1 {
                    return column
                }
                return zip(values, frames).enumerated().map { index, block in
                    Block(id: index < count ? items[index].id : nil, value: block.0, frame: block.1, isToScale: isToScale)
                }
            }
            count -= 1
        }
        if let column = columnBesideRest(items, other: other, in: rect, smallest: smallest) { return column }
        return largestBesideSliver(largest, rest: total - largest.value, in: rect, smallest: smallest)
            ?? [Block(id: nil, value: total, frame: rect, isToScale: true)]
    }

    /// With fewer apps than this, one large block would say nothing about what fills the area.
    private static let fewestNames = 3

    /// Many small apps, or much that iStats may not read: everything else is larger than any app and would leave hardly
    /// one of them a name. The largest apps stand in a column beside it, each at least as large as a name needs.
    private static func columnBesideRest(_ items: [Item], other: Double, in rect: CGRect, smallest: CGSize) -> [Block]? {
        let shown = items.prefix(min(fewestNames, Int(rect.height / smallest.height)))
        let sum = shown.reduce(0) { $0 + $1.value }, rest = items.dropFirst(shown.count).reduce(other) { $0 + $1.value }
        guard let largest = shown.first, rest > largest.value, rect.width >= smallest.width * 2 else { return nil }
        let share = rect.width * sum / (sum + rest), width = min(max(share, smallest.width), rect.width - smallest.width)
        // The smallest come first: what they need more than their share, the larger ones give.
        var heights: [CGFloat] = [], height = rect.height, left = sum
        for item in shown.reversed() {
            let own = item.id == largest.id ? height : max(smallest.height, height * item.value / left)
            heights.insert(own, at: 0)
            height -= own
            left -= item.value
        }
        guard heights[0] >= smallest.height else { return nil }
        let isToScale = abs(width - share) < 0.5 && zip(shown, heights).allSatisfy { abs($1 - rect.height * $0.value / sum) < 0.5 }
        var y = rect.minY
        var blocks = zip(shown, heights).map { item, height in
            defer { y += height }
            return Block(id: item.id, value: item.value, frame: CGRect(x: rect.minX, y: y, width: width, height: height), isToScale: isToScale)
        }
        blocks.append(Block(
            id: nil, value: rest, frame: CGRect(x: rect.minX + width, y: rect.minY, width: rect.width - width, height: rect.height), isToScale: isToScale))
        return blocks
    }

    /// One app has nearly everything: the rest gets the smallest block instead of hiding that app.
    private static func largestBesideSliver(
        _ largest: Item, rest: Double, in rect: CGRect, smallest: CGSize
    ) -> [Block]? {
        let isWide = rect.width >= rect.height
        let length = isWide ? rect.width : rect.height
        let needed = isWide ? smallest.width : smallest.height
        guard isWide ? rect.height >= smallest.height : rect.width >= smallest.width,
              length >= needed * 2, largest.value > rest else { return nil }
        let (rests, main) = rect.divided(atDistance: needed, from: isWide ? .maxXEdge : .maxYEdge)
        return [
            Block(id: largest.id, value: largest.value, frame: main, isToScale: false),
            Block(id: nil, value: rest, frame: rests, isToScale: false)
        ]
    }

    /// The squarified layout of Bruls, Huizing and van Wijk. All values must be above 0.
    /// - Parameter smallest: A row thinner than this takes one more block, even if a square is then further away.
    /// - Parameter preferred: See `blocks`. It changes the edges, never which blocks stand together.
    private static func squarify(_ values: [Double], in rect: CGRect, smallest: CGSize, preferred: CGSize = .zero, gap: CGFloat = 0) -> [CGRect] {
        var frames: [CGRect] = []
        var free = rect
        var start = 0
        while start < values.count {
            let scale = Double(free.width * free.height) / values[start...].reduce(0, +)
            let side = Double(min(free.width, free.height))
            var end = start + 1
            var worst = worstRatio(values[start..<end], scale: scale, side: side)
            while end < values.count {
                let next = worstRatio(values[start...end], scale: scale, side: side)
                guard next <= worst || isTooThin(values[start..<end], next: values[end], scale: scale, in: free, smallest: smallest) else { break }
                worst = next
                end += 1
            }

            // Every edge is computed once and shared, and the last one is the edge of the area, so blocks neither
            // overlap nor leave a gap.
            let row = values[start..<end]
            let sum = row.reduce(0, +)
            let isWide = free.width >= free.height
            let room = isWide ? free.width : free.height, least = isWide ? preferred.width : preferred.height
            var thickness = room
            if end < values.count {
                thickness = CGFloat(sum * scale / side) + gap
                if least > 0, room >= least * 2 { thickness = min(max(thickness, least), room - least) }
            }
            let far = isWide ? free.minX + thickness : free.minY + thickness
            let from = isWide ? free.minY : free.minX
            let to = isWide ? free.maxY : free.maxX
            let edges = Self.edges(Array(row), from: from, to: to, least: isWide ? preferred.height : preferred.width)
            var near = from
            for edge in edges {
                frames.append(isWide
                    ? CGRect(x: free.minX, y: near, width: far - free.minX, height: edge - near)
                    : CGRect(x: near, y: free.minY, width: edge - near, height: far - free.minY))
                near = edge
            }
            free = isWide
                ? CGRect(x: far, y: free.minY, width: max(0, free.maxX - far), height: free.height)
                : CGRect(x: free.minX, y: far, width: free.width, height: max(0, free.maxY - far))
            start = end
        }
        return frames
    }

    /// The far edge of each block along a row. Blocks below `least` grow to it, if the whole row has room for that.
    private static func edges(_ row: [Double], from: CGFloat, to: CGFloat, least: CGFloat) -> [CGFloat] {
        let sum = row.reduce(0, +), length = to - from
        var lengths: [CGFloat] = row.map { value in length * CGFloat(value / sum) }
        if least > 0, length >= least * CGFloat(row.count) {
            // The smallest come first: what they need more than their share, the larger ones give.
            var left = length, rest = sum
            for index in row.indices.sorted(by: { row[$0] < row[$1] }) {
                lengths[index] = max(least, left * CGFloat(row[index] / rest))
                left -= lengths[index]
                rest -= row[index]
            }
        }
        var near = from
        var edges: [CGFloat] = lengths.map { length in
            near += length
            return near
        }
        edges[edges.count - 1] = to
        return edges
    }

    /// Whether a row is too thin for its blocks to be read, and one more block would help without making any too short.
    private static func isTooThin(_ row: ArraySlice<Double>, next: Double, scale: Double, in free: CGRect, smallest: CGSize) -> Bool {
        let isWide = free.width >= free.height
        let side = Double(min(free.width, free.height)), sum = row.reduce(0, +)
        let thickness = Double(isWide ? smallest.width : smallest.height), length = Double(isWide ? smallest.height : smallest.width)
        guard sum * scale / side < thickness, let least = row.min() else { return false }
        return min(least, next) / (sum + next) * side >= length
    }

    private static func worstRatio(_ row: ArraySlice<Double>, scale: Double, side: Double) -> Double {
        guard let largest = row.max(), let least = row.min(), side > 0 else { return .infinity }
        let area = row.reduce(0, +) * scale
        return max(side * side * largest * scale / (area * area), area * area / (side * side * least * scale))
    }
}
