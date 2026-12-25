// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightDemo
import SightUI
import Testing

/// Which day the app says the main window shows (docs/engineering/views.md §7.9; M6-05).
@MainActor
struct WindowDayTests {
    /// The sample day as one observer saw it. Nothing here reads it.
    private static func sample(_ observer: DemoObserver) -> DemoDay {
        DemoDay(session: DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .gmt))), observer: observer)
    }

    /// Version 1.0 sees a live day as the sampling provider sees the sample one.
    @Test func `a live day is a day of looks`() {
        #expect(WindowDay(sample: nil) == .ofLooks)
    }

    @Test(arguments: [(DemoObserver.everything, WindowDay.seenInFull), (.sampler, .ofLooks)])
    func `the sample day is what its observer saw of it`(observer: DemoObserver, day: WindowDay) {
        #expect(WindowDay(sample: Self.sample(observer)) == day)
    }

    /// The launch arguments, down to what the View menu can do in Activity, which is built at 1× and 4×.
    @Test(arguments: [
        (["Sight", "--demo"], true),
        (["Sight", "--demo", "--demo-sampled"], false),
        (["Sight", "--demo-sampled", "--demo", "--demo-no-battery"], false),
    ])
    func `demo mode as a sampler sees it offers the depths of version 1.0`(arguments: [String], canDeepen: Bool) {
        let day = WindowDay(sample: Self.sample(DemoMode.observer(in: arguments)))
        #expect(MainWindowState(section: .activity, day: day).canDeepen == canDeepen)
        #expect(MainWindowState(section: .system, day: day).canDeepen)
    }
}
