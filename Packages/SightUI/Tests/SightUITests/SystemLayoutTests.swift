// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import Testing

/// The rules that put System's panels and table in a grid (the plan's §1 and §7): how many columns, and where the
/// table goes.
struct SystemLayoutTests {
    // MARK: Columns

    /// The plan's content widths: 704 (the smallest window), 852, 924 (the first window) and 1,200.
    @Test(arguments: [
        (CGFloat(704), 2), (803, 2), (804, 3), (852, 3), (924, 3), (1200, 3), (0, 2), (-10, 2),
    ])
    func `the grid has three columns while each is at least 260 wide, otherwise two`(width: CGFloat, columns: Int) {
        #expect(SystemLayout.columns(contentWidth: width) == columns)
    }

    @Test func `the first window's content gives three columns of 300 and the smallest's two of 346`() {
        let first = WindowLayout.contentWidth(window: WindowLayout.firstSize.width)
        #expect(first == 924)
        #expect(SystemLayout.columns(contentWidth: first) == 3)
        #expect((first - 2 * SystemLayout.gridGap) / 3 == 300)
        let smallest = WindowLayout.contentWidth(window: WindowLayout.minimumSize.width)
        #expect(smallest == 704)
        #expect(SystemLayout.columns(contentWidth: smallest) == 2)
        #expect((smallest - SystemLayout.gridGap) / 2 == 346)
    }

    /// The grid goes to two columns near a 1,060 pt window, as the plan says: three columns of 260 and two gaps of 12
    /// are 804 of content, and the window adds the sidebar and the content's insets.
    @Test func `the columns change at a window of 1060`() {
        func columns(window: CGFloat) -> Int {
            SystemLayout.columns(contentWidth: WindowLayout.contentWidth(window: window))
        }
        #expect(columns(window: 1059) == 2)
        #expect(columns(window: 1060) == 3)
    }

    // MARK: Where the table goes

    private func cell(_ row: Int, _ column: Int, _ span: Int) -> SystemLayout.Cell {
        SystemLayout.Cell(row: row, column: column, span: span)
    }

    /// Five panels at three columns leave one cell empty, so the table takes a row of its own (the lead's ruling L5).
    @Test func `five panels and a table at three columns give the table a row of its own`() {
        let cells = SystemLayout.placements(panelCount: 5, hasTable: true, columns: 3)
        #expect(cells == [
            cell(0, 0, 1), cell(0, 1, 1), cell(0, 2, 1), cell(1, 0, 1), cell(1, 1, 1), cell(2, 0, 3),
        ])
    }

    /// Seven panels leave two empty cells, which the table spans (B16's frame).
    @Test func `seven panels at three columns leave two cells for the table`() {
        let cells = SystemLayout.placements(panelCount: 7, hasTable: true, columns: 3)
        #expect(cells.last == cell(2, 1, 2))
        #expect(cells.count == 8)
    }

    /// Four panels (a desktop Mac) leave two empty cells in the last row.
    @Test func `four panels at three columns leave two cells for the table`() {
        let cells = SystemLayout.placements(panelCount: 4, hasTable: true, columns: 3)
        #expect(cells == [cell(0, 0, 1), cell(0, 1, 1), cell(0, 2, 1), cell(1, 0, 1), cell(1, 1, 2)])
    }

    @Test func `six panels at three columns fill their rows, so the table takes a row of its own`() {
        let cells = SystemLayout.placements(panelCount: 6, hasTable: true, columns: 3)
        #expect(cells.last == cell(2, 0, 3))
    }

    /// At two columns the table always takes a full row, as the screen spec says.
    @Test(arguments: [7, 5, 4, 3, 2, 1, 0])
    func `at two columns the table takes a full row`(panels: Int) {
        let cells = SystemLayout.placements(panelCount: panels, hasTable: true, columns: 2)
        #expect(cells.last == cell((panels + 1) / 2, 0, 2))
        #expect(cells.count == panels + 1)
    }

    @Test func `without a table there are only the panels, left to right`() {
        let cells = SystemLayout.placements(panelCount: 5, hasTable: false, columns: 3)
        #expect(cells.count == 5)
        #expect(cells.last == cell(1, 1, 1))
        #expect(SystemLayout.placements(panelCount: 0, hasTable: false, columns: 3).isEmpty)
    }

    @Test func `a table with no panels takes the whole width`() {
        #expect(SystemLayout.placements(panelCount: 0, hasTable: true, columns: 3) == [cell(0, 0, 3)])
    }

    /// No cell overlaps another, and none runs past the last column, for any count of panels at either column count.
    @Test(arguments: [2, 3])
    func `no cell overlaps another or leaves the grid`(columns: Int) {
        for panels in 0 ... 12 {
            for table in [false, true] {
                let cells = SystemLayout.placements(panelCount: panels, hasTable: table, columns: columns)
                var taken = Set<[Int]>()
                for cell in cells {
                    #expect(cell.column >= 0 && cell.column + cell.span <= columns, "\(panels) panels, \(cell)")
                    for covered in cell.column ..< cell.column + cell.span {
                        #expect(taken.insert([cell.row, covered]).inserted, "\(panels) panels, \(cell) overlaps")
                    }
                }
            }
        }
    }

    // MARK: The range

    @Test func `the toolbar's range maps to the chart's range of the same length`() {
        #expect(SystemRange.allCases.map { ChartRange($0) } == [.lastHour, .last24Hours, .last7Days, .last30Days])
        for range in SystemRange.allCases {
            #expect(ChartRange(range).duration == range.seconds)
        }
    }
}
