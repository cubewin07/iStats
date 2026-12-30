import Foundation

/// Rounded cells that line up with their frame (`cells` in `art.js`). Only whole cells, and the space left over is
/// shared equally by opposite sides, so no cell is cut off at an edge.
public struct CellGrid: Equatable, Hashable, Sendable {
    public struct Cell: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double

        public var maxX: Double { x + width }
        public var maxY: Double { y + height }
    }

    public let columns: Int
    public let rows: Int
    public let cellWidth: Double
    public let cellHeight: Double
    public let gapX: Double
    public let gapY: Double
    public let cornerRadius: Double
    /// Top left of the first cell.
    public let originX: Double
    public let originY: Double

    /// As many cells of a fixed size as fit into the frame. The sizes are those of the drawings.
    public init(
        x: Double = 0, y: Double = 0, width: Double, height: Double,
        cell: Double = 7.6, gap: Double = 2.4, cornerRadius: Double = 2.2
    ) {
        func count(_ length: Double) -> Int {
            guard length.isFinite, cell > 0, gap >= 0, length >= cell else { return 0 }
            // A frame made for whole cells must not lose one to rounding.
            return Int(((length + gap) / (cell + gap) + 1e-9).rounded(.down))
        }
        func margin(_ length: Double, _ count: Int) -> Double {
            (length - Double(count) * cell - Double(max(0, count - 1)) * gap) / 2
        }
        columns = count(width)
        rows = count(height)
        cellWidth = cell
        cellHeight = cell
        gapX = gap
        gapY = gap
        self.cornerRadius = min(cornerRadius, cell / 2)
        originX = x + margin(width, columns)
        originY = y + margin(height, rows)
    }

    /// A fixed number of cells that fill the frame. Cells have whole sizes, so their edges stay sharp.
    public init(
        x: Double, y: Double, width: Double, height: Double,
        columns: Int, rows: Int, gapX: Double, gapY: Double, cornerRadius: Double
    ) {
        func size(_ length: Double, _ count: Int, _ gap: Double) -> Double {
            count > 0 ? max(0, ((length - Double(count - 1) * gap) / Double(count)).rounded(.down)) : 0
        }
        func spread(_ length: Double, _ count: Int, _ size: Double, _ gap: Double) -> Double {
            // The points lost to whole sizes go into the gaps, as far as they divide evenly.
            guard count > 1 else { return gap }
            let left = length - Double(count) * size - Double(count - 1) * gap
            return gap + max(0, (left / Double(count - 1)).rounded(.down))
        }
        self.columns = max(0, columns)
        self.rows = max(0, rows)
        cellWidth = size(width, columns, gapX)
        cellHeight = size(height, rows, gapY)
        let spreadX = spread(width, columns, cellWidth, gapX), spreadY = spread(height, rows, cellHeight, gapY)
        self.gapX = spreadX
        self.gapY = spreadY
        self.cornerRadius = min(cornerRadius, cellWidth / 2, cellHeight / 2)
        originX = x + (width - Double(max(0, columns)) * cellWidth - Double(max(0, columns - 1)) * spreadX) / 2
        originY = y + (height - Double(max(0, rows)) * cellHeight - Double(max(0, rows - 1)) * spreadY) / 2
    }

    public var count: Int { columns * rows }

    /// Row by row from the top left.
    public func cell(_ index: Int) -> Cell {
        let column = index % max(1, columns), row = index / max(1, columns)
        return Cell(
            x: originX + Double(column) * (cellWidth + gapX), y: originY + Double(row) * (cellHeight + gapY),
            width: cellWidth, height: cellHeight
        )
    }

    public var cells: [Cell] { (0..<count).map(cell) }
}
