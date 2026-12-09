// SPDX-License-Identifier: Apache-2.0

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
