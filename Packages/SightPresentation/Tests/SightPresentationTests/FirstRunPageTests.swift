// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What the first run's window draws of a flow (views.md §18), as whole values. The samples that the previews and the
/// reference images draw are held to it, so a picture never says what the window does not.
@Suite(.hangCeiling)
struct FirstRunPageTests {
    /// The flow's pages from the first screen to the last, by the button that goes on.
    static func pages(_ start: FirstRunStart) -> [FirstRunPage] {
        var flow = FirstRunFlow(start)
        var pages: [FirstRunPage] = []
        for _ in FirstRunScreen.allCases {
            if let page = flow.page {
                pages.append(page)
            }
            _ = flow.handle(.forward)
        }
        return pages
    }

    @Test func `each sample is what the window draws`() {
        #expect(Self.pages(FirstRunFlowTests.start()) == FirstRunPage.Kind.allCases.map(FirstRunSamples.page))
    }

    @Test(arguments: [
        (true, FirstRunSamples.moveToApplications),
        (false, "Move Sight to Applications first. Then it can open at login."),
    ])
    func `from a place that does not last a line stands in the place of the choices`(updates: Bool, line: String) {
        let pages = Self.pages(FirstRunFlowTests.start(lasts: false, updates: updates))
        #expect(pages.dropLast() == FirstRunPage.Kind.allCases.dropLast().map(FirstRunSamples.page)[...])
        #expect(pages.last == FirstRunSamples.menuBar(insteadOfChoices: line))
    }

    /// Its choices are there too, though they can't be used: whatever the place, demo mode moves nothing.
    @Test(arguments: [true, false])
    func `demo mode says so on every screen, and shows the choices`(lasts: Bool) {
        let pages = Self.pages(FirstRunFlowTests.start(.demo(isAskedFor: true), lasts: lasts, updates: false))
        #expect(pages.count == 4 && pages.allSatisfy { $0.notice == FirstRunSamples.demoMode })
        #expect(pages.last == FirstRunSamples.menuBar(notice: FirstRunSamples.demoMode))
    }

    /// The sentence under the switch for updates is the updates' own (`UpdateText`, M6-02), and the pictures have a
    /// copy of it. Every source of `SightExplain` that has such a sentence has to have this one, word for word. While
    /// none has, there is nothing to compare; once `UpdateText` is here, the two can be compared as values.
    @Test func `the pictures say of a check what the updates' own sentence says`() throws {
        let copy = FirstRunSamples.whatACheckSays
        #expect(copy == "Once a day. A check says which version of Sight you have, and nothing else about this Mac. "
            + "The server also sees your internet address, as any server does.")
        let sources = try ProductSources.files(in: "Packages/SightExplain/Sources")
        for source in sources where ["let whatACheckSends", "Once a day. "].contains(where: source.text.contains) {
            // As the sentence reads: a line that goes on in the next, and the product's name filled in.
            let read = source.text.replacing(/\\\n */, with: "").replacing(#"\(SightProduct.shortName)"#, with: "Sight")
            for sentence in copy.split(separator: ". ") {
                #expect(read.contains(sentence), "\(source.path) says otherwise than: \(sentence)")
            }
        }
    }

    @Test func `there is no page while the window is not open`() {
        #expect(FirstRunFlow(FirstRunFlowTests.start(kept: 1)).page == nil)
        var flow = FirstRunFlow(FirstRunFlowTests.start())
        _ = flow.handle(.closed)
        #expect(flow.page == nil)
    }
}
