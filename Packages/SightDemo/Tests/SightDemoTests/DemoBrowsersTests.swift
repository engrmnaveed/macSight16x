// SPDX-License-Identifier: Apache-2.0

import SightDemo
import SightExplain
import Testing

/// Demo mode's list of apps treated as browsers (docs/engineering/views.md §20.4).
struct DemoBrowsersTests {
    private static let names = ["Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave", "Arc", "Opera"]

    /// A list with a default browser, an added app, a place or something to clear would look like a list of what is on
    /// the Mac it is shown on.
    @Test func `nothing on it looks like something found on this Mac`() {
        for browser in DemoBrowsers.list {
            #expect(browser.reason == .ownList, "\(browser.id)")
            #expect(browser.clearing == nil && browser.place == nil && !browser.isMissing, "\(browser.id)")
            #expect(!browser.canRemove, "\(browser.id)")
        }
        #expect(Set(DemoBrowsers.list.map(\.id)).count == Self.names.count)
    }

    /// The names of the registry's entries are reserved, so an app that gives itself one is "A program named …". No
    /// browser is in the bundled registry yet. Once they are, this fails, and the list takes the registry's entries
    /// (`ListedBrowser.Name.known`).
    @Test func `each is read by its name alone, with the bundled registry`() throws {
        try #require(Bundled.registry != nil)
        let rows = BrowserRow.rows(DemoBrowsers.list, context: Activity.context)
        #expect(rows.map(\.name.text) == Self.names.map { "“\($0)”" })
        #expect(rows.allSatisfy { $0.reason == "On Sight's own list." && $0.note == nil && $0.place == nil })
    }

    @Test func `the row on the page counts them`() {
        let caption = BrowserListText.rowCaption(DemoBrowsers.list, formatter: Day.formatter)
        #expect(caption.hasSuffix("It treats 7 apps as browsers."))
    }
}
