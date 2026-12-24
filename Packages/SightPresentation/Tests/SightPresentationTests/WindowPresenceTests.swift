// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation
import Testing

/// Whether Sight is in the Dock and has a menu bar (docs/engineering/views.md §7): while one of its windows is open it
/// is a regular app, with a Dock icon, a place in Command-Tab and a menu bar (M2-11's Command-+ and Command-− need
/// one); when the last one closes it goes back to living in the menu bar only. The owner may still change this (the
/// plan's O2); the rule lives in this one type.
struct WindowPresenceTests {
    typealias Event = WindowPresence.Event

    /// Every event there can be: each window opened or closed.
    static let events: [Event] = WindowPresence.Window.allCases.flatMap { [Event.opened($0), .closed($0)] }

    /// The changes a run of events makes, from no window open.
    static func changes(_ events: [Event]) -> [WindowPresence.Policy?] {
        var presence = WindowPresence()
        return events.map { presence.handle($0) }
    }

    @Test func `with no window open Sight lives in the menu bar only`() {
        #expect(WindowPresence().policy == .accessory)
        #expect(WindowPresence().openWindows.isEmpty)
    }

    @Test func `opening the main window makes Sight a regular app, and closing it puts it back`() {
        #expect(Self.changes([.opened(.main), .closed(.main)]) == [.regular, .accessory])
    }

    /// The main window opened while it is already open (from Glance, the menu or a reopen) changes nothing, and so
    /// does closing a window that is not open.
    @Test func `opening an open window or closing a closed one changes nothing`() {
        #expect(Self.changes([.opened(.main), .opened(.main), .closed(.main), .closed(.main)]) == [
            .regular, nil, .accessory, nil,
        ])
        #expect(Self.changes([.closed(.main)]) == [nil])
    }

    /// Either window alone keeps Sight a regular app, whichever closes first.
    @Test(arguments: [WindowPresence.Window.main, .settings])
    func `with two windows open Sight stays a regular app until both are closed`(first: WindowPresence.Window) {
        let second: WindowPresence.Window = first == .main ? .settings : .main
        #expect(Self.changes([.opened(.main), .opened(.settings), .closed(first), .closed(second)]) == [
            .regular, nil, nil, .accessory,
        ])
    }

    /// Over every run of up to six events, the policy is regular exactly while some window is open, and an event
    /// reports a policy only when it changes it. The last event of each run is looked at: every run before it is one of
    /// the runs too.
    @Test func `over every run of events the policy follows the open windows`() throws {
        var runs: [[Event]] = [[]]
        for _ in 0 ..< 6 {
            runs = runs.flatMap { run in Self.events.map { run + [$0] } }
            for run in runs {
                var presence = WindowPresence()
                var open = Set<WindowPresence.Window>()
                var policy = WindowPresence.Policy.accessory
                for event in run.dropLast() {
                    Self.follow(event, in: &open)
                    policy = open.isEmpty ? .accessory : .regular
                    _ = presence.handle(event)
                }
                let last = try #require(run.last)
                Self.follow(last, in: &open)
                let expected: WindowPresence.Policy = open.isEmpty ? .accessory : .regular
                let change = presence.handle(last)
                #expect(presence.openWindows == open, "\(run)")
                #expect(presence.policy == expected, "\(run)")
                #expect(change == (expected == policy ? nil : expected), "\(run)")
            }
        }
    }

    private static func follow(_ event: Event, in open: inout Set<WindowPresence.Window>) {
        switch event {
        case let .opened(window): open.insert(window)
        case let .closed(window): open.remove(window)
        }
    }
}
