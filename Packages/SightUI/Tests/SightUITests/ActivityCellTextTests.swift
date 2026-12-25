// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import SwiftUI
import Testing

/// A 4× cell's words as drawn (views.md §12.3, §13.10): the text as it is, each name one run in the name's font for the
/// cell's type, from the places given, never found in the text; places out of order or outside the text left out.
struct ActivityCellTextTests {
    static func nameRuns(_ cell: ActivityCellText) -> [(String, Font?)] {
        cell.text.runs.compactMap { run in
            run[ActivityNameRun.self] == nil ? nil : (String(cell.text[run.range].characters), run.font)
        }
    }

    @Test(arguments: ActivityCellText.Style.allCases)
    func `each name is one run in the name's font for the cell's type`(style: ActivityCellText.Style) {
        let text = "api.github.com and 2 more"
        let cell = ActivityCellText(text: text, names: [0 ..< 14], spoken: text, style: style)
        let runs = Self.nameRuns(cell)
        #expect(runs.map(\.0) == ["api.github.com"])
        #expect(runs.map(\.1) == [ActivityStyle.nameFont(style)])
        let others = cell.text.runs.filter { $0[ActivityNameRun.self] == nil }
        #expect(others.allSatisfy { $0.font == nil }, "the words around a name take the cell's type")
    }

    /// In a `body` cell a name is body-strong, as in a sentence (ruling D5); under the destination it keeps the
    /// monospaced `data-small` at that weight.
    @Test func `the name's font follows the cell's type`() {
        #expect(ActivityStyle.nameFont(.body) == ActivityStyle.name.font)
        #expect(ActivityStyle.nameFont(.dataSmall) == TypeStyle.dataSmall.font.weight(.semibold))
        #expect(ActivityStyle.nameFont(.data) == TypeStyle.data.font.weight(.semibold), "the strip's Host")
        #expect(ActivityStyle.cell(.body) == .body && ActivityStyle.cell(.dataSmall) == .dataSmall)
        #expect(ActivityStyle.cell(.data) == .data)
        #expect(ActivityStyle.cell(.caption) == .caption, "the inspector's smaller lines")
        #expect(ActivityStyle.nameFont(.caption) == TypeStyle.caption.font.weight(.semibold))
        #expect(ActivityStyle.name.weight == .semibold)
        // The title is at a name's weight itself, so a name in it is heavier.
        #expect(ActivityStyle.cell(.title) == .title && TypeStyle.title.weight == ActivityStyle.name.weight)
        #expect(ActivityStyle.nameFont(.title) == TypeStyle.title.font.weight(.heavy))
        // So is the heading of a question.
        #expect(ActivityStyle.cell(.heading) == .heading && TypeStyle.heading.weight == ActivityStyle.name.weight)
        #expect(ActivityStyle.nameFont(.heading) == TypeStyle.heading.font.weight(.heavy))
    }

    /// A name's text that looks like a key, Markdown or a template is drawn as it is; places outside the text, empty
    /// or overlapping are left out.
    @Test func `the text is drawn as it is, and bad places are left out`() {
        let text = "**x** [a](b) `c` %@ Held: Zed"
        let cell = ActivityCellText(
            text: text,
            names: [0 ..< 5, 3 ..< 8, 26 ..< 29, 28 ..< 40, 20 ..< 20],
            spoken: text
        )
        #expect(String(cell.text.characters) == text)
        #expect(Self.nameRuns(cell).map(\.0) == ["**x**", "Zed"])
        #expect(cell.text.runs.allSatisfy { $0.link == nil })
        #expect(cell.spoken == text)
    }

    @Test func `printing a cell or a row shows none of its words`() {
        let cell = ActivityCellText(text: "Zed Bob", names: [0 ..< 7], spoken: "\u{201C}Zed Bob\u{201D}")
        #expect(!String(describing: cell).contains("Zed") && !String(reflecting: cell).contains("Zed"))
        var dumped = ""
        dump(cell, to: &dumped)
        #expect(!dumped.contains("Zed"))
        let row = ActivityTableSamples.rows[0]
        #expect(String(describing: row) == "row \(row.id.rawValue)")
        dumped = ""
        dump(row, to: &dumped)
        #expect(!dumped.contains("Claude"))
    }
}
