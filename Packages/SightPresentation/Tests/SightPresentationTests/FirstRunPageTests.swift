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

    /// The pictures draw the switch for updates as a new copy has it, and as demo mode does: the updates' own switch
    /// (`UpdateModel`), whose sentence says what a check sends.
    @Test func `the pictures have the switch for updates that the window has`() {
        #expect(UpdateFixtures.model(isTold: false).automaticSwitch() == UpdateSamples.settings.automatic)
        let demo = UpdateFixtures.model(UpdateFixtures.setup(.demo), isTold: false)
        #expect(demo.automaticSwitch() == UpdateSamples.settingsInDemoMode.automatic)
    }

    @Test func `there is no page while the window is not open`() {
        #expect(FirstRunFlow(FirstRunFlowTests.start(kept: 1)).page == nil)
        var flow = FirstRunFlow(FirstRunFlowTests.start())
        _ = flow.handle(.closed)
        #expect(flow.page == nil)
    }
}
