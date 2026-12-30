import Foundation

/// The cells of the memory picture: four packages, however much memory the Mac has, so one cell stands for more on
/// a larger Mac.
public struct MemoryCells: Sendable, Equatable {
    /// In the order they fill the packages.
    public enum Kind: String, Sendable, CaseIterable {
        case apps, wired, compressed, cached, free
    }

    public struct Part: Sendable, Equatable {
        public let kind: Kind
        public let bytes: UInt64
        /// 0 only if there are no bytes of this kind.
        public let cells: Int
    }

    /// As drawn on the board: six by six.
    public static let cellsPerPackage = 36
    public static let packageCount = 4
    static let count = cellsPerPackage * packageCount

    /// One of every kind.
    public let parts: [Part]

    /// Always `cellsPerPackage * packageCount` cells, package by package.
    public var cells: [Kind] {
        parts.flatMap { Array(repeating: $0.kind, count: $0.cells) }
    }

    public func package(_ index: Int) -> [Kind] {
        guard (0..<Self.packageCount).contains(index) else { return [] }
        return Array(cells.dropFirst(index * Self.cellsPerPackage).prefix(Self.cellsPerPackage))
    }

    public subscript(kind: Kind) -> Part? {
        parts.first { $0.kind == kind }
    }

    /// Nil if the reading does not say how much memory there is or how much of it apps use.
    public init?(_ sample: MemorySample) {
        guard sample.total > 0 else { return nil }
        let (system, overflow) = sample.wired.addingReportingOverflow(sample.compressed)
        guard let apps = sample.appMemory ?? (!overflow && sample.used >= system ? sample.used - system : nil) else {
            return nil
        }
        let bytes: [Kind: UInt64] = [
            .apps: apps, .wired: sample.wired, .compressed: sample.compressed,
            .cached: sample.cached, .free: sample.free
        ]
        // The kernel counts some pages under none of the kinds. They are not in use, so their cells look free, while
        // `bytes` stays as it was read. If the kinds add up to more than there is, all shrink alike.
        var amounts = Kind.allCases.map { Double(bytes[$0] ?? 0) }
        amounts[amounts.count - 1] += max(0, Double(sample.total) - amounts.reduce(0, +))
        let cells = Self.share(Self.count, by: amounts)
        parts = Kind.allCases.enumerated().map { Part(kind: $1, bytes: bytes[$1] ?? 0, cells: cells[$0]) }
    }

    /// Largest remainders, after every amount above zero that is too small for a cell has been given one.
    private static func share(_ count: Int, by amounts: [Double]) -> [Int] {
        var result = [Int](repeating: 0, count: amounts.count)
        var open = amounts.indices.filter { amounts[$0] > 0 }
        var left = count
        // Giving one away makes the others' share smaller, which can bring another below one.
        while true {
            let total = open.reduce(0) { $0 + amounts[$1] }
            let small = open.filter { amounts[$0] / total * Double(left) < 1 }
            if small.isEmpty { break }
            for index in small { result[index] = 1 }
            left -= small.count
            open.removeAll(where: small.contains)
        }

        let total = open.reduce(0) { $0 + amounts[$1] }
        let exact = open.map { (index: $0, share: amounts[$0] / total * Double(left)) }
        for item in exact { result[item.index] = Int(item.share) }
        left -= exact.reduce(0) { $0 + Int($1.share) }
        let byRemainder = exact.sorted {
            let (first, second) = ($0.share - $0.share.rounded(.down), $1.share - $1.share.rounded(.down))
            return first != second ? first > second : $0.index < $1.index
        }
        for item in byRemainder.prefix(left) { result[item.index] += 1 }
        return result
    }
}
