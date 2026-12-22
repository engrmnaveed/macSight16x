// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUI
import Testing

/// How the connections list's selection moves and when an open explanation closes (views.md §15.8), as pure rules.
struct ConnectionSelectionTests {
    typealias Identity = ConnectionListItem.Identity
    typealias State = ConnectionSelection.State

    static let first = Identity(UUID())
    static let second = Identity(UUID())
    static let third = Identity(UUID())
    static let drawn = [first, second, third]

    // MARK: A click

    @Test func `a click selects a connection, and a click on the selected one closes the pane`() {
        let chosen = ConnectionSelection.clicking(Self.second, from: State())
        #expect(chosen == State(selection: Self.second))
        #expect(ConnectionSelection.clicking(Self.second, from: chosen) == State())
    }

    @Test func `choosing another connection closes an open explanation`() {
        let open = State(selection: Self.first, openHelp: .pid)
        #expect(ConnectionSelection.clicking(Self.third, from: open) == State(selection: Self.third))
        #expect(ConnectionSelection.clicking(Self.first, from: open) == State())
    }

    // MARK: The keys

    @Test func `up and down move through the list and stop at its ends`() {
        func moved(_ step: ActivitySelection.Step, from: Identity?) -> ConnectionSelection.Answer {
            ConnectionSelection.answering(.move(step), State(selection: from), drawn: Self.drawn)
        }
        func at(_ row: Identity) -> ConnectionSelection.Answer {
            ConnectionSelection.Answer(state: State(selection: row), handled: true)
        }
        #expect(moved(.next, from: nil) == at(Self.first) && moved(.previous, from: nil) == at(Self.third))
        #expect(moved(.next, from: Self.first) == at(Self.second))
        #expect(moved(.next, from: Self.third) == at(Self.third), "it stops at the last")
        #expect(moved(.previous, from: Self.second) == at(Self.first))
        #expect(moved(.previous, from: Self.first) == at(Self.first), "it stops at the first")
        #expect(moved(.next, from: Identity(UUID())) == at(Self.first), "one that is not listed starts at an end")
    }

    @Test func `an arrow closes an open explanation when it moves, and keeps it at an end`() {
        let open = State(selection: Self.first, openHelp: .host)
        let moved = ConnectionSelection.answering(.move(.next), open, drawn: Self.drawn)
        #expect(moved.state == State(selection: Self.second))
        let stayed = ConnectionSelection.answering(.move(.previous), open, drawn: Self.drawn)
        #expect(stayed == .init(state: open, handled: true), "nothing moved, so nothing closes")
    }

    @Test func `an arrow in an empty list is left to whatever else would take it`() {
        let answer = ConnectionSelection.answering(.move(.next), State(), drawn: [])
        #expect(answer == .init(state: State(), handled: false))
    }

    // MARK: Escape

    @Test func `escape closes the explanation, then the pane, then is left alone`() {
        let open = State(selection: Self.second, openHelp: .owner)
        let once = ConnectionSelection.escaping(open)
        #expect(once == .init(state: State(selection: Self.second), handled: true))
        let twice = ConnectionSelection.escaping(once.state)
        #expect(twice == .init(state: State(), handled: true))
        #expect(ConnectionSelection.escaping(twice.state) == .init(state: State(), handled: false))
        #expect(ConnectionSelection.answering(.escape, open, drawn: Self.drawn) == once)
    }

    // MARK: The "?"

    @Test func `one explanation is open at a time, and its own button closes it`() {
        let selected = State(selection: Self.first)
        let pid = ConnectionSelection.asking(.pid, from: selected)
        #expect(pid == State(selection: Self.first, openHelp: .pid))
        let host = ConnectionSelection.asking(.host, from: pid)
        #expect(host == State(selection: Self.first, openHelp: .host))
        #expect(ConnectionSelection.asking(.host, from: host) == selected)
    }

    // MARK: What keeps a state and what ends it

    @Test func `a selection survives the list made again, and ends when its connection leaves it`() {
        let state = State(selection: Self.second, openHelp: .pid)
        #expect(ConnectionSelection.keeping(state, in: [Self.third, Self.second]) == nil, "still listed")
        #expect(ConnectionSelection.keeping(state, in: [Self.first, Self.third]) == State())
        #expect(ConnectionSelection.keeping(State(), in: []) == nil, "nothing to clear")
        #expect(ConnectionSelection.keeping(State(openHelp: .pid), in: Self.drawn) == State())
    }

    /// The pane made again without a "?" (a connection whose host is no longer named has no Name from) leaves no
    /// explanation open behind it, so the first Escape would not close something nobody sees.
    @Test func `an explanation closes when its question mark is no longer drawn`() {
        let state = State(selection: Self.first, openHelp: .nameFrom)
        #expect(ConnectionSelection.offering(state, explained: [.host, .nameFrom]) == nil)
        #expect(ConnectionSelection.offering(state, explained: [.host]) == State(selection: Self.first))
        #expect(ConnectionSelection.offering(State(selection: Self.first), explained: []) == nil)
    }

    @Test func `an explanation does not come back with the pane`() {
        let state = State(selection: Self.first, openHelp: .pid)
        #expect(ConnectionSelection.leaving(state) == State(selection: Self.first))
        #expect(ConnectionSelection.leaving(State(selection: Self.first)) == nil)
    }

    // MARK: One connection's facts are never beside another's row

    @Test func `the pane draws only the connection that is selected`() {
        let hold = ConnectionSamples.hold
        #expect(ConnectionSelection.shown(hold, for: hold.id) == hold)
        #expect(ConnectionSelection.shown(hold, for: Identity(UUID())) == nil, "the one before, not yet replaced")
        #expect(ConnectionSelection.shown(hold, for: nil) == nil)
        #expect(ConnectionSelection.shown(nil, for: hold.id) == nil)
    }
}
