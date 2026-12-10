// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What a subview of `SystemGrid` is: a panel, or the table after them.
enum SystemGridRole: Sendable, Hashable {
    case panel
    case table
}

/// The role of a subview, read by `SystemGrid`.
private struct SystemGridRoleKey: LayoutValueKey {
    static let defaultValue = SystemGridRole.panel
}

extension View {
    /// Says what this view is in a `SystemGrid`.
    func systemGridRole(_ role: SystemGridRole) -> some View {
        layoutValue(key: SystemGridRoleKey.self, value: role)
    }
}

/// System's grid: the panels in equal columns, three while each is wide enough and otherwise two, and the table after
/// them, in the last row's empty cells or in a row of its own (`SystemLayout.placements`).
///
/// A column's width comes from the width the grid is offered, so the number of columns follows the window's width and
/// not a flag. Every cell of a row is as tall as the row, so cards in a row line up.
struct SystemGrid: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        arrange(width: proposal.width ?? SystemLayout.defaultWidth, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let arranged = arrange(width: bounds.width, subviews: subviews)
        for (index, frame) in arranged.frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    /// Each subview's rectangle in the grid's own coordinates, and the grid's size.
    private struct Arrangement {
        let frames: [CGRect]
        let size: CGSize
    }

    /// Lays the subviews out at a width.
    private func arrange(width: CGFloat, subviews: Subviews) -> Arrangement {
        guard !subviews.isEmpty, width > 0 else {
            return Arrangement(frames: [], size: CGSize(width: max(width, 0), height: 0))
        }
        let panelCount = subviews.filter { $0[SystemGridRoleKey.self] == .panel }.count
        let hasTable = subviews.contains { $0[SystemGridRoleKey.self] == .table }
        let columns = SystemLayout.columns(contentWidth: width)
        let cells = SystemLayout.placements(panelCount: panelCount, hasTable: hasTable, columns: columns)
        let gap = SystemLayout.gridGap
        let column = (width - CGFloat(columns - 1) * gap) / CGFloat(columns)
        let widths = cells.map { CGFloat($0.span) * column + CGFloat($0.span - 1) * gap }
        // A row is as tall as its tallest cell.
        var rowHeights: [Int: CGFloat] = [:]
        for (index, cell) in cells.enumerated() where index < subviews.count {
            let height = subviews[index].sizeThatFits(ProposedViewSize(width: widths[index], height: nil)).height
            rowHeights[cell.row] = max(rowHeights[cell.row] ?? 0, height)
        }
        let rows = (rowHeights.keys.max() ?? -1) + 1
        var tops: [CGFloat] = []
        var top: CGFloat = 0
        for row in 0 ..< rows {
            tops.append(top)
            top += (rowHeights[row] ?? 0) + gap
        }
        let frames = cells.enumerated().compactMap { index, cell -> CGRect? in
            guard index < subviews.count else { return nil }
            return CGRect(
                x: CGFloat(cell.column) * (column + gap),
                y: tops[cell.row],
                width: widths[index],
                height: rowHeights[cell.row] ?? 0
            )
        }
        return Arrangement(frames: frames, size: CGSize(width: width, height: max(top - gap, 0)))
    }
}
