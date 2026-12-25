// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
@testable import SightUI
import Testing

/// What the Now page is given to draw (docs/engineering/views.md §16.4): how many agents it keeps, when it has nothing
/// to show between the status and the vitals, how its two columns share the width, and that none of it is ever printed.
struct NowPageTests {
    private static let samples = NowSamples.self

    private static func rows(_ ids: [UInt64]) -> [NowActorRow] {
        ids.map { NowActorRow(id: AgentRow.Identity($0), kind: .agent, name: AgentWords(name: "Agent \($0)")) }
    }

    /// A list whose heading says nothing to a test of something else.
    static func list(_ rows: [NowActorRow], more: String? = nil) -> NowActorList {
        NowActorList(heading: .running, rows: rows, more: more)
    }

    // MARK: The agents

    @Test func `at most four rows are kept, in their order`() {
        #expect(NowActorList.maximumRows == 4)
        let list = Self.list(Self.rows([9, 3, 7, 1, 5, 2]), more: "2 more agents")
        #expect(list.rows.map(\.id.rawValue) == [9, 3, 7, 1])
        #expect(list.more == "2 more agents")
    }

    /// Two rows of one identity would be drawn as one by SwiftUI.
    @Test func `a row whose identity an earlier one has is left out before the rest are counted`() {
        #expect(Self.list(Self.rows([1, 1, 2, 2, 3, 4, 5])).rows.map(\.id.rawValue) == [1, 2, 3, 4])
    }

    @Test func `a list is empty with neither a row nor a line for the rest`() {
        #expect(Self.list([]).isEmpty)
        #expect(!Self.list(Self.rows([1])).isEmpty)
        #expect(!Self.list([], more: "3 bots").isEmpty)
    }

    // MARK: The headings

    /// "Now" is said only of what is of now, and what loads stands under the heading of a day read up to now.
    @Test func `a heading says now only where the rows are of now`() {
        #expect(NowActorsHeading.allCases.map(\.words) == ["Working now", "Running now", "Working", "Running"])
        #expect(NowActorsHeading.allCases.map(\.ofNow) == [.workingNow, .runningNow, .workingNow, .runningNow])
        #expect(NowActorsHeading.allCases.map(\.loading) == [
            "Working now, loading", "Running now, loading", "Working now, loading", "Running now, loading",
        ])
    }

    // MARK: Nothing to show

    /// The status and the vitals then meet with nothing between them, as in Glance.
    @Test func `a day with no agent, no line and no notice shows nothing`() throws {
        #expect(NowDay(actors: Self.list([])).isEmpty)
        #expect(!NowDay(actors: Self.list(Self.rows([1]))).isEmpty)
        #expect(!NowDay(actors: Self.list([]), notice: "Read only through 08:00.").isEmpty)
        let lines = try #require(Self.samples.lines)
        #expect(!NowDay(actors: Self.list([]), lines: lines).isEmpty)
    }

    // MARK: The columns

    /// The card keeps the frame's room for its words, 240, without the 216 of the sketch and the gap before it, and the
    /// lines take what is left: 580 at the artboard's size, and at the smallest window still more than the frame's 352.
    @Test func `the card has the frame's room for words, and the lines have the rest`() {
        #expect(NowLayout.cardWidth == 320)
        let words = NowLayout.cardWidth - 2 * NowLayout.rowPadding.leading - AgentsLayout.TileSize.sheet.rawValue
            - NowLayout.rowGap
        #expect(words == 240)
        for (window, width) in [(WindowLayout.firstSize, 580), (WindowLayout.minimumSize, 360)] as [(CGSize, CGFloat)] {
            let content = WindowLayout.contentWidth(window: window.width)
            #expect(content - NowLayout.cardWidth - NowLayout.gap == width)
        }
    }

    // MARK: Printing

    @Test func `printing a page shows no name and no sentence of what is observed`() {
        let row = Self.samples.rows[0]
        for page in [Self.samples.calm, Self.samples.sampled] {
            var dumped = ""
            dump(page, to: &dumped)
            dump(row, to: &dumped)
            for text in [
                String(describing: page), String(reflecting: page), String(describing: row), String(reflecting: row),
                dumped,
            ] {
                for name in ["Claude", "acme", "Anthropic", "198.51"] {
                    #expect(!text.contains(name), "\(text)")
                }
            }
        }
    }
}
