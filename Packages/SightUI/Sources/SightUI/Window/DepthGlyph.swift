// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The dial's glyph: a square of 1, 4 or 16 equal cells with a 1 pt gap between them (`.m1`, `.m4`, `.m16.dg`). In
/// an 11 pt square: one cell of 11, four of 5, sixteen of 2. The 16-cell glyph is the mark, every cell lit.
struct DepthGlyph: Shape {
    /// The number of cells: a square number.
    let cells: Int

    /// The gap between two cells (`.m4`, `.dg`: 1 px).
    static let gap: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let side = max(Int(Double(cells).squareRoot().rounded()), 1)
        let gaps = CGFloat(side - 1) * Self.gap
        let cellWidth = (rect.width - gaps) / CGFloat(side)
        let cellHeight = (rect.height - gaps) / CGFloat(side)
        var path = Path()
        for row in 0 ..< side {
            for column in 0 ..< side {
                path.addRect(CGRect(
                    x: rect.minX + CGFloat(column) * (cellWidth + Self.gap),
                    y: rect.minY + CGFloat(row) * (cellHeight + Self.gap),
                    width: cellWidth,
                    height: cellHeight
                ))
            }
        }
        return path
    }
}
