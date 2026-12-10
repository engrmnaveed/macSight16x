// SPDX-License-Identifier: Apache-2.0

import CoreGraphics

/// What the 16-cell meter shows: four rows, each lit from the left to a level from 0 to 4 (A1).
///
/// Rows top to bottom: CPU, memory, network, agents. Turning values into levels, with damping at the edges, is the
/// menu bar meter's job (M1-10, spike S5 §6); Glance draws the same picture. Signals, paused and protection off
/// arrive with the controls (M3).
public struct MeterPicture: Sendable, Hashable {
    /// The levels a row can have.
    public static let levels = 0 ... 4

    /// The number of rows, and of cells in a row.
    public static let size = 4

    /// Each row's level, top to bottom.
    public let rows: [Int]

    /// Makes a picture. Levels outside 0 to 4 are taken to the nearest end.
    public init(cpu: Int, memory: Int, network: Int, agents: Int) {
        rows = [cpu, memory, network, agents].map { min(max($0, Self.levels.lowerBound), Self.levels.upperBound) }
    }

    /// Whether the cell at a row and column, each counted from 0, is lit.
    public func isLit(row: Int, column: Int) -> Bool {
        rows.indices.contains(row) && column >= 0 && column < rows[row]
    }
}

/// One cell of the meter as drawn: where it is and whether it is lit.
public struct MeterCell: Sendable, Hashable {
    /// The row, from 0 (CPU, at the top) to 3 (agents).
    public let row: Int

    /// The column, from 0 at the left.
    public let column: Int

    /// The cell's rectangle, in a square of `size-bar-glyph` times the multiple, origin at the top left.
    public let rect: CGRect

    /// Whether the cell is lit.
    public let isLit: Bool
}

public extension MeterPicture {
    /// The menu bar glyph's parts, in points, from the usage of `size-bar-glyph` in `tokens.json`: four cells of
    /// 3 pt with 1 pt gaps and a 0.5 pt inset, 16 pt in all.
    enum BarGlyph {
        /// A cell's side.
        public static let cell: CGFloat = 3
        /// The gap between cells.
        public static let gap: CGFloat = 1
        /// The inset around the cells.
        public static let inset: CGFloat = 0.5
    }

    /// The sixteen cells, row by row, at a multiple of the menu bar glyph: 1 for the menu bar, 2 for Glance's
    /// header. The same mapping serves the SwiftUI meter here and the menu bar's own drawing (`MeterGlyph`).
    ///
    /// This is the design's geometry, with the token's inset as written. Drawing for a known display scale takes
    /// `cells(multiple:scale:)`, which puts every edge on a device pixel.
    func cells(multiple: CGFloat) -> [MeterCell] {
        cells(multiple: multiple, inset: BarGlyph.inset * multiple)
    }

    /// The sixteen cells at a multiple of the menu bar glyph, with the inset rounded down to the device pixel grid of
    /// a display scale (spike S5 §1, finding 1).
    ///
    /// The token's 0.5 pt inset is one whole pixel at 2× but half a pixel at 1×, where it would smear every 3 px cell
    /// over 4 px. Rounded down, the menu bar glyph's inset is 0 at 1× and 0.5 pt at 2×; the 32 pt header meter keeps
    /// its 1 pt at both. Cells and gaps are whole points, so at a whole-number scale every edge falls on a pixel. A
    /// scale below 1, or one that is not finite, is taken as 1.
    func cells(multiple: CGFloat, scale: CGFloat) -> [MeterCell] {
        let pixels = scale.isFinite && scale >= 1 ? scale : 1
        let inset = (BarGlyph.inset * multiple * pixels).rounded(.down) / pixels
        return cells(multiple: multiple, inset: inset)
    }

    private func cells(multiple: CGFloat, inset: CGFloat) -> [MeterCell] {
        let cell = BarGlyph.cell * multiple
        let step = (BarGlyph.cell + BarGlyph.gap) * multiple
        return (0 ..< Self.size).flatMap { row in
            (0 ..< Self.size).map { column in
                MeterCell(
                    row: row,
                    column: column,
                    rect: CGRect(
                        x: inset + CGFloat(column) * step,
                        y: inset + CGFloat(row) * step,
                        width: cell,
                        height: cell
                    ),
                    isLit: isLit(row: row, column: column)
                )
            }
        }
    }
}

extension MeterPicture: Codable {
    private enum CodingKeys: String, CodingKey {
        case cpu
        case memory
        case network
        case agents
    }

    /// Decodes the four levels, taking any outside 0 to 4 to the nearest end.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            cpu: container.decode(Int.self, forKey: .cpu),
            memory: container.decode(Int.self, forKey: .memory),
            network: container.decode(Int.self, forKey: .network),
            agents: container.decode(Int.self, forKey: .agents)
        )
    }

    /// Encodes the four levels by name.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let keys: [CodingKeys] = [.cpu, .memory, .network, .agents]
        for (key, level) in zip(keys, rows) {
            try container.encode(level, forKey: key)
        }
    }
}
