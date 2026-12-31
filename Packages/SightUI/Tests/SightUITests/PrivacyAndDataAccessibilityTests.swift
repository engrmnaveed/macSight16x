// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The tab for privacy and data as a person who uses VoiceOver or the keyboard meets it (docs/engineering/views.md
/// §20.7), read from the accessibility tree the view gives.
@Suite(.readsAccessibilityTree) @MainActor
struct PrivacyAndDataAccessibilityTests {
    /// What the controls asked for, in order.
    @MainActor
    private final class Asked {
        var log: [String] = []
    }

    private let asked = Asked()

    /// The tab at its own height. A tab that scrolls has the same page in it, one and whole
    /// (`PrivacyAndDataGeometryTests`), and what is read of what scrolls no test can tell (§5.4).
    private func tree(_ page: PrivacyAndDataPage = PrivacyAndDataSamples.page) -> AccessibilityTree {
        AccessibilityTree(
            PrivacyAndDataView(
                page,
                question: nil,
                browsers: BrowserListSamples.list,
                actions: PrivacyAndDataActions(
                    deleting: PrivacyAndDataActions.Deleting(
                        ask: { [asked] in asked.log.append("delete?") },
                        confirm: { [asked] in asked.log.append("yes") },
                        cancel: { [asked] in asked.log.append("no") }
                    ),
                    browsers: BrowserListActions(add: {}, remove: { _ in }, confirm: {}, cancel: {}, closed: {})
                )
            ),
            size: CGSize(width: SettingsLayout.width, height: 1000)
        )
    }

    /// What is read of a row that only says something.
    private func words(_ fact: PrivacyAndDataPage.Fact) -> String {
        "AXStaticText | \(fact.title) | \(fact.text)"
    }

    // MARK: What is read

    @Test func `the tab is read from its first time to its last line`() {
        let page = PrivacyAndDataSamples.page
        #expect(tree().elements.map(\.words) == [
            "AXHeading | How long Sight keeps things",
            words(page.keeping.times[0]), words(page.keeping.times[1]),
            words(page.keeping.times[2]), words(page.keeping.times[3]),
            "AXStaticText | \(page.keeping.note)",
            "AXHeading | Your data",
            "AXStaticText | Delete everything | \(page.yourData.caption)",
            "AXButton | Delete everything…",
            "AXHeading | Browsers",
            "AXStaticText | Browsers | \(page.browsers.caption)",
            "AXButton | Show the list…",
            "AXHeading | What leaves this Mac",
            words(page.requests.items[0]), words(page.requests.items[1]),
            "AXStaticText | Nothing else. | Sight never sends what it records.",
            "AXStaticText | No accounts, no telemetry, no advertising.",
        ])
    }

    /// The Tab key passes the words by, so the button says how the record stands and what it deletes.
    @Test func `a button says its row's lines after its name`() {
        let act = PrivacyAndDataSamples.deletedWithCopiesLeft
        let tree = tree(PrivacyAndDataSamples.page(act))
        let status = act.status ?? ""
        #expect(status.hasPrefix("Last deleted today at 09:12."))
        #expect(tree.button("Delete everything…")?.help == "\(status) \(act.caption)")
        #expect(tree.elements.map(\.words).contains("AXStaticText | Delete everything | \(act.caption) \(status)"))
        #expect(tree.button("Show the list…")?.help == PrivacyAndDataSamples.browsers.caption)
    }

    @Test func `the list says why it cannot open both on the row and on its button`() throws {
        let page = PrivacyAndDataSamples.page(PrivacyAndDataSamples.deleting)
        let tree = tree(page)
        let button = try #require(tree.button("Show the list…"))
        let status = "You can't change this list while Sight is deleting everything."
        #expect(!button.isEnabled)
        #expect(button.help == "\(status) \(page.browsers.caption)")
        #expect(tree.elements.map(\.words).contains("AXStaticText | Browsers | \(page.browsers.caption) \(status)"))
    }

    @Test func `a copy that asks no server says so, with nothing under it where there is no more to say`() {
        let words = { (requests: PrivacyAndDataPage.Requests) in
            tree(PrivacyAndDataSamples.page(requests: requests)).elements.map(\.words)
                .drop { $0 != "AXHeading | What leaves this Mac" }.dropFirst().dropLast()
        }
        #expect(words(PrivacyAndDataSamples.requestsFromSource) == [
            "AXStaticText | Nothing. | This copy was built from source, so it doesn't check for updates.",
        ])
        #expect(words(PrivacyAndDataSamples.requestsInDemoMode) == ["AXStaticText | Nothing in demo mode."])
    }

    // MARK: What is pressed

    @Test func `the button asks before anything is deleted`() {
        #expect(tree().button("Delete everything…")?.press() == true)
        #expect(asked.log == ["delete?"])
    }

    @Test(arguments: [PrivacyAndDataSamples.deleting, PrivacyAndDataSamples.deletesNothingInDemoMode])
    func `a button that can't be used does nothing, and its row says why`(act: PrivacyAndDataPage.Act) throws {
        let button = try #require(tree(PrivacyAndDataSamples.page(act)).button("Delete everything…"))
        #expect(!button.isEnabled)
        button.press()
        #expect(asked.log.isEmpty)
        #expect(act.status != nil)
    }

    /// Return and Escape do nothing on the page itself: neither may reach the button that deletes.
    @Test func `no key presses anything on the tab`() {
        let tree = tree()
        #expect(!tree.takesShortcut("\r", code: 36))
        #expect(!tree.takesShortcut("\u{1B}", code: 53))
        #expect(asked.log.isEmpty)
    }
}
