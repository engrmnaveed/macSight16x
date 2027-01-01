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
            AXStaticText | Not stored | What the apps on your list of browsers are connected to, unless an agent \
            opened them. Sight holds it in memory for up to 10 min after a connection ends. If Sight doesn't \
            recognize a browser in time, an address can still be stored.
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

    // MARK: The list

    /// Read from the views as they are written, and not from the tree: the list is one of AppKit's, and in a window
    /// that is never shown no view of AppKit's has the name that SwiftUI was given for it (macOS 27.2). Whether a
    /// person hears the name is for a person to say.
    @Test func `the list of pages is given its name`() throws {
        let window = HelpWindowView(HelpSamples.content, selection: .constant(.shows), openDownloadPage: {})
        let lists = Self.parts(of: window.body).compactMap {
            $0 as? SidebarList<HelpSamples.Page, HelpListRows<HelpSamples.Page>>
        }
        #expect(lists.map(\.name) == ["Pages"])

        // A list makes its name the label for assistive apps. Nothing else in it has the word.
        let known = Self.parts(of: Color.clear.accessibilityLabel("A label")).contains { $0 as? String == "A label" }
        try #require(known, "cannot tell: a known view's label is not found in it")
        let list = SidebarList(name: "Its name", selection: .constant(1)) { Text(verbatim: "A row").tag(1) }
        #expect(Self.parts(of: list.body).contains { $0 as? String == "Its name" })
    }

    /// A value and all that it is made of, with a limit to the depth so that it always ends.
    private static func parts(of value: Any, depth: Int = 24) -> [Any] {
        guard depth > 0 else { return [value] }
        return [value] + Mirror(reflecting: value).children.flatMap { parts(of: $0.value, depth: depth - 1) }
    }
}
