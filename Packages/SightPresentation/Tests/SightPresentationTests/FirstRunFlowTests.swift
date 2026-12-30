// SPDX-License-Identifier: Apache-2.0

import SightExplain
@testable import SightPresentation
import Testing

/// When the first run's window opens, what a person can do in it, what is kept, and when the updater may start
/// (M1-16). The app only reports events and does what is returned.
@Suite(.hangCeiling)
struct FirstRunFlowTests {
    typealias Event = FirstRunFlow.Event
    typealias Action = FirstRunFlow.Action
    typealias Start = FirstRunStart

    /// What is known at a start: a release build in Applications, opened for the first time, unless a test says
    /// otherwise.
    static func start(
        _ mode: Start.Mode = .live, isTrue: Bool = true, kept: Int? = nil, login: Bool = false, lasts: Bool = true,
        updates: Bool = true
    ) -> Start {
        Start(
            mode: mode, isTrueOfLiveMode: isTrue, kept: kept, opensAtLogin: login, isInPlaceThatLasts: lasts,
            asksForUpdates: updates
        )
    }

    /// Every start there can be, with the numbers that a settings file could hold.
    static let starts: [Start] = {
        let flags = [true, false]
        let modes: [Start.Mode] = [.live, .demo(isAskedFor: true), .demo(isAskedFor: false)]
        let kept: [Int?] = [nil, .min, -1, 0, 1, 2, .max]
        let known = modes.flatMap { mode in kept.flatMap { kept in flags.flatMap { login in flags.flatMap { lasts in
            flags.map { start(mode, kept: kept, login: login, lasts: lasts, updates: $0) }
        }}}}
        return known + flags.flatMap { login in kept.map { start(isTrue: false, kept: $0, login: login) } }
    }()

    /// Runs events as the app would: an action to close the window is followed by the window's closing.
    static func run(_ flow: inout FirstRunFlow, _ events: [Event]) -> [Action] {
        events.flatMap { event in
            let actions = flow.handle(event)
            return actions + (actions.contains(.closeWindow) ? flow.handle(.closed) : [])
        }
    }

    // MARK: Whether it opens

    /// That it was begun is kept as it opens, so nothing later can take the person for one who had been through it.
    @Test func `it opens at the very first start, on the first screen, and nothing is done yet`() {
        let flow = FirstRunFlow(Self.start())
        #expect(flow.screen == .welcome)
        #expect(flow.actionsAtStart == [.keep(0)])
        #expect(!flow.mayStartUpdater)
        #expect(FirstRunFlow(Self.start(lasts: false)).actionsAtStart.isEmpty)
    }

    @Test(arguments: [
        (nil, true), (0, true), (-1, true), (Int.min, true), (1, false), (2, false), (Int.max, false),
    ] as [(Int?, Bool)])
    func `it opens unless this version's number or a later one's is kept`(kept: Int?, opens: Bool) {
        let flow = FirstRunFlow(Self.start(kept: kept))
        #expect((flow.screen != nil) == opens)
        #expect(flow.actionsAtStart == (!opens ? [.startUpdater] : kept == nil ? [.keep(0)] : []))
    }

    @Test func `opening at login counts as done where nothing was kept, and is kept from then on`() {
        let flow = FirstRunFlow(Self.start(login: true))
        #expect(flow.screen == nil)
        #expect(flow.actionsAtStart == [.keep(1), .startUpdater])
        #expect(FirstRunFlow(Self.start(kept: 1, login: false)).screen == nil)
    }

    /// The switch for it stands on the last screen, and is stored as it is turned. So a person can turn it on there and
    /// never press "Done".
    @Test func `opening at login does not finish a first run that was begun`() {
        let flow = FirstRunFlow(Self.start(kept: 0, login: true))
        #expect(flow.screen == .welcome)
        #expect(flow.actionsAtStart.isEmpty && !flow.mayStartUpdater)
    }

    /// Nobody is counted as told by a build whose live mode does not do what the screens say, or the first build that
    /// does would never tell them.
    @Test(arguments: [nil, 1] as [Int?], [true, false])
    func `where the screens are not true of live mode yet, a live start does nothing`(kept: Int?, login: Bool) {
        let flow = FirstRunFlow(Self.start(isTrue: false, kept: kept, login: login))
        #expect(flow.screen == nil && flow.actionsAtStart.isEmpty && !flow.mayStartUpdater)
        #expect(FirstRunFlow(Self.start(.demo(isAskedFor: true), isTrue: false)).screen == .welcome)
    }

    @Test func `demo mode shows it only when asked, whatever is kept`() {
        for start in Self.starts {
            guard case let .demo(isAskedFor) = start.mode else { continue }
            #expect(FirstRunFlow(start).screen == (isAskedFor ? .welcome : nil))
        }
    }

