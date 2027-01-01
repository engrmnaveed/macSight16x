// SPDX-License-Identifier: Apache-2.0

import Foundation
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

    /// A live day offers fewer depths than the sample day seen in full (M6-05), and what decides it is one value on the
    /// way from the app's start to the window's state (`WindowDay`, which `WindowDayTests` in `Tests/App` holds).
    @Test func `the app makes the window's state in one place, and says there which day it shows`() throws {
        #expect(try App.lines { $0.contains("MainWindowState(") } == [
            "MainWindowController.swift: "
                + "let state = MainWindowState(section: isDemo ? .system : .activity, day: day)",
        ])
    }

    /// No other day gives a window more depths. So whoever put another one in the place of the app's own, or made a
    /// second state for a window, would have to name it, or the observer that sees a day in full.
    @Test(arguments: ["seenInFull", ".everything"])
    func `one file of the app can say that a day was seen in full`(name: String) throws {
        #expect(try App.files(with: name) == ["WindowDay+Sample.swift"])
    }

    @Test func `the window's controller is told the day the app runs on`() throws {
        #expect(try App.holds([
            "let day = demo.map { DemoDay(session: $0, observer: DemoMode.observer(in: arguments)) }",
        ], in: "AppDelegate.swift"))
        #expect(try App.holds([
            "let mainWindow = MainWindowController(",
            "isDemo: wiring.isDemo, day: WindowDay(sample: day), handle: windowHandle, windows: shared.windows,",
        ], in: "AppDelegate.swift"))
    }

    /// AppKit keeps a window's place in the person's defaults under a name it is given. The tests of the app make the
    /// window (`MainWindow.make`) and never its controller, so they keep nothing there.
    @Test(arguments: ["AutosaveName", "saveFrame", "setFrameUsingName"])
    func `only its controller has the window's place kept`(text: String) throws {
        #expect(try App.files(with: text) == ["MainWindowController.swift"])
    }

    // MARK: The sections

    /// The sections of the sidebar in the order the controller has them, each with the view that is its page. System's
    /// comes first: its controller is told by nobody, and tells the others what can be seen.
    private static let pages: [(section: MainSection, view: String)] = [
        (.system, "SystemSection(feed: feeds.system, state: state)"),
        (.now, "NowSection(feed: feeds.now, state: state)"),
        (.activity, "ActivitySection(feed: feeds.activity, state: state)"),
        (.agents, "feeds.agents.section(in: state)"),
        (.network, "NetworkSection(feed: feeds.network)"),
    ]

    private static let names = pages.map(\.section.rawValue)

    /// The sidebar lists what is built, and a section with no page here would show an empty one.
    @Test func `each section in the sidebar shows its own page`() throws {
        #expect(Set(Self.pages.map(\.section)) == Set(MainSection.built) && Self.pages.count == MainSection.built.count)
        #expect(try App.holds(
            ["switch section {"] + Self.pages.map { "case .\($0.section.rawValue): \($0.view)" }
                + ["default: SectionPlaceholder()", "}"],
            in: "MainWindow.swift"
        ))
        // Now's lines are those of the window's own Activity, which is made first.
        #expect(try App.holds([
            "let systemFeed = system.feedForNewWindow()",
            "let activityFeed = activity.feedForNewWindow()",
            "let feeds = MainWindowFeeds(",
            "system: systemFeed,",
            "now: now.feedForNewWindow(beside: activityFeed),",
            "activity: activityFeed,",
            "agents: agents.feedForNewWindow(),",
            "network: network.feedForNewWindow()",
            ")",
            "let content = MainWindowContent(state: state, subtitle: subtitle, feeds: feeds)",
            "let window = MainWindow.make(showing: content, state: state, subtitle: subtitle)",
        ], in: Self.controller))
    }

    /// A section left out never comes to read or never stops. With the list there and nobody given it, none of them
    /// would ever read.
    @Test func `each section but System hears from System's controller what can be seen`() throws {
        #expect(try App.holds(
            ["let presenceObservers: [@MainActor (SystemPresence) -> Void] = ["]
                + Self.names.dropFirst().map { "{ [weak \($0)] in \($0)?.presenceChanged($0) }," }
                + [
                    "]", "system.onPresenceChange = { presence in",
                    "board.claim(presence.connectionsClaim, for: .connections)", "for observer in presenceObservers {",
                    "observer(presence)", "}", "}", "super.init()", "}",
                ],
            in: Self.controller
        ))
        // Its own declaration, the call, and the line above: nobody takes it away again.
        #expect(try App.lines { $0.contains("onPresenceChange") } == [
            "MainWindowController.swift: system.onPresenceChange = { presence in",
            "SystemSection.swift: var onPresenceChange: (@MainActor (SystemPresence) -> Void)?",
            "SystemSection.swift: onPresenceChange?(presence)",
            "SystemSection.swift: onPresenceChange?(presence)",
        ])
    }

    /// A section left out has a feed that outlives its window.
    @Test func `each section is closed as the window closes`() throws {
        #expect(try App.holds(
            [
                "func windowWillClose(_: Notification) {",
            ] + Self.names.map { "\($0).windowClosing()" } + ["let closing = window"],
            in: Self.controller
        ))
        // AppKit asks its delegate.
        #expect(try App.holds(["window.delegate = self", "place(window)", "return window"], in: Self.controller))
    }

    // MARK: Now

    @Test func `the Now page has the run's one maker, and hears of the hold prompt`() throws {
        for lines in [
            ["let now = NowSectionController(makeFeed: feeds.now)", "self.now = now"],
            ["func holdPromptStands(_ stands: Bool) {", "now.holdPromptStands(stands)", "}"],
        ] {
            #expect(try App.holds(lines, in: Self.controller), "\(lines[0])")
        }
        // One maker for the run, which keeps when the person last looked, and with the agents that Glance has. Nothing
        // stands between what the delegate gives and the maker: an `agents` made anew there would be another day's.
        #expect(try App.lines { $0.contains("NowFeeds(") } == [
            "AppDelegate.swift: let now = NowFeeds(wiring: wiring, board: board, agents: agents)",
            "RecordingPages.swift: recent = NowFeeds(wiring: wiring, board: board, agents: nil)",
        ])
        #expect(try App.holds([
            ") -> SectionFeedMakers {",
            "let now = NowFeeds(wiring: wiring, board: board, agents: agents)",
            "return SectionFeedMakers(",
            "now: { now.makeFeed(beside: $0) },",
        ], in: "AppDelegate.swift"))
    }

    /// The lead's gate on M2-14. What is kept for the lines since the last look is a second copy of the day, which on a
    /// live day can be the size of the day itself, and a read of it can take too long to end (views.md §16.5). Whoever
    /// gives the page a source on a live day bounds both first, and then changes this.
    ///
    /// A source reaches the page in one call, `makeNowFeed`, and only `NowFeeds` makes it. What it can give is a
    /// `NowFeed.Source`, which only the sample day's agents make, or those agents. So each of the three is held
    /// wherever the app names it: a function, a value or an extension that makes one has to say so.
    @Test func `the two ways of feeding Now each use their own day`() throws {
        #expect(try App.files(with: "makeNowFeed") == ["NowFeeds.swift"])
        #expect(try App.lines { $0.contains("NowFeed.Source") } == [
            "DemoAgentsFeeds.swift: func nowSource(beside activity: ActivityFeed) -> NowFeed.Source? {",
            "DemoAgentsFeeds.swift: return NowFeed.Source(",
            "NowFeeds.swift: func makeFeed(beside activity: ActivityFeed, live: (@MainActor () -> NowFeed.Source?)? "
                + "= nil) -> NowFeed {",
            "RecordingPages.swift: NowFeed.Source(who, activity: activity, sinceLook: since, context: context)",
        ])
        #expect(try App.holds([
            "func nowSource(beside activity: ActivityFeed) -> NowFeed.Source? {",
            "guard let source, let sample = day.reading.activity else { return nil }",
            "return NowFeed.Source(",
            "source,",
            "activity: activity,",
            "sinceLook: DemoDayTelling(scenario: day.session.scenario, activity: sample).source,",
            "context: day.reading.sentences",
            ")",
            "}",
        ], in: "DemoAgentsFeeds.swift"), "the sample day's agents, and the sample day for the lines since the look")
        #expect(try App.lines { $0.contains("DemoAgentsFeeds") } == [
            "AppDelegate.swift: let agents = day.map { DemoAgentsFeeds(day: $0, vitals: wiring.provider) }",
            "AppDelegate.swift: "
                + "_ day: DemoDay?, _ agents: DemoAgentsFeeds?, _ wiring: VitalsWiring, _ board: AttentionBoard",
            "DemoAgentsFeeds.swift: final class DemoAgentsFeeds {",
            "GlanceController.swift: agents: DemoAgentsFeeds?,",
            "NowFeeds.swift: private let agents: DemoAgentsFeeds?",
            "NowFeeds.swift: init(wiring: VitalsWiring, board: AttentionBoard, agents: DemoAgentsFeeds?) {",
        ])
    }

    /// Words of the language that reach nothing by themselves. What starts work, waits, or outlives a call is not
    /// among them, so that it has to be listed.
    private static let plain: Set = [
        "import", "final", "class", "struct", "private", "let", "var", "func", "init", "self", "guard", "if", "else",
        "return", "nil", "true", "false", "in", "some", "_",
    ]

    /// Every name that a file of the app uses, once each. A value made with no type named (`.init(`) is one too.
    private static func names(in file: String) throws -> Set<String> {
        let code = try HoldWindowSourceTests.code(file).joined(separator: "\n")
        return Set(code.matches(of: /\.init\b|[\p{L}_]\w*/).map { String($0.output) }).subtracting(plain)
    }

    /// The two files that run the Now page, each with every name it uses.
    private static let reached = [
        ("NowFeeds.swift", """
        MainActor SightDemo SightPresentation
        NowFeeds wiring VitalsWiring board AttentionBoard agents DemoAgentsFeeds
        lastLook NowLastLook map staysAt day session scenario
        makeFeed beside activity ActivityFeed NowFeed makeNowFeed source nowSource
        isOfLooks refresh whenTold everyMinute live Source stop forget
        """),
        ("NowSection.swift", """
        MainActor SightPresentation SightUI SwiftUI escaping set
        NowSectionController makeFeed ActivityFeed NowFeed feed feedForNewWindow beside activity
        presenceChanged presence SystemPresence setShown canBeSeen now
        holdPromptIsUp holdPromptStands stands Bool windowClosing close
        NowSection View body NowSectionView page tiles vitals window actions
        NowActions openActivity openAgents state MainWindowState select open agents
        """),
    ]

    private static func words(_ names: String) -> Set<String> {
        Set(names.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    /// A file reaches only what it names. So the two files that run the Now page are held by all their names: what
    /// another file has to open the stored day, to read a session or to write down when the person last looked would be
    /// a new one, wherever and however it was written. Whoever adds a name here asks what it reaches.
    @Test(arguments: reached)
    func `what runs the Now page reaches the feed and the window, and nothing else`(
        file: String, names: String
    ) throws {
        let listed = Self.words(names)
        let used = try Self.names(in: file)
        #expect(used.subtracting(listed).sorted() == [], "new here")
        #expect(listed.subtracting(used).sorted() == [], "listed and not used")
    }

    /// A listed name could be given more to do by another file: a type extended, or a function, a value or a type of
    /// that name outside any other. So here is every such declaration in the app that has a listed name. The four are
    /// the app's own, each declared once, and the last is Settings' extension of SwiftUI's `View`.
    @Test func `no other file of the app gives a listed name more to do`() throws {
        let listed = Self.reached.reduce(into: Set<String>()) { $0.formUnion(Self.words($1.1)) }
        let app = ActivityDemoTests.root.appending(path: "App")
        let declaration = try Regex(
            #"(?:^|[;}] *)(?:@?\w+ +)*(?:extension|func|let|var|typealias|class|struct|enum|actor|protocol) +(\w+)"#,
            as: (Substring, Substring).self
        ).anchorsMatchLineEndings()
        let declared = try FileManager.default.subpathsOfDirectory(atPath: app.path)
            .filter { $0.hasSuffix(".swift") }
            .flatMap { file in
                try String(contentsOf: app.appending(path: file), encoding: .utf8)
                    .matches(of: declaration).map { String($0.output.1) }
            }
        #expect(declared.count > 50, "the declarations are found")
        #expect(declared.filter(listed.contains).sorted() == [
            "DemoAgentsFeeds", "NowFeeds", "NowSection", "NowSectionController", "View",
        ])
    }

    /// When the person last looked is never stored. The window's controller has the person's defaults, which
    /// `Scripts/check-imports.swift` lets few files name, and it closes the page: so here is every line of it that has
    /// them. What it writes is which section was shown.
    @Test func `the window's controller keeps no selection across starts`() throws {
        #expect(try HoldWindowSourceTests.code(Self.controller).filter { $0.contains("efaults") } == [])
    }
}
