// SPDX-License-Identifier: Apache-2.0

import SightUI
import Testing

// Reads: App

/// How the main window is joined to its day and to its sections, read from the app's sources
/// (docs/engineering/views.md §7.9, §11.6, §16.6). No test of the app makes the window's controller, since it takes the
/// person's own defaults by itself (§5.5), so these hold the lines that hand each thing on.
@Suite(.hangCeiling)
struct MainWindowSourceTests {
    private typealias App = SettingsWindowSourceTests

    private static let controller = "MainWindowController.swift"

    // MARK: Which day

    /// A live day offers fewer depths than the sample day (M6-05), and what decides it is one word on the way from the
    /// app's start to the window's state.
    @Test func `the app makes the window's state in one place, and says there which day it shows`() throws {
        #expect(try App.lines { $0.contains("MainWindowState(") } == [
            "MainWindowController.swift: "
                + "let state = MainWindowState(section: MainSection.restored(kept), isDemo: isDemo)",
        ])
    }

    @Test func `the window's controller is told the day the app runs on`() throws {
        #expect(try App.holds([
            "let mainWindow = MainWindowController(",
            "isDemo: wiring.isDemo, handle: windowHandle, windows: shared.windows,",
        ], in: "AppDelegate.swift"))
    }

    // MARK: The sections

    /// The sidebar lists what is built. One of these left out is a row that shows an empty page, a page that never
    /// comes to read or never stops, or a feed that outlives its window. System's controller is the one that tells the
    /// others what can be seen, and is told by nobody.
    @Test(arguments: MainSection.built)
    func `a section in the sidebar has its page, hears what can be seen, and is closed with the window`(
        section: MainSection
    ) throws {
        let name = section.rawValue
        let code = try HoldWindowSourceTests.code(Self.controller)
        #expect(code.count { $0.hasPrefix("case .\(name): ") } == 1)
        #expect(code.count { $0 == "\(name).windowClosing()" } == 1)
        #expect(code.count { $0 == "{ [weak \(name)] in \(name)?.presenceChanged($0) }," }
            == (section == .system ? 0 : 1))
    }

    // MARK: Now

    @Test func `the Now page stands beside the window's own Activity, and hears of the hold prompt`() throws {
        for lines in [
            ["let now = NowSectionController(makeFeed: feeds.now)"],
            [
                "let activityFeed = activity.feedForNewWindow()",
                "let nowFeed = now.feedForNewWindow(beside: activityFeed)",
            ],
            ["case .now: NowSection(feed: nowFeed, state: state)"],
            ["func holdPromptStands(_ stands: Bool) {", "now.holdPromptStands(stands)", "}"],
        ] {
            #expect(try App.holds(lines, in: Self.controller), "\(lines[0])")
        }
        // One maker for the run, which keeps when the person last looked, and with the agents that Glance has.
        #expect(try App.lines { $0.contains("NowFeeds(") }.count == 1)
        #expect(try App.holds([
            "let now = NowFeeds(wiring: wiring, board: board, agents: agents)",
            "return SectionFeedMakers(",
            "now: { now.makeFeed(beside: $0) },",
        ], in: "AppDelegate.swift"))
    }

    /// The lead's gate on M2-14. What is kept for the lines since the last look is a second copy of the day, which on a
    /// live day can be the size of the day itself (views.md §16.5). Whoever gives the page a source on a live day
    /// bounds it first, and then changes this.
    @Test func `only the sample day feeds the Now page`() throws {
        #expect(try App.files(with: "makeNowFeed(") == ["NowFeeds.swift"])
        #expect(try App.lines { $0.contains("NowFeed.Source(") } == [
            "DemoAgentsFeeds.swift: "
                + "source.map { NowFeed.Source($0, activity: activity, context: day.reading.sentences) }",
        ])
    }
}