    // MARK: Forward, back and closed

    @Test func `going on leads through the four screens, and closes the window from the last`() {
        var flow = FirstRunFlow(Self.start())
        var screens = [flow.screen]
        for _ in 0 ..< 3 {
            #expect(flow.handle(.forward).isEmpty)
            screens.append(flow.screen)
        }
        #expect(screens == FirstRunScreen.allCases)
        #expect(!flow.mayStartUpdater)
        #expect(flow.handle(.forward) == [.keep(1), .startUpdater, .closeWindow])
        #expect(flow.mayStartUpdater)
        #expect(flow.screen == .menuBar, "the window is still there until it says that it closed")
        #expect(flow.handle(.forward) == [.closeWindow], "what was done is not done again")
        #expect(flow.handle(.closed).isEmpty)
        #expect(flow.screen == nil)
    }

    @Test func `going back leads a screen back, and does nothing on the first`() {
        var flow = FirstRunFlow(Self.start())
        #expect(Self.run(&flow, [.forward, .forward, .back]).isEmpty)
        #expect(flow.screen == .vitals)
        #expect(Self.run(&flow, [.back, .back, .back]).isEmpty)
        #expect(flow.screen == .welcome)
    }

    /// On the last screen too: the red button, Command-W, and AppKit as the app quits are no "Done".
    @Test(arguments: [0, 1, 2, 3])
    func `closed on any screen nothing is done, and it opens again at the next start`(screens: Int) {
        var flow = FirstRunFlow(Self.start())
        #expect(Self.run(&flow, Array(repeating: .forward, count: screens) + [.closed]).isEmpty)
        #expect(flow.screen == nil)
        #expect(!flow.mayStartUpdater)
    }

    @Test func `the last screen seen and left by Back is not done`() {
        var flow = FirstRunFlow(Self.start())
        #expect(Self.run(&flow, [.forward, .forward, .forward, .back, .closed]).isEmpty)
        #expect(!flow.mayStartUpdater)
    }

    // MARK: What the last screen offers

    @Test(arguments: [
        (start(), FirstRunFlow.Offer.switches(updates: true)),
        (start(updates: false), .switches(updates: false)),
        (start(lasts: false), .moveToApplications),
        (start(lasts: false, updates: false), .moveToApplications),
        (start(.demo(isAskedFor: true), lasts: false, updates: false), .switches(updates: true)),
    ])
    func `the switches are offered where they can take`(start: Start, offer: FirstRunFlow.Offer) {
        #expect(FirstRunFlow(start).offer == offer)
    }

    // MARK: Over every start and every way through

    /// Every run of up to six events, over every start. Something is kept only by a live copy in a place that lasts:
    /// that the window opened, and that the first run is done, each once and where it was not yet. The updater starts
    /// once at most, and only where the person had been through the first run before, or pressed "Done" in this one.
    @Test func `whatever a person does, the updater never starts before they have been told`() {
        var ofLength: [[[Event]]] = [[[]]]
        for length in 0 ..< 6 {
            ofLength.append(ofLength[length].flatMap { run in Event.allCases.map { run + [$0] } })
        }
        var wrong: [String] = []
        for start in Self.starts {
            for events in ofLength.joined() {
                var flow = FirstRunFlow(start)
                var actions = flow.actionsAtStart
                let wasTold = start.kept.map { $0 >= 1 } ?? start.opensAtLogin
                var isTold = wasTold
                for event in events {
                    isTold = isTold || (flow.screen == .menuBar && event == .forward)
                    actions += Self.run(&flow, [event])
                }
                let mayKeep = start.mode == .live && start.isTrueOfLiveMode && start.isInPlaceThatLasts
                let mayAct = mayKeep && isTold
                let expected: [Action] = (mayKeep && !wasTold && start.kept == nil ? [.keep(0)] : [])
                    + (mayAct && (start.kept ?? 0) < 1 ? [.keep(1)] : [])
                    + (mayAct && start.asksForUpdates ? [.startUpdater] : [])
                if actions.filter({ $0 != .closeWindow }) != expected
                    || flow.mayStartUpdater != expected.contains(.startUpdater)
                {
                    wrong.append("\(start) \(events): \(actions)")
                }
            }
        }
        #expect(ofLength.joined().count == 1093)
        #expect(wrong.prefix(3).isEmpty, "\(wrong.count) in all")
    }

    @Test func `the key is one of Sight's own settings, and never changes`() {
        #expect(FirstRunFlow.key == "FirstRun.finished")
        #expect(FirstRunFlow.current == 1)
    }
}
