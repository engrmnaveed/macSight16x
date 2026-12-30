// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The help as a person who uses VoiceOver meets it (docs/engineering/views.md §21.3), read from the accessibility tree
/// the view gives. The pages are drawn at their own height: what is read of what scrolls no test can tell (§5.4).
@Suite(.readsAccessibilityTree) @MainActor
struct HelpAccessibilityTests {
    @MainActor
    private final class Opened {
        var count = 0
    }

    private let opened = Opened()

    private func tree(_ page: HelpSamples.Page) -> AccessibilityTree {
        AccessibilityTree(
            HelpArticleView(article: page.article, isWhole: true) { [opened] in opened.count += 1 },
            size: CGSize(width: HelpLayout.firstSize.width - HelpLayout.sidebarWidth, height: 1000)
        )
    }

    /// A person goes from heading to heading, and hears a row of a table as one thing: its name and what is said of it.
    @Test func `a page is read from its title to its last line, with its headings`() {
        #expect(tree(.keeps).elements.map(\.words) == [
            "AXHeading | What Sight keeps",
            "AXStaticText | What is stored, where, and for how long.",
            """
            AXStaticText | Sight keeps its record on this Mac, in your Library folder. Each account on this Mac has \
            its own.
            """,
            "AXStaticText | ~/Library/Application Support/com.16xbrains.sight",
            "AXHeading | How long Sight keeps things",
            "AXStaticText | 2 days | This Mac's vitals, minute by minute.",
            """
            AXStaticText | Never stored | What the apps on your list of browsers are connected to, unless an agent \
            opened them. Sight holds it in memory for up to 10 min after a connection ends.
            """,
        ])
    }

    @Test func `the button for the download page says what it does, and does it`() {
        let button = tree(.leaves).button("Open the download page")
        #expect(button?.isEnabled == true)
        #expect(button?.press() == true)
        #expect(opened.count == 1)
    }

    @Test(arguments: HelpSamples.Page.allCases)
    func `each page has its title for a heading, first`(page: HelpSamples.Page) {
        let elements = tree(page).elements
        #expect(elements.first?.words == "AXHeading | \(page.article.title)")
        let headings = elements.filter { $0.role == "AXHeading" }.map(\.label)
        #expect(headings == [page.article.title] + page.article.sections.compactMap(\.heading))
    }
}
