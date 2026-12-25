// SPDX-License-Identifier: Apache-2.0

@testable import SightPresentation
import Testing

/// Whether Sight is in the Dock and has a menu bar (docs/engineering/views.md §7): while one of its windows is open it
/// is a regular app, with a Dock icon, a place in Command-Tab and a menu bar (M2-11's Command-+ and Command-− need
/// one); when the last one closes it goes back to living in the menu bar only. The owner may still change this (the
/// plan's O2); the rule lives in this one type.
@Suite(.hangCeiling)
struct WindowPresenceTests {
    typealias Event = WindowPresence.Event

    /// Every event there can be: each window opened, gone to or closed.
    static let events: [Event] = WindowPresence.Window.allCases.flatMap {
        [Event.opened($0), .cameForward($0), .closed($0)]
    }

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

    /// Each window alone keeps Sight a regular app, whichever closes first.
    @Test func `with two windows open Sight stays a regular app until both are closed`() {
        for first in WindowPresence.Window.allCases {
            for second in WindowPresence.Window.allCases where second != first {
                #expect(Self.changes([.opened(first), .opened(second), .closed(first), .closed(second)]) == [
                    .regular, nil, nil, .accessory,
                ], "\(first), \(second)")
            }
        }
    }

    // MARK: The window in front

    /// The window in front after a run of events, from no window open.
    private static func front(after events: Event...) -> WindowPresence.Window? {
        var presence = WindowPresence()
        for event in events {
            _ = presence.handle(event)
        }
        return presence.front
    }

    @Test func `the window in front is the open one that was shown or gone to last`() {
        #expect(Self.front() == nil)
        #expect(Self.front(after: .opened(.settings)) == .settings)
        #expect(Self.front(after: .opened(.main), .opened(.settings)) == .settings)
        #expect(Self.front(after: .opened(.main), .opened(.settings), .opened(.main)) == .main)
        #expect(Self.front(after: .opened(.main), .opened(.settings), .cameForward(.main)) == .main)
        #expect(Self.front(after: .opened(.main), .opened(.settings), .closed(.settings)) == .main)
        #expect(Self.front(after: .opened(.settings), .closed(.settings)) == nil)
    }

    /// macOS can still name a window as it closes, and that must not count it as open again.
    @Test func `a window that is not open cannot come forward`() {
        #expect(Self.changes([.cameForward(.main)]) == [nil])
        #expect(Self.front(after: .opened(.settings), .closed(.settings), .cameForward(.settings)) == nil)
    }

    // MARK: Every run

    /// After any run of events, however long, the policy is regular exactly while some window is open, the window in
    /// front is an open one, and an event reports a policy only when it changes it. Every event is tried in each state
    /// a run can lead to: what is true of the first state, and stays true with every event, is true after every run.
    @Test func `over every run of events the policy follows the open windows`() {
        var states = [WindowPresence()]
        var next = 0
        while next < states.count {
            let before = states[next]
            next += 1
            for event in Self.events {
                var after = before
                var open = before.openWindows
                Self.follow(event, in: &open)
                let expected: WindowPresence.Policy = open.isEmpty ? .accessory : .regular
                let change = after.handle(event)
                #expect(after.openWindows == open, "\(event) after \(before)")
                #expect(after.policy == expected, "\(event) after \(before)")
                #expect(after.front.map(open.contains) ?? open.isEmpty, "\(event) after \(before)")
                #expect(change == (expected == before.policy ? nil : expected), "\(event) after \(before)")
                if !states.contains(after) {
                    states.append(after)
                }
            }
        }
        // The walk went everywhere: any of the windows, in any order.
        let windows = WindowPresence.Window.allCases.count
        let orders = (0 ... windows).map { open in (0 ..< open).reduce(1) { $0 * (windows - $1) } }
        #expect(states.count == orders.reduce(0, +))
    }

    private static func follow(_ event: Event, in open: inout Set<WindowPresence.Window>) {
        switch event {
        case let .opened(window): open.insert(window)
        case .cameForward: break
        case let .closed(window): open.remove(window)
        }
    }
}
