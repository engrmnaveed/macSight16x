// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// Where the parts of the help window stand (docs/engineering/views.md §21.3): a page by itself, the list by itself,
/// and both in the split view, where a page that asks for room makes the window's content higher than the window.
/// `HelpWindowTests`, with the app's own code, asks the same of the window itself with every word of the help in it.
/// Time spent waiting for the main actor counts too. The whole package took 1,449 seconds to test on GitHub
/// on 31 December 2026. The suite's 75 minutes cover three times that. The package's 80-minute limit
/// leaves the runner five more minutes to report a hang.
@Suite(.timeLimit(.minutes(75)))
@MainActor
struct HelpWindowViewTests {
    private nonisolated static let sizes = [HelpLayout.firstSize, HelpLayout.minimumSize]

    // MARK: A page

    @Test(arguments: sizes)
    func `a page stands inside the window's content edges, one thing under another`(size: CGSize) throws {
        let rects = WindowCheck.rects(of: HelpPreviewContent.page(.keeps, window: size))
        let width = size.width - 240
        expectRect(rects, "page", left: 0, top: 0, width: width)
        expectRect(rects, "page.title", left: 24, top: 20, height: 26)
        expectRect(rects, "page.summary", left: 24, top: 50, height: 18)
        // A section stands 24 under what is before it, and a block 8.
        expectRect(rects, "section.0.0", left: 24, top: 92)
        let (words, place) = try (#require(rects["section.0.0"]), #require(rects["section.0.1"]))
        #expect(place.minY == words.maxY + 8)
        let (heading, table) = try (#require(rects["section.1.heading"]), #require(rects["section.1.0"]))
        #expect(heading.minY == place.maxY + 24 && heading.height == 20)
        #expect(table.minY == heading.maxY + 8)
        // The table has all of the width, whatever its words need, and the page ends 20 under it.
        #expect(table.minX == 24 && table.maxX == width - 24)
        #expect(try #require(rects["page"]).maxY == table.maxY + 20)
    }

    @Test func `in a wide window a line is no longer than as it opens`() throws {
        let wide = CGSize(width: 1600, height: 900)
        let rects = WindowCheck.rects(of: HelpPreviewContent.page(.keeps, window: wide))
        #expect(HelpLayout.textWidth == 472)
        expectRect(rects, "section.1.0", left: 24, width: HelpLayout.textWidth)
        #expect(try #require(rects["page"]).width == wide.width - 240)
    }

    // MARK: The list

    /// The row that is chosen is set in a heavier weight, so its title is the longer one. A list that scrolls has a bar
    /// of 17 beside its rows where macOS always shows scroll bars.
    @Test(arguments: HelpSamples.Page.allCases, [0, 17])
    func `no page's title is cut in the list`(page: HelpSamples.Page, scrollBar: CGFloat) throws {
        let row = SidebarRow(title: page.article.title, isSelected: true)
        let needed = try #require(WindowCheck.rects(of: row.fixedSize())["row.title"]).width
        let width = HelpLayout.sidebarWidth - 2 * HelpLayout.sidebarEdge - scrollBar
        let given = WindowCheck.rects(of: row.frame(width: width))
        #expect(try #require(given["row.title"]).width >= needed)
        // The title stands where a section's symbol does in the main window's sidebar.
        expectRect(given, "row.title", left: 8)
    }

    @Test func `the list has what the help is, the pages in their order, and who makes Sight`() throws {
        let rects = WindowCheck.rects(of: HelpPreviewContent.list(HelpSamples.content, shown: .shows))
        let names = ["introduction"] + HelpSamples.Page.allCases.map { "list.\($0)" } + ["credit"]
        let parts = try names.map { try #require(rects[$0], "\($0)") }
        for (above, below) in zip(parts, parts.dropFirst()) {
            #expect(above.maxY <= below.minY && above.minX == below.minX && above.width == below.width)
        }
        // Each sentence is whole, on as many lines of 14 as it needs, with 4 over it and 12 under the last.
        let lines = parts[0].height - (4 + 4 + 12)
        #expect(lines >= 4 * 14 && lines.truncatingRemainder(dividingBy: 14) == 0)
    }

    // MARK: In the split view

    /// Longer than any window, and with sentences that are very high at no width.
    private nonisolated static let longArticle = HelpArticle(
        title: "Every sentence of the help, one after another",
        summary: String(repeating: "A line that wraps, and is never cut. ", count: 8),
        sections: (0 ..< 40).map { index in
            HelpArticle.Section(heading: "Part \(index)", blocks: [
                .text(String(repeating: "A sentence that wraps, and is never cut. ", count: 12)),
                .rows([HelpArticle.Row(name: "A name", text: String(repeating: "What is said of it. ", count: 20))]),
            ])
        }
    )

    private static func window(_ article: HelpArticle) -> some View {
        HelpWindowView(
            HelpSamples.content([HelpContent.Page(id: .shows, article: article)]),
            selection: .constant(.shows), openDownloadPage: {}
        )
    }

    /// The split view asks a page for its least size at no width, and makes the window's content that high.
    @Test(arguments: [longArticle, HelpSamples.keeps, HelpSamples.removing], sizes)
    func `a page has the window's height, from its top, and no more`(article: HelpArticle, size: CGSize) throws {
        let rects = WindowCheck.hostedRects(of: Self.window(article), size: size)
        let area = try #require(rects["detail"])
        #expect(area.minX > 0, "the list has no room beside the page")
        #expect(area == CGRect(x: area.minX, y: 0, width: size.width - area.minX, height: size.height))
        #expect(rects["scrolls"] == area)
        let page = try #require(rects["page"])
        #expect(page.minY == 0 && page.minX == area.minX)
    }

    /// What the split view asks before it lays anything out, and what it might ask at the page's own width.
    @Test(arguments: [0, 360, 520])
    func `the longest page asks the window for no height`(width: CGFloat) {
        let room = CGSize(width: width, height: 0)
        let view = WindowContentArea { HelpArticleView(article: Self.longArticle, openDownloadPage: {}) }
        #expect(HelpRoom.size(of: view, in: room) == room)
    }

    /// A copy of Sight can lack a page that something leads to.
    @Test func `where the page asked for is not there, the first one is shown`() {
        let content = HelpSamples.content([
            HelpContent.Page(id: .meter, article: HelpSamples.meter),
            HelpContent.Page(id: .keeps, article: HelpSamples.keeps),
        ])
        #expect(content.page(.removing)?.id == .meter)
        #expect(content.page(.keeps)?.id == .keeps)
        #expect(HelpSamples.content([]).page(.keeps) == nil)
    }
}

/// How large a view would be in a room, as what lays it out asks it.
@MainActor
enum HelpRoom {
    static func size(of view: some View, in room: CGSize) -> CGSize? {
        let answer = Answer()
        _ = WindowCheck.rects(of: Asking(room: room, answer: answer) { view })
        return answer.size
    }

    @MainActor
    private final class Answer {
        var size: CGSize?
    }

    /// Asks the one view in it.
    private struct Asking: Layout {
        let room: CGSize
        let answer: Answer

        func sizeThatFits(proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
            let size = subviews.first?.sizeThatFits(ProposedViewSize(room))
            // An image is laid out where it is drawn, which is on the main actor.
            MainActor.assumeIsolated { answer.size = size }
            return CGSize(width: 10, height: 10)
        }

        func placeSubviews(in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout ()) {}
    }
}
